# 크리처 차별성 — 설계 (visualFeatures 추출→주입 + 아트 재생성)

## 개요
라벨 기반 t2i라 Flux가 사진을 못 봐서 같은 범주 물체가 비슷한 크리처로 수렴(게토레이 vs 우유 구별 약함) → "내가 찍은 그 물체" 정체성 훅 약화. 해결: **인식 시 카테고리-전형 시각 시그니처(visualFeatures 2~4개)를 추출해 t2i 프롬프트에 주입**해 크리처를 물체별로 차별화. A/B spike 통과(features 주입이 차별성↑·크리처다움 유지 검증됨). 기존 캐시 카드는 신규만 자동 혜택 + 카드 상세 "아트 재생성" 수동 옵션.

**규모:** 백엔드(인식 프롬프트·생성 템플릿·canonical 컬럼·재생성 엔드포인트, Alembic 6번째) + 클라(재생성 UI + 포즈 리셋 연동). 전투 sim/골든과 무관(생성 파이프라인).

## 확정 결정 (본구현 구성 1~5 + 재생성 2점)
| # | 항목 | 결정 |
|---|------|------|
| 1 | 인식 필드 | `_PROMPT`에 `visualFeatures`(2~4 카테고리-전형 시각 시그니처) + FALLBACK. |
| 2 | 저장 | `canonical_item.visual_features`(Alembic 6번째, nullable) — 캐시 일관성(HIT 재사용·포즈 재생성 일관). |
| 3 | 주입 | themed 템플릿에 features 슬롯(spike 검증 문구). |
| 4 | 구 카드 | 신규만 자동 혜택 + 상세 "아트 재생성" 수동(강제 없음). 노출 = `visual_features==null && source_image_base64!=null`. |
| 5 | 파생 | idle 재생성 시 walk/attack도 재생성(포즈는 idle 파생). |
| Q1 | 동시성 | 동기 재생성 + **클라 버튼 비활성만**(서버 idle-status 컬럼 신설 X). |
| Q2 | 실패 원상보존 | **generate-then-swap**(생성 성공 후 단일 커밋 교체·리셋, 실패→무변경+안내). |

## 핵심 원칙 (회귀 방지)
- **정체성 고정.** 재생성은 `visual_features` + 스프라이트만 갱신 — name/element/stats/effect/canonical_key(카드 정체성)는 **불변**. 재인식 드래프트에서 visualFeatures만 취하고 나머지는 버림.
- **features=None → byte-identical(데이터 심).** `build_creature_prompt(features=None)`는 현재 출력과 **비트 동일**해야 함 → 기존 `test_fal_gen` build_creature_prompt 4조합 테스트 **무수정 그린 = 무회귀 증명**. 그 다음 features-present가 신기능(신규 테스트). (리팩터/신기능 분리.)
- **인식 확장은 가산.** visualFeatures 필드 추가·FALLBACK·리스트 방어 → 기존 `parse_draft`/`normalize_card` 시스템 무변경(파싱은 dict 전체 통과). 기존 인식 테스트 무수정.
- **dedup 무관.** visualFeatures는 프롬프트/캐시 일관성에만 쓰고 **canonical_key·dedup 로직에 절대 관여 안 함**(카탈로그 유한 풀 원칙 보존, CLAUDE.md 절대 규칙). 프롬프트 지시문에 "카테고리 전형 특징, 개체색/브랜드 아님" 명시.
- **전투 sim/골든 무관.** 이 트랙은 생성 파이프라인 — 전투 렌더 무접촉.

---

## 데이터 모델
### 백엔드 — canonical_item
`visual_features: Optional[str]`(nullable, default None, Alembic 6번째, down_revision `bf5c1322705a`). **콤마-join 문자열**로 저장("orange body, lightning marking, ridged texture") — fal이 문자열로 주입하므로 별도 JSON 컬럼 불필요. None≡없음(구 카드).
- `card_to_values`·`item_to_card`·`_UPSERT_COLS` **3곳 동시 확장**(하나 빠지면 왕복 조용히 깨짐 — 특히 `_UPSERT_COLS` 누락 시 저장 no-op).

