# 크리처 정체성 플립 + visualFeatures 합류 — 설계 (프로덕션-플립)

## 개요
스윕(geom_style v1/v2, `spike_geom_style.py`·`spike_geom_style2.py`)에서 **구조 변경**이 검증됨:
공통 템플릿을 중립화하고, 물체별 차이는 Claude가 물체 유형 보고 스스로 고르는 `geometryStyle`
(part_mapping / shape_description)이 쓴 `geometry` 프로즈가 흡수. 결과:
- **(a) 분류 7/7 · (b) 작문 충실 · (c) 이미지**: 컨테이너/독립형·카나리아 견고, scissors 개선.
- **잔여 미해결 2개**: hammer(prop — 실패양상이 "든 도구"→"머리 모자"로 이동만), wet_wipes(soft
  pouch 형태증발) — diffusion prior가 강한 클래스라 **개선된 허용 잔여**로 문서화(수확체감·
  negation 재도입 리스크·재생성 버튼 개별구제·근본개선은 모델 업그레이드 등 후일).
- **부수 확정(프로브 n=2)**: 중립 템플릿의 "no excessive gore or flames / NOT a gory horror
  demon" negation이 gore·flames를 **오히려 소환**(guard-on=불/피, guard-off=clean). 제거 확정,
  데몬 캡은 temperament + "appealing"에 위임(dark self-cap 재확인).

이 작업 = 검증된 것을 프로덕션에 플립. 동시에, **보류 중인 visualFeatures 트랙**
([[creature-differentiation]] `2026-07-07-creature-differentiation-design.md`)과 **같은 4개 표면**
(인식 `_PROMPT`·생성 템플릿·canonical 컬럼·재생성 흐름)에서 합류하므로, 두 트랙을 **하나의 통합
스펙**으로 화해시켜 배선이 서로를 덮어쓰지 않게 한다.

**규모:** 백엔드(인식 프롬프트·생성 템플릿 교체·컬럼·재생성 엔드포인트·Alembic 7~8번째) +
클라(2콜 핸드오프에 코스메틱 필드 배선 + 재생성 UI). 전투 sim/골든 무관(생성 파이프라인).

---

## visualFeatures 트랙 현황 (합류 대상)
- visualFeatures 스펙(2026-07-07)은 **타임라인상 typical_shape/temperament 트랙(2026-07-08)에
  추월당함** — `visual_features` 컬럼은 **아직 마이그레이션 안 됨**(현 head =
  `b4ea8ca69053_add_typical_shape_temperament`, 6번째). 즉 visualFeatures는 코드가 아니라 **스펙만
  존재**하는 보류 트랙.
- 목적 = **카테고리-전형 시각 시그니처(색/마킹/재질) 2~4개** 주입으로 범주 내 차별(게토레이 vs
  우유). 이건 **geometry(형태)와 상보적**: geometry=실루엣/형태, visualFeatures=색/마킹/재질.
  스윕 이미지에서 형태는 잡혔지만 **색은 임의**(Flux가 아무 색)였음 → visualFeatures는 여전히
  실익 있음(중복 아님, 서로 보완).
- **충돌점**: visualFeatures 스펙은 `themed`가 LIVE라 가정하고 **themed에 주입**. 이 플립은
  **neutral-monster를 LIVE로** 바꿈 → visualFeatures 주입 대상이 바뀜(themed→neutral-monster).
  themed에서 검증된 주입 문구가 그대로 전이되는지는 **재검증 필요**(아래 P2 게이트).

---

