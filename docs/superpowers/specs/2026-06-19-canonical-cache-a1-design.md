# A1 — Canonical Keyed 캐시 + Two-Call 인식/생성 (CLIP 없음) 설계 문서 (개정)

- 날짜: 2026-06-19
- 대상: `apps/backend`(canonical 캐시 + 인식/생성 분리) + `apps/mobile`(two-call UX) — **백엔드·모바일 페어 워크스트림**
- 상태: 개정안 — 구현 전 사용자 리뷰 대기
- Phasing: **A1 = keyed 캐시(슬러그 dedup, CLIP 없음) + 인식/생성 2콜 + 콘텐츠 검증**. A2(CLIP+pgvector, **Alembic 도입 확정**)는 다음.
- 선행: 촬영→카드 파이프라인 thin-slice(머지됨, 단일 blocking). 상위: `docs/architecture.md`.

## 1. 목표 & 범위

같은 **개념/카테고리** 물체를 N번 찍어도 **canonical_item 하나**로 접어 비싼 fal 생성을 1회로 캐시. dedup 키=언어무관 슬러그(A1). 동시에 **인식(빠름)→생성(느림)** 을 2콜로 갈라 UX 개선 + **캐시 독(나쁜 아트 영구 박힘) 방지** 검증.

- **넣는 것:** `canonical_key`(Claude+서버 정규화), **2콜 엔드포인트(/recognize·/generate-art)**, 기존 `CanonicalItem` 확장 저장, **생성물 콘텐츠 검증 + fallback 사다리(캐시 독 방지)**, 판타지 스타일 프롬프트, force-regen(DELETE+flag), 동시삽입 unique+upsert, 모바일 2콜 UX(프레임 미리보기·재촬영·인식표시·처리 애니·렌더 안전망), TDD.
- **안 넣는 것:** CLIP/pgvector 유사도(A2), Alembic(A2 확정), 인증, 오브젝트 스토리지(sprite/원본 당분간 base64), 인기 디플레.

**확정 결정:** ① 저장=**기존 CanonicalItem 확장** ② 스키마=**dev drop+recreate**(Alembic은 A2) ③ force-regen=**DELETE + `force=true`** ④ 엔드포인트=**2콜** ⑤ 2콜 핸드오프=**클라 payload**(아래 §3, Redis 토큰은 하드닝 후속).

## 2. canonical_key — 언어무관 안정 슬러그

- Claude 응답에 **`canonical_key`** 추가(표시명 `name`[한국어]과 별도). 프롬프트:
  > `canonical_key`: lowercase English **singular common noun** for the object **category** (same physical object type → always the same key). underscores for multi-word; **no brand names, adjectives, plurals**. e.g. `banana`, `coffee_mug`, `wristwatch`.
- **서버 정규화(LLM 불신, 순수 `canonical_slug(raw)`):** `strip().lower()` → 영숫자 외 → `_` → 연속 `_` 합치고 trim. `"Coffee Mug"`/`"coffee-mug."` → `coffee_mug`.
- **빈/비ascii → "" → 캐시 우회**(hit·persist 없음, 매번 full). 서로 다른 물체가 한 키로 뭉치는 사고 방지.
- granularity=개념(`banana`, "탁자 위 익은 바나나" X) — 프롬프트 + 정규화로 안정.

## 3. 엔드포인트 — Two-Call (인식 / 생성 분리)

기존 단일 blocking `/generate-from-photo` **대체**.

### `POST /api/v1/cards/recognize` (multipart photo)
```
정규화(normalize_to_jpeg) → Claude(key+card) → normalize_card + canonical_slug(key)
  → key 있고 캐시 HIT → {status:"hit", card(스프라이트 포함), canonicalKey}  [fal 안 탐, capture_count++]
  → MISS(또는 빈 키) → {status:"miss", card(name·stats·element·rarity·effect_key, 스프라이트 없음), canonicalKey}
                       ※ 아직 insert 안 함
```

### `POST /api/v1/cards/generate-art` (MISS만; multipart photo + 인식결과 JSON)
```
정규화 → fal 캐릭터화 + rembg → [§4 검증] → (key 비어있지 않으면) upsert(ON CONFLICT) → {card(최종 스프라이트 포함)}
```
- Claude는 /recognize에서 1회, fal은 /generate-art(MISS)에서 1회 — 비싼 단계 각각 정확히 1번.