### 스키마 — 핸드오프(description 선례 답습)
`RecognizeResponse.visualFeatures: list[str] = []`, `RecognitionInput.visualFeatures: list[str] = []`. 인식이 list로 왕복(클라 payload) → generate-art가 sanitize+join해 `card_to_values`로 저장. (⚠️ 클라 payload 변조 표면 하나 추가 — 기존 description 핸드오프와 동일 수준, 멀티유저 하드닝 전 알려진 위험.)

---

## 인식 확장 (claude_card.py)
`_PROMPT`의 JSON 스키마에 `"visualFeatures"` 추가 — 지시:
> 크리처에 입힐 **카테고리-전형 시각 시그니처 2~4개**(대표 색 계열·형태·로고/마킹류·재질). **특정 개체의 색/브랜드/모델이 아니라 그 물체 종류에서 전형적인 것.** 예: sports drink→["bright colored liquid","sports cap","athletic label"], milk carton→["white/cream","rectangular carton","folded top"]. dedup·분류엔 안 쓰임.

- `FALLBACK_DRAFT`에 `"visualFeatures": []` 추가.
- **리스트 방어(신규):** 추출 지점(card_pipeline recognize/generate_art, description 패턴 옆)에서 list 아니면 [], 4개 초과 절단, 각 항목 `_safe` 살균(중괄호/제어문자·길이). 스칼라 `_coerce_axis`의 리스트 대응물 신설.
- `parse_draft`/`normalize_card` 무변경(정체성·스탯만 다루므로).

## 생성 주입 (fal_gen.py)
`build_creature_prompt(canonical_key, description, *, model, tmpl, features: str | None = None)` — **features=None 기본**(무회귀). features 있으면 themed 템플릿에 조건부 append(POSITIVE_GUARD 부착 패턴과 동형, 템플릿 상수 2종 유지):
```
prompt = (_THEMED with_desc/no_desc).format(object=obj, description=desc)
if features:
    prompt = f"{prompt.rstrip(', ')}, with {features} incorporated into its body{tail}"
```
(spike 검증 문구 구조. `_safe`로 살균된 features만. features=None이면 현재와 **비트 동일**.)
- ⚠️ Kontext 포즈 경로(WALK/ATTACK_INSTR)는 **무접촉** — 포즈는 "정체성 동일 유지" 지시라 features 주입이 오히려 충돌. idle 최초 생성/재생성에만 features.
- generate-art 엔드포인트가 features를 `_generate_sprite→generate→build_creature_prompt`로 threading(model/tmpl/guidance 노브와 동일 배관). X-Gen-Config에 features 유무 echo(디버깅).

---

## 재생성 흐름 (구성 4 + Q1 + Q2)
### 엔드포인트 (신규)
`POST /api/v1/cards/canonical/{key}/regenerate` — **서버 권위**(저장된 사진 재인식, 클라 payload 없음). **동기**(generate-art 미러). 순서(generate-then-swap):
```
1. canonical_item 로드. source_image_base64 없으면 400/409("원본 없음").
2. 저장된 source_image_base64(원본 사진) → draft_card_from_photo 재인식 → visualFeatures만 취함
   (name/element/stats/effect/canonical_key = 정체성 무시·버림).
3. sanitize+join → 새 features 문자열(로컬 변수).
4. features 주입해 새 idle 생성(t2i→rembg) — 로컬 변수. ★여기서 실패 가능.
5. 성공 시에만 단일 커밋 원자 교체:
     sprite_base64←새 idle, visual_features←새 features,
     walk_status/attack_status←none, walk/attack_sprite_base64←null (포즈 리셋).
6. 실패 시(재인식/t2i/rembg 실패) → 커밋 안 함 → 전부 원본 유지. 에러 응답.
응답: 성공 시 새 idle sprite(base64) + 확정, 실패 시 에러코드.
```
- **소스 = (photo)**: 저장된 원본 사진에서 재추출(물체의 진짜 특징 = 차별성 목적에 정확). (a)스프라이트 기반은 "수렴한 크리처"에서 뽑아 순환이라 배제. (c)재촬영은 사진 있어 불필요.
- **노출 조건**: `visual_features==null && source_image_base64!=null` 카드만(features 있으면 실익 없음·사진 없으면 못 뽑음). `source_image_base64==null` 레거시는 버튼 숨김.