## 확정/제안 결정
| # | 항목 | 결정 |
|---|------|------|
| D1 | 스코프/시퀀싱 | **확정: 통합 스펙 · 단계 구현.** P1=플립(+재생성 스켈레톤), P2=visualFeatures. P1이 독립 실익, features 재검증은 별도 게이트라 P1을 안 막음. |
| D2 | geometry 텍스트 컬럼 | **기존 `typical_shape` 컬럼 유지(리네임 X)** — 이미 왕복 3곳. 프롬프트로 의미만 승격(style-conditional geometry). |
| D3 | geometryStyle 저장 | **신규 `geometry_style` 컬럼(Alembic 7번째, nullable, 코스메틱)** — 디버깅 가치로 유지. 인식 왕복 필드로 편입(핸드오프 통해 저장). |
| D4 | negation | 중립 템플릿에서 gore/flames·demon 부정 절 **전부 제거**(프로브 n=2 backfire). |
| D5 | 잔여(hammer·wet_wipes) | "개선된 허용 잔여"로 문서화. 정밀 레버 추격 안 함(수확체감·negation 리스크). |
| D6 | visualFeatures 주입 대상 | themed→**neutral-monster**로 이전. **확정: P2 착수 시점에** features-in-neutral-monster **미니 스파이크 재검증** 후 배선(지금 미리 X). 근거: P1은 features 없이 완결, P2 착수 때 neutral-monster가 이미 LIVE라 **검증 조건=실배포 조건 일치**(S3 guard 검증-배포 불일치 교훈). |
| D7 | 재생성 소스 | **저장된 원본 사진 재인식**(visualFeatures 스펙 그대로). 스프라이트(수렴한 크리처)·재촬영 배제. |
| D8 | 회귀 세트 자산 | 고정 7물체 세트(umbrella·hammer·scissors·sports_drink·wet_wipes·coffee_mug·teddy_bear) + `spike_geom_style2.py`를 **프롬프트 변경 회귀 자산으로 보존**(커밋). |

---

## 핵심 원칙 (회귀 방지)
- **코스메틱 격리(CLAUDE.md 절대 규칙).** geometry/geometryStyle/temperament/visualFeatures는
  **아트 프롬프트 전용**. `canonical_key`·dedup·스탯·effect·rarity·타입상성·cost에 **절대 관여
  안 함**. 프롬프트에 "카테고리 전형, 개체색/브랜드 아님" 명시(dedup 오염 차단).
- **themed/body/sdxl 경로 byte-identical.** 이 플립은 **monster 템플릿 문구만** 교체. `themed`·
  `body` 상수·조합은 **무변경** → 해당 `build_creature_prompt` 조합 테스트 **무수정 그린 = 무회귀
  증명**. monster 문구 변경은 **신-LIVE 신동작**(해당 monster 테스트만 신규 기대치로 갱신).
- **인식 확장은 가산.** `_PROMPT`에 `geometryStyle`(+P2 `visualFeatures`) 추가·FALLBACK·방어.
  `parse_draft`/`normalize_card`는 정체성·스탯만 다루므로 **무변경**(dict 전체 통과).
- **전투 sim/골든 무관.** 생성 파이프라인 — 전투 렌더/시뮬 무접촉. `flutter test` 전투 골든 불변.
- **정체성 고정(재생성).** 재생성은 코스메틱 필드 + 스프라이트만 갱신 — name/element/stats/
  effect/canonical_key **불변**. 재인식 드래프트에서 코스메틱만 취하고 나머지 버림.

---

## 합류 맵 (두 트랙이 겹치는 4표면 — 제일 신경 쓸 곳)
| 표면 | 이 플립(P1) | visualFeatures(P2) | 합류 방식 |
|------|------------|-------------------|-----------|
| 인식 `_PROMPT` | +geometryStyle, typicalShape 프로즈 승격(2b/2c), temperament(기존) | +visualFeatures 2~4개 | **한 인식 콜**이 4 코스메틱 필드 반환. 전부 가산·독립. |
| 생성 템플릿 | neutral-monster {geometry}{temperament} 슬롯 + DEFAULT_TMPL 플립 | {features} 슬롯 **neutral-monster에** append(themed 아님) | 템플릿에 슬롯 예약(features=None 기본 → 문구 무변). |
| canonical 컬럼 | +`geometry_style`(7번째) | +`visual_features`(8번째) | 둘 다 nullable 코스메틱. 왕복 3곳(card_to_values·item_to_card·_UPSERT_COLS) 확장. |
| 재생성 흐름 | `/regenerate`: 사진 재인식→geometry/geometryStyle/temperament 갱신+스프라이트+포즈 리셋 | 같은 엔드포인트가 features도 갱신(필드 1개 추가) | **엔드포인트를 P1에서 "코스메틱 필드 전부" 캐리로 설계** → P2는 필드 1개 추가만(리워크 0). |