### `force=true` — **두 콜 다 꿰져야 함**(반쪽 방지)
- **`/recognize?force=true`:** **HIT 단락 스킵**(캐시 조회해도 항상 MISS 취급) → 클라가 /generate-art로 진행.
- **`/generate-art?force=true`:** upsert를 **`ON CONFLICT (canonical_key) DO UPDATE`(덮어쓰기)** 로 — 기존 canonical 행을 새 카드/스프라이트로 교체. (force 아니면 §3 동시성처럼 `DO NOTHING` + 승자 재조회.)

### 인식결과 핸드오프 — 클라 payload (A1) / Redis 토큰 (하드닝 후속)
- **A1 채택=클라 payload:** /recognize가 인식 카드(JSON)+canonicalKey 반환 → 클라가 보관 → /generate-art에 **사진(클라가 가진 프레임) + 인식 JSON** 재전송. 서버 무상태 유지·목업 최단. 핸드오프는 작은 타입 `RecognitionResult`로 정의.
  - **⚠️ 보안(중요): canonical 카탈로그는 글로벌(공유)** — 클라가 인식 stats를 변조해 넘기면 **모두에게** 박힘. "dev 수용"은 **단일 사용자 동안만** 유효 → **멀티유저/공유 백엔드 전에 닫아야 함**(예상보다 이름).
  - **최소 하드닝(다음 단계, 풀 토큰 前 반-스텝):** /recognize가 **인식 JSON만 Redis에 저장**(서버 권위)하고 토큰 반환 → /generate-art는 토큰으로 서버가 인식을 신뢰(stats 변조 차단). **사진 재업로드는 유지**(MISS는 어차피 fal 대기라 2회 업로드 무시 가능). 풀 토큰(정규화 이미지까지 Redis)·인증은 그 다음. → A1은 클라 payload로 가되, 이 최소-Redis 하드닝을 **멀티유저 직전 필수 후속**으로 명시.

### 동시성
`canonical_key` **UNIQUE** + `INSERT … ON CONFLICT (canonical_key) DO NOTHING`(pg_insert) → 충돌 시 **재조회해 승자 행 반환** → 동시 2 MISS도 둘 다 **동일(승자) 카드**. 패자 fal은 버림(드묾; 사전예약 행으로 fal 중복 차단은 A2+). nullable unique라 임베딩-only(키 null) 행과 무충돌.

## 4. 생성물 검증 & 캐시 독 방지 (★ /generate-art upsert 前)

**`validate_sprite(img_bytes, *, require_alpha: bool) → bool`(PIL) — 모드별 검증** (⚠️ 알파 상한이 불투명 fallback을 막지 않게):
- **공통:** 비어있지 않음 + **디코드됨** + **bbox 존재**(면적 비율 > 임계) + **균일/단색 아님**(보이는 픽셀 luminance std > 임계).
- **`require_alpha=True`(rembg 출력, RGBA):** + **알파 커버리지 ∈ `[minCov, maxCov]`(예 0.03~0.98)**. 하한=과다제거, 상한=미제거(배경 안 지움) 둘 다 reject. bbox·단색은 보이는(alpha>임계) 픽셀 기준.
- **`require_alpha=False`(불투명 fallback, RGB):** **알파 상한 미적용**(불투명이 정상). 디코드+bbox(전체)+단색아님+치수만. → rembg 전 fal 이미지가 0.98 상한에 걸려 항상 실패하던 버그 차단.
- 임계는 config 상수(튜닝).

**검증 실패 → fallback 사다리 + 캐시 규칙:**
| 단계 | 검증 모드 | 캐시? |
|---|---|---|
| rembg 결과 통과 | `require_alpha=True` | **upsert(정상, degraded=false)** |
| 실패 → **rembg 전 fal 이미지** 통과 | **`require_alpha=False`**(불투명) | **upsert + `degraded=true`**(force-regen 후보) |
| 실패 → **원본 정규화 사진** | — | **캐시 안 함**(다음 촬영 재시도) |
| 실패 → **플레이스홀더** | — | **캐시 안 함** |
- 핵심: **검증 통과한 캐릭터만 캐시**. degraded(불투명 캐릭터)는 캐시+플래그(반복 fal 회피·force-regen 후보). 사진/플레이스홀더는 절대 캐시 안 함 → 나쁜 아트가 canonical로 영구 박히지 않음.
- **[필수 가드 테스트]** rembg 미제거(불투명, 커버리지>0.98) 시나리오 → `require_alpha=True` 실패 → **pre-rembg fal 이미지로 폴백 → `require_alpha=False` 통과 → `degraded=true` 캐시**. 이 테스트가 알파-상한 버그(불투명 fallback이 상한에 걸려 degraded 도달 불가)를 못박는다.
- **네거티브 캐시 없음:** 사진/플레이스홀더로 떨어진 물체는 매 촬영 풀 파이프라인 재시도(fal 복구 시 자동 재시도가 맞음 — A1 수용). "실패 후 N분 대기" 마커는 후속 옵션.