### 동시성 (Q1)
- idle에 "진행 중" 상태 없음(sprite_base64 컬럼뿐, walk/attack 같은 status 없음). **idle-status 컬럼 신설 안 함**(마이그는 visual_features 1개만).
- **클라 버튼 비활성 + "재생성 중…" 로딩**(응답까지)으로 같은-유저 연타 차단. 동기 엔드포인트라 요청 직렬화. 글로벌 동시(타 유저 같은 canonical)는 동일 저장사진→동일 features→중복이나 last-write-wins 무손상.

### 실패 원상보존 (Q2)
- 위 순서대로 **생성 성공 후에만** 커밋. 포즈 리셋은 새 idle 확정과 같은 커밋(절대 생성 전 리셋 X). 실패→아무것도 안 바뀜+안내.

### 클라 흐름
```
카드 상세 [아트 재생성] (노출조건 충족 카드만) → 확인 다이얼로그
  ("walk/attack 포즈도 다시 만들어요 · 잠시 편성 불가 · 이 물체 쓰는 모두에게 적용")
  → 버튼 비활성+로딩 → POST regenerate(await)
  → 성공: artBytes←새 idle, walkArtBytes/attackArtBytes 비움
     → motionPending=true → 편성 게이트 자동(덱빌더 회색·⏳·전투 자동제외 — 편성기준 재사용)
     → ensurePose('walk'/'attack') 킥 → 포즈 재생성 → 다시 편성가능
  → 실패: 스낵바("재생성 실패 — 원본 유지"), 카드 무변경, 버튼 재활성
```
- **편성 제한 맞물림 = 공짜.** 포즈 null→motionPending→[[deck-eligibility-v1]] 게이트 그대로. 새 배관 0.
- **글로벌.** canonical 재생성은 전 유저 영향(재시도 [다시 시도]와 동형). 버튼 per-user 카드, 효과 글로벌.

---

## 후방호환
- `visual_features` nullable None → 구 카드는 features 없이 현행 idle 서빙(무중단, attack_type NULL→melee 패턴). 자동 백필 없음(수동 재생성만).
- `visualFeatures` 응답/입력 가산(default []) → 구 클라 무시·무영향. schemaVersion(로컬 JSON) 무관(OwnedCard는 이미 있는 artBytes만 갱신).
- `build_creature_prompt(features=None)` 비트 동일 → 기존 카드 재생성 안 하면 아트 불변.

## 결정성/불변
- 생성은 본질적으로 비결정적(fal). 관련 불변 = **features=None byte-identical**(build_creature_prompt 기존 테스트 무수정 그린). 전투 sim·골든 무관(생성 파이프라인, 렌더 무접촉). 예산·타입상성·cost 무관.

## 테스트 전략
- **마이그 T**: visual_features 컬럼 Alembic 6번째(drift·enum-label 그린, nullable noise0).
- **인식 T**: visualFeatures 추출(정상 2~4·초과 절단·비list→[]·`_safe`)·FALLBACK []. 기존 parse/normalize 테스트 무수정.
- **생성 T**: `build_creature_prompt(features=None)` **기존 4조합 byte-identical**(무회귀) + features-present 주입 문구 검증(신규).
- **저장 왕복 T**: card_to_values/item_to_card/_UPSERT_COLS features 왕복(누락 시 no-op 방어).
- **재생성 T**: 소스=source_image_base64 재추출·정체성 보존(name/stats 불변)·**generate-then-swap**(성공→sprite+features 교체+포즈 리셋 원자 / **실패→무변경**·mock fal 실패 주입)·노출조건(features null && source 있음)·source null→400.
- **클라 T**: 재생성 버튼 노출조건·로딩/비활성·성공 시 artBytes 갱신+포즈 비움→motionPending·실패 시 무변경 스낵바.
- **회귀**: 백 `DEBUG=false pytest`·클라 `flutter test` 전부. 전투 골든 무관(무접촉).

## 비목표 (백로그)
- 일괄 재생성(모든 구 카드 배치) — 비용·애착 문제로 안 함(수동만).
- features-only 경량 Claude 호출(현재는 인식 재호출 후 features만 취함) — v2 최적화.
- 글로벌 재생성 중복 방지 Redis 락 — 필요 시 v2.
- visualFeatures per-user 분리(현재 글로벌 canonical). 클라 payload 변조 하드닝(멀티유저 전 최소-Redis, 기존 A1 위험과 함께).
- Kontext 포즈 프롬프트에 features 주입(정체성 유지 지시와 충돌 — 안 함).