핵심: **재생성 엔드포인트를 P1에서 "코스메틱 세트 전부 갱신"으로 설계**하면 P2 합류가 무마찰.
이게 사용자가 지목한 합류 지점의 해법.

---

## 데이터 모델
### P1 — `geometry_style`
`geometry_style: Optional[str]`(nullable, default None). Alembic **7번째**, down_revision
`b4ea8ca69053`. None≡미상(구 행). part_mapping|shape_description|(미상).
`typical_shape`(=geometry 텍스트)·`temperament`는 **기존 컬럼 재사용**(의미만 승격).

### P2 — `visual_features`
`visual_features: Optional[str]`(nullable, 콤마-join 문자열). Alembic **8번째**, down_revision
7번째. None≡없음(구 카드).

### 왕복 (누락 시 조용히 깨짐 — 특히 `_UPSERT_COLS` 빠지면 저장 no-op)
`card_to_values`·`item_to_card`·`_UPSERT_COLS` 3곳에 `geometry_style`(P1)·`visual_features`(P2)
추가. 기존 typical_shape/temperament 왕복은 유지.

---

## 인식 확장 (`claude_card.py`)
`_PROMPT` JSON 스키마 확장(스파이크 검증 문구 이식):
- **P1**: `"geometryStyle": "part_mapping | shape_description"` + 판단 지시("드는/휘두르는 손도구
  →part_mapping, 용기/독립형→shape_description"). `"typicalShape"`(=geometry) 프로즈를
  **style-conditional**로 승격:
  - part_mapping = 부위→해부 매핑, **전체가 스스로 서는 한 몸·손에 든 도구 없음**(2b:
    "e.g. hammer: the handle is the upright standing body and legs, the head on top; grips no tool").
  - shape_description = 전체 형태를 **통짜 몸통**, 뚜껑/시트는 작은 디테일(2c: "e.g. wet-wipes:
    the soft pouch is the entire rounded body, the flip-lid and a peeking wipe are tiny details").
- **P2**: `"visualFeatures"`(2~4 카테고리-전형 색/마킹/재질). "개체색/브랜드 아님, dedup 무관" 명시.
- `FALLBACK_DRAFT`에 `"geometryStyle": ""`(P1)·`"visualFeatures": []`(P2) 추가.
- 방어: geometryStyle은 화이트리스트 외 → "" 저장(코스메틱). visualFeatures는 list 방어(비list→[],
  4개 초과 절단, 각 `_safe`). `parse_draft`/`normalize_card` 무변경.

## 생성 템플릿 (`fal_gen.py`)
monster 템플릿 상수 2종(`_MONSTER`/`_MONSTER_NO_GEO`)을 **negation-free 확정본으로 교체**:
```
{temperament}; its whole body is formed from a {object}: {geometry}; one unified
creature-character with a characterful face, expressive eyes and small limbs; appealing
stylized collectible creature game art; centered full body, plain background
```
(geometry 없으면 `: {geometry}` 절 생략한 no-geo 변형.) `_GUARDLESS_TMPLS`에 monster 이미 포함
(POSITIVE_GUARD 미부착 유지). **P2**: `build_creature_prompt(..., features: str|None=None)` 추가,
features 있으면 neutral-monster에 조건부 append(POSITIVE_GUARD 부착 패턴 동형); **features=None
byte-identical**. **DEFAULT_TMPL 플립**: `"themed"` → `"monster"` (아래 클라 배선과 한 단위).
⚠️ Kontext 포즈 경로(WALK/ATTACK_INSTR) 무접촉 — 포즈는 "정체성 동일 유지"라 코스메틱 재주입 충돌.

## 스키마 · 클라 배선 (플립과 한 단위)
- `RecognizeResponse`/`RecognitionInput`: 기존 `typicalShape`/`temperament`에 **`geometryStyle`
  추가**(P1), `visualFeatures: list[str]=[]`(P2). 전부 default 가산.
- **Dart `card_gen_service.dart`** — 현재 `parseRecognize`의 `raw`가 `{...card, canonicalKey,
  description}`뿐이라 **typicalShape/temperament를 드롭 중**(그래서 monster가 빈 geometry 받음).
  수정: `raw`에 **typicalShape·geometryStyle·temperament 추가**(P2에서 visualFeatures) + parse.
  `RecognitionResult`에 필드 노출(디버깅). → generate-art가 geometry/temperament 수신 → monster가
  실동작. **이 배선 없이는 플립이 무의미**하므로 DEFAULT_TMPL 플립과 **원자적 한 단위**로 머지.
- ⚠️ 커밋 위생: `card_gen_service.dart`는 로컬 튜널 URL(kBackendBaseUrl 기본값) 미커밋 변경을
  품고 있음 → **revert-stage-restore**(변경 스태시→배선만 스테이지→복원)로 튜널 보호,
  `git add -A` 금지([[explicit-staging-rule]]).

---

## 재생성 흐름 (합류 핵심 — P1에서 코스메틱 전부 캐리로 설계)
### 엔드포인트 (신규, P1)
`POST /api/v1/cards/canonical/{key}/regenerate` — **서버 권위**(저장 사진 재인식, 클라 payload
없음), **동기**(generate-art 미러). generate-then-swap:
```
1. canonical_item 로드. source_image_base64 없으면 409("원본 없음") → 버튼 숨김 대상.
2. 저장 원본 사진 → draft_card_from_photo 재인식 → **코스메틱 필드만** 취함:
   P1: typicalShape(geometry)·geometryStyle·temperament.  P2: +visualFeatures.
   (name/element/stats/effect/canonical_key = 정체성 → 무시·버림.)
3. sanitize → 로컬 변수(코스메틱 세트).
4. neutral-monster로 새 idle 생성(t2i→rembg) — 로컬 변수. ★실패 가능.
5. 성공 시에만 단일 커밋 원자 교체:
     sprite_base64←새 idle, typical_shape/geometry_style/temperament(←P2: visual_features)←새 값,
     walk_status/attack_status←none, walk/attack_sprite_base64←null (포즈 리셋).
6. 실패(재인식/t2i/rembg) → 커밋 안 함 → 전부 원본 유지. 에러 응답.
```
- **동시성**: idle "진행 중" 상태 없음(sprite 컬럼뿐). idle-status 컬럼 신설 X. **클라 버튼
  비활성+로딩**으로 같은-유저 연타 차단(동기 직렬화). 글로벌 동시는 동일 사진→동일 결과, LWW 무손상.
- **노출 조건**: P1 = `geometry_style==null && source_image_base64!=null`(플립 전 생성 카드는
  geometry_style null → 버튼 노출 / 플립 후 카드는 non-null → 숨김). P2 = `visual_features==null
  && source!=null`. `source==null` 레거시는 항상 숨김.

### 클라 흐름 (visualFeatures 스펙 그대로 재사용)
```
카드 상세 [아트 재생성](노출조건 충족) → 확인 다이얼로그("포즈도 다시 만들어요·잠시 편성 불가·
  이 물체 쓰는 모두에게 적용") → 버튼 비활성+로딩 → POST regenerate(await)
  성공: artBytes←새 idle, walk/attackArtBytes 비움 → motionPending=true
    → [[deck-eligibility-v1]] 게이트 자동(덱빌더 회색·⏳·전투 자동제외) → ensurePose 킥 → 재편성가능
  실패: 스낵바("재생성 실패 — 원본 유지"), 카드 무변경, 버튼 재활성
```
- 편성 게이트 맞물림 = 공짜(포즈 null→motionPending 재사용). 새 배관 0.

---

## 단계 (D1: 통합 스펙 · 단계 구현)
- **P1 (플립 + 재생성 스켈레톤)**: geometry_style 컬럼(7번째) · `_PROMPT` geometryStyle+2b/2c 승격 ·
  neutral-monster 교체 · DEFAULT_TMPL 플립 · 클라 3필드 배선(원자 단위) · `/regenerate`(코스메틱
  세트 캐리로 설계, 아직 features 제외) · 클라 재생성 UI. → **신규 카드 즉시 신-스타일 + 구 카드
  업그레이드 버튼**. 독립 실익.
- **P2 (visualFeatures)**: visual_features 컬럼(8번째) · `_PROMPT`+visualFeatures · **features-in-
  neutral-monster 미니 스파이크 재검증(D6 — P2 착수 시점 실행, P1과 무관)** ·
  `build_creature_prompt(features=)` 주입(byte-identical 기본) · `/regenerate`에 features 필드 1개
  추가 · 노출조건 조정. → 색/마킹 차별 레이어.
- 회귀 자산(D8): 고정 7물체 세트 + `spike_geom_style2.py` 커밋. 프롬프트 변경 시 전 세트×2seed
  재검증(카나리아 무회귀 규율).

---

## 후방호환
- `geometry_style`/`visual_features` nullable None → 구 행 안전(attack_type NULL→melee 패턴).
  자동 백필 없음(수동 재생성만).
- 신규 인식 필드 응답/입력 가산(default) → 구 클라 무시·무영향.
- `themed`/`body` byte-identical → 재생성 안 한 구 카드 아트 불변. **DEFAULT_TMPL 플립은 신규
  생성부터** 적용(기존 캐시 sprite는 그대로 서빙).

## 테스트 전략
- **마이그 T**: geometry_style(7번째)·visual_features(8번째) drift·enum-label 그린, nullable noise0.
- **생성 T**: `build_creature_prompt` themed/body 조합 **byte-identical**(무회귀) + monster 신문구
  기대치 갱신(neutral-monster·negation 없음) + P2 features 주입/None-byte-identical.
- **인식 T**: geometryStyle 추출·화이트리스트 방어·FALLBACK. P2 visualFeatures list 방어. 기존
  parse/normalize 무수정.
- **왕복 T**: card_to_values/item_to_card/_UPSERT_COLS 코스메틱 왕복(누락 no-op 방어).
- **재생성 T**: 소스=저장사진·정체성 보존(name/stats 불변)·generate-then-swap(성공→원자 교체+
  포즈 리셋 / 실패→무변경, mock fal 실패)·노출조건·source null→409.
- **클라 T**: parseRecognize가 코스메틱 3필드 왕복(raw 포함)·재생성 버튼 노출/로딩/성공 artBytes
  갱신+포즈 비움→motionPending·실패 무변경 스낵바.
- **회귀**: 백 `DEBUG=false pytest`·클라 `flutter test` 전부 + 전투 골든 불변(무접촉).

## 비목표 (백로그)
- 잔여 hammer(별도얼굴)·wet_wipes(soft pouch) 근본 해결 — 프롬프트 수확체감. 아트 재생성으로
  개별 구제, 근본은 모델 업그레이드 등 후일.
- 일괄 재생성(구 카드 배치) — 비용·애착, 수동만.
- features-only 경량 Claude 호출 — 현재 인식 재호출 후 코스메틱만 취함. v2 최적화.
- 글로벌 재생성 Redis 락 · 클라 payload 변조 하드닝 — 멀티유저 전 최소-Redis(기존 A1 위험과 함께).
- Kontext 포즈에 코스메틱 재주입(정체성 유지와 충돌 — 안 함).
```