## 5. 저장 — 기존 `CanonicalItem` 확장

`models/canonical_item.py`에 A1 컬럼 추가, 구조화 컬럼 재사용(`card_json` 불필요 — 컬럼이 응답과 1:1):

| 재사용 | 추가(A1) |
|---|---|
| `canonical_name`(=name), `element_type`, `rarity`, `base_attack/health/speed/special`(합100), `deck_cost`, `capture_count`, **`embedding` Vector(512) nullable**(A2 backfill), `created_at` | `canonical_key`(**UNIQUE**·indexed·nullable), `effect_key`(sim 효과 문자열, 기본 "none"), `sprite_base64`, `source_image_base64`(정규화 원본·A2 backfill), `category`, **`degraded: bool`**(검증 강등·force-regen 후보) |

- 매핑 `item_to_card`/`card_to_values`(element·rarity 문자열↔enum). 효과는 FK 대신 `effect_key` 문자열(A1). embedding=null(A1).
- 이미지=base64 컬럼(당분간; 오브젝트 스토리지 후속). 응답 스키마에 `canonical_key` 미노출(서버 내부).

## 6. force-regen (DELETE + flag)
- **`DELETE /api/v1/cards/canonical/{key}`** → 행 삭제(없으면 204), 다음 촬영 재생성.
- **`/generate-art?force=true`** → 캐시 무시 + **ON CONFLICT DO UPDATE 덮어쓰기**(§3). `/recognize?force=true`는 HIT 스킵 — 둘 다 꿰져야 force가 완전(§3).
- **degraded 재생성은 A1에선 수동(force)만** — 자동 재시도(degraded 발견 시 백그라운드 재생성)는 후속 nicety.
- dev라 **인증 없음**(A2 admin 게이트 — 글로벌 카탈로그 변조/삭제 가능하므로 멀티유저 전 닫기).

## 7. 스키마 적용 — dev drop+recreate (Alembic은 A2)
- `create_all`은 컬럼 추가 안 함 → dev(DEBUG) 데이터 휘발 OK. **`python -m app.scripts.reset_db`**(신규, DEBUG 전용): `drop_all`+`init_db`. 기동 시 자동 drop 안 함(사고 방지). **Alembic 첫 마이그레이션은 A2에서 도입(확정).**

## 8. 모바일 — Two-Call UX (페어 워크스트림 스케치)

- **캡처 직후:** 찍힌 프레임 정지 표시 + **재촬영** 버튼. "이걸로" → /recognize.
- **/recognize 결과:** `"OO 인식! 공격…체력…"`(인식 카드 스탯) 표시.
  - **HIT** → 즉시 리빌(캐시 카드+스프라이트).
  - **MISS** → **처리 애니(인식 → 생성 중… → 완성)** 돌며 백그라운드 /generate-art → 최종 카드로 리빌.
- **클라 안전망:** 스프라이트 없음/디코드 실패 → 사진 → 아이콘 폴백. **빌보드 렌더 floor**(아웃라인·섀도·스케일 클램프)로 아트 품질과 무관히 항상 읽히게.
- `card_gen_service`: `recognize(photo) → RecognitionResult{status, card, canonicalKey}` + `generateArt(photo, recognition) → OwnedCard`. capture/reveal 화면 상태 머신(프레임→인식→(hit 리빌 / miss 생성중→리빌)).
- 빌보드 디코드 캐시·폴백은 머지된 파이프라인 것 재사용 + floor 보강.

## 9. 아키텍처 & 파일

- **신규 순수:** `services/canonical_key.py`(`canonical_slug`), `services/sprite_validate.py`(`validate_sprite`).
- **신규 repo:** `services/canonical_repo.py`(`get_by_key`·`upsert(*,force)`·`delete_by_key`·`bump_capture`·`item_to_card`·`card_to_values`).
- **신규 스키마:** `schemas/card.py`(`RecognitionResult`, `RecognizeResponse{status,card,canonicalKey}`).
- **수정:** `models/canonical_item.py`(컬럼 6), `services/card_pipeline.py`(**recognize/generate-art 분리, session-aware, 검증·fallback**), `routers/cards.py`(`/recognize`·`/generate-art`·`DELETE`, session 주입, force), `integrations/claude_card.py`(프롬프트+스키마 `canonical_key`), `integrations/fal_gen.py`(**판타지 STYLE_PROMPT** — 아래), `scripts/reset_db.py`(신규).
- **모바일:** `data/card_gen_service.dart`(2콜), `features/capture/*`(프레임 미리보기·재촬영·인식·처리애니), `features/battle/render/battle_game.dart`(렌더 floor 보강).
- 파이프라인 stateful(DB) 전환. sim 무관.

### 판타지 STYLE_PROMPT (fal_gen.py)
```
"fantasy RPG character, painterly fantasy game art, magical aura, ornate details,
 vibrant, dramatic lighting, stylized concept art"
```
NEGATIVE_PROMPT(photo/photorealistic/realistic/3d render/blurry/text/watermark/multiple objects) 유지. `IMG2IMG_MODEL`(fast-sdxl)·`IMG2IMG_STRENGTH` 상수 유지.

## 10. 테스트 (TDD)
- **순수 `canonical_slug`:** 대문자/공백/하이픈/마침표/연속기호 → 안정 슬러그, 빈/비ascii → "".
- **순수 `validate_sprite`(모드별, PIL 합성):**
  - `require_alpha=True`: 전부 투명→fail(하한), **불투명 RGBA(커버리지>0.98)→fail(상한)**, 단색→fail, 다양한 알파 blob→pass.
  - `require_alpha=False`(불투명): **불투명 다양 이미지→pass(알파 상한 미적용)**, 단색→fail, 빈→fail.
- **파이프라인(repo·integrations mock):** recognize HIT(fal 미호출·capture++)·MISS(insert 안 함) / generate-art MISS→fal→rembg 통과 upsert(degraded=false) / **[필수 가드] rembg 미제거(불투명)→pre-rembg fal 폴백→require_alpha=False 통과→`degraded=true` 캐시**(알파-상한 버그 못박기) / 사진 폴백→캐시 안 함 / **force: /recognize?force→HIT 스킵 MISS 취급, /generate-art?force→ON CONFLICT DO UPDATE 덮어쓰기** / 빈 키→persist 없음.
- **repo 통합(테스트 postgres, integration 마크):** UNIQUE+ON CONFLICT 동시삽입→1행·동일 카드, get/delete/bump.
- **모바일:** RecognitionResult 파싱·2콜 매핑(픽스처), 안전망 폴백 위젯. UX/빌보드 시각=수동.
- 빠른 단위(순수+mock)는 DB-free.

## 11. 분해 (백엔드 먼저 → 모바일)
- **B1** canonical_key 슬러그(순수 TDD) + CanonicalItem 컬럼 + reset_db.
- **B2** repo(upsert/ON CONFLICT/get/delete/bump, 통합 TDD).
- **B3** sprite_validate(순수 TDD) + fallback 사다리.
- **B4** 파이프라인 recognize/generate-art 분리(session-aware, 캐시·검증) + Claude 프롬프트 key + fal 판타지 프롬프트.
- **B5** 라우터 2콜 + DELETE + force.
- **M1** 모바일 2콜 service + 캡처 프레임 미리보기·재촬영.
- **M2** 인식 표시 + 처리 애니(hit/miss) + 리빌.
- **M3** 렌더 floor 안전망.
- **V** 검증 + 수동 + CLAUDE.md.

## 12. 범위 밖 (A2+)
CLIP 임베딩 backfill·pgvector 유사도(개념 dedup 강화), Redis 토큰 핸드오프(재업로드·변조 제거), 사전예약 행(fal 중복 차단), 오브젝트 스토리지, 인증/admin, **Alembic**, 인기 디플레.
