# Object-Identity (S3 스타일 전환) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 카드 기본 생성 스타일을 "물체를 테마로 한 몬스터"에서 "물체 그 자체가 살아난 캐릭터(원형 실루엣 유지)"로 전면 교체하되, 파이프라인/캐시/포즈 사슬 로직은 무변경 — **생성 문구만** 바꾼다.

**Architecture:** 순수 문구 스왑. `fal_gen.py`의 `themed` 템플릿 상수(`_THEMED`/`_THEMED_NO_DESC`) 2개와 포즈 지시 상수 3개(`WALK_INSTR`/`ATTACK_MELEE_INSTR`/`ATTACK_RANGED_INSTR`)의 **문자열 내용만** 교체. `TEMPLATES` 키(`"themed"`)·`DEFAULT_TMPL`·model/tmpl/guidance A/B 노브·`build_creature_prompt`/`_pose_instr` 시그니처·엔드포인트/파이프라인 배관은 전부 그대로. 미니 spike(2026-07-07, 우산 S3 idle × object-어휘 포즈)에서 형태 유지 + 포즈 생물반전 억제 검증됨.

**Tech Stack:** Python 3.9 / FastAPI / pytest. 백엔드 전용 — Dart/Flutter·전투 sim·골든 무접촉.

## Global Constraints

- **코드 구조 무변경(문구만) + 단 하나의 승인된 예외.** 파이프라인·캐시·포즈 사슬 로직 전부 그대로, 생성 문구만 바뀐다. 함수 시그니처·`TEMPLATES`/`MODELS` 키·`DEFAULT_*` 상수 이름·엔드포인트 파라미터 무변경. **예외(사용자 승인):** T1에서 `build_creature_prompt`의 POSITIVE_GUARD 부착 조건에 `themed` 경로 생략(방식 b)을 추가 — `_GUARDLESS_TMPLS` 상수 1개 + 조건 1줄. 그 외 로직 무변경.
- **무회귀 테스트 갱신 근거 명시.** 기대값을 바꾸는 모든 테스트는 "S3 스타일 전환(의도된 변경)" 주석을 단다. 우연히 통과하는 테스트도 새 object-어휘를 assert하도록 강화해 **의도된 스타일 전환을 락**한다(point 2: 크리처-어휘와의 diff 명시).
- **전체 그린 + 골든 불변.** 백엔드 `DEBUG=false pytest` 전부 그린. 생성 문구는 sim 무관 → 전투 골든 불변(본 트랙은 Dart 미접촉이라 by construction).
- **명시적 staging.** `git add -A` 금지 — 변경 파일만 개별 stage([[explicit-staging-rule]]).
- **브랜치:** `feat/object-identity` (main 기준).
- **S3 idle 확정 문구:** `the {object} ({description}) itself brought to life as a character — retaining its original silhouette, exact shape and proportions, adding only expressive eyes, a small mouth and minimal tiny limbs, in the style of a Pixar object character, stylized game art, centered full body, plain background`
- **포즈 object-어휘 세트:** 정체성 보존 preamble = `Keep this object-creature identical — same object silhouette, exact shape, proportions, colors, and face. Do NOT make it more biological or animal-like.` + 포즈별 지시(아래 T2).

---

## 해석 노트 (착수 전 확인 필수)

- **point 3 "visualFeatures 주입 슬롯 유지" = 기존 `({description})` 슬롯 유지.** 코드/테스트 어디에도 `features` 파라미터·`visual_features` 컬럼은 **없다**(모듈형 visualFeatures는 `docs/superpowers/specs/2026-07-07-creature-differentiation-design.md` 설계문서만, 미구현). S3 템플릿은 spike가 features를 넣었던 그 위치인 `({description})` 파라미터를 그대로 보존한다. 모듈형 visualFeatures 트랙(신규 파라미터·Alembic·인식 필드·엔드포인트 threading)은 **본 플랜 범위 밖**(그걸 지금 넣으면 "문구만" 체크포인트와 충돌). ⚠️ 만약 실제 의도가 "지금 features 파라미터까지 구현"이면 착수 전 알려달라 — 별도 플랜이다.
- **POSITIVE_GUARD 정합(방식 b — T1에서 해결, 사용자 승인).** 프로덕션 idle 경로는 flux(기본)에서 `build_creature_prompt`가 `; {POSITIVE_GUARD}`를 덧붙였다. 그런데 미니 spike의 idle은 raw flux/dev로 **가드 없이** 생성됐고 형태 유지가 검증됐다. `POSITIVE_GUARD`("a living creature character...")는 S3 물체-보존을 희석할 수 있다 → **T1에서 `themed`(S3) 경로는 flux에서도 guard를 생략**해 spike 조건과 일치시킨다. `body` 경로는 guard 유지(A/B 대안이라 크리처-바디 스타일에 가드가 맞음). sdxl은 원래 guard 미부착이라 무영향.

## File Structure

- **Modify:** `apps/backend/app/integrations/fal_gen.py`
  - `_THEMED` / `_THEMED_NO_DESC` (44–53줄): S3 문구로 내용 교체. `TEMPLATES` 맵·키 무변경.
  - `build_creature_prompt` (89–99줄) + 신규 `_GUARDLESS_TMPLS` 상수: POSITIVE_GUARD 부착 조건에 `themed` 생략(방식 b) 1줄 추가. (T1, 사용자 승인 예외.)
  - `WALK_INSTR` (138–142줄) / `ATTACK_MELEE_INSTR` (146–150줄) / `ATTACK_RANGED_INSTR` (151–155줄): object-어휘로 내용 교체.
  - 그 외(그 외 시그니처·`_pose_instr`·`_pose_args`·`generate*`·`DEFAULT_*`) 무변경.
- **Modify:** `apps/backend/tests/test_fal_gen.py`
  - `test_themed_template_phrasing` (19–21줄): "themed after" → S3 마커.
  - `test_flux_appends_positive_guard` (24–27줄): body-부착 / themed-생략으로 분리(방식 b).
  - `test_walk_instr_mentions_identity_and_walking` (105–108줄): object-어휘 assert 추가.
- **Modify:** `apps/backend/tests/test_pose_generation.py`
  - `test_pose_instr_attack_melee_wording` (151–156줄) / `test_pose_instr_attack_ranged_wording` (158–162줄): object-어휘 assert 추가.
- **미접촉(확인용):** `app/routers/cards.py`, `app/services/card_pipeline.py`, `app/services/pose_pipeline.py`, 모든 Dart 파일. point 4(구 카드 정책)는 추가 작업 0.

---

### Task 1: S3 idle 템플릿 교체 (`themed`) + POSITIVE_GUARD 정합(방식 b)

**Files:**
- Modify: `apps/backend/app/integrations/fal_gen.py:44-53` (템플릿), `:89-99` (`build_creature_prompt` guard 조건) + 신규 `_GUARDLESS_TMPLS` 상수
- Test: `apps/backend/tests/test_fal_gen.py:19-21`, `:24-27`

**Interfaces:**
- Consumes: 없음(기존 `build_creature_prompt(canonical_key, description, *, model, tmpl)` 시그니처 그대로).
- Produces: `tmpl="themed"` 경로가 S3 문구를 방출. 문자열 마커 `"brought to life"`, `"silhouette"` 포함; `"themed after"` 미포함. `{object}`/`{description}` 주입·빈괄호 방어 불변. **POSITIVE_GUARD:** flux+`body`엔 부착(기존), flux+`themed`엔 **생략**(방식 b). `_GUARDLESS_TMPLS = frozenset({"themed"})`.

- [ ] **Step 1: 무회귀 테스트를 S3 + 방식 b 기대값으로 갱신(먼저 RED)**

`apps/backend/tests/test_fal_gen.py`의 `test_themed_template_phrasing`(19–21줄)을 아래로 교체:

```python
def test_themed_template_phrasing():
    # S3 스타일 전환(2026-07-07, 의도된 무회귀 갱신):
    # "monster themed after X" → "the X itself brought to life, retaining silhouette".
    # 크리처-테마 → 물체-정체성. 스칼라 전투력·예산·타입상성 무관.
    p = build_creature_prompt("banana", "yellow banana", model="sdxl", tmpl="themed")
    assert "brought to life" in p
    assert "silhouette" in p
    assert "themed after" not in p
```

그리고 `test_flux_appends_positive_guard`(24–27줄, 파라미터화 포함)를 아래 **두 함수로 분리**해 교체:

```python
def test_flux_body_appends_positive_guard():
    # body(크리처-바디 스타일)는 flux에서 POSITIVE_GUARD 부착 유지.
    p = build_creature_prompt("banana", "yellow banana", model="flux", tmpl="body")
    assert "not a lifeless plain inanimate object" in p


def test_flux_themed_omits_positive_guard():
    # S3 전환(방식 b, 사용자 승인): themed(S3)는 flux에서도 guard 생략 — spike 조건(가드
    # 없음)과 일치. "living creature character" 가드가 물체-실루엣 보존을 희석하지 않도록.
    p = build_creature_prompt("banana", "yellow banana", model="flux", tmpl="themed")
    assert "not a lifeless plain inanimate object" not in p
```

- [ ] **Step 2: 테스트 실행 → 실패 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py::test_themed_template_phrasing tests/test_fal_gen.py::test_flux_themed_omits_positive_guard -v`
Expected: FAIL 둘 다 — 현재 `_THEMED`가 `"themed after..."`라 `"brought to life"` assert 실패; 현재 flux+themed는 guard를 부착하므로 `"not a lifeless..." not in p` 실패.

- [ ] **Step 3: `_THEMED`/`_THEMED_NO_DESC` 교체 + guard 생략 조건 추가**

(3a) `apps/backend/app/integrations/fal_gen.py:44-53`를 아래로 교체(근거 주석 55–57 유지):

```python
_THEMED = (
    "the {object} ({description}) itself brought to life as a character — "
    "retaining its original silhouette, exact shape and proportions, "
    "adding only expressive eyes, a small mouth and minimal tiny limbs, "
    "in the style of a Pixar object character, stylized game art, "
    "centered full body, plain background"
)
_THEMED_NO_DESC = (
    "the {object} itself brought to life as a character — "
    "retaining its original silhouette, exact shape and proportions, "
    "adding only expressive eyes, a small mouth and minimal tiny limbs, "
    "in the style of a Pixar object character, stylized game art, "
    "centered full body, plain background"
)
```

(3b) `GENERIC_OBJECT = "object"` 상수 근처(76줄 부근)에 `_GUARDLESS_TMPLS` 추가:

```python
# S3 전환(방식 b): themed(물체-정체성) 경로는 자체 문구가 강해 POSITIVE_GUARD 생략 —
# spike 조건(가드 없음)과 일치, "living creature" 가드가 물체-실루엣 보존을 희석하지 않도록.
_GUARDLESS_TMPLS = frozenset({"themed"})
```

(3c) `build_creature_prompt`(89–99줄)의 guard 부착 조건 1줄만 수정:

```python
    if not MODELS[model].supports_negative and tmpl not in _GUARDLESS_TMPLS:   # Flux 등: 회피를 positive로 (themed=S3는 생략)
        prompt = f"{prompt}; {POSITIVE_GUARD}"
```

(`TEMPLATES` 맵·키·시그니처·`_BODY`/`_BODY_NO_DESC` 무변경.)

- [ ] **Step 4: `fal_gen` 전체 테스트 그린 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py -v`
Expected: PASS (all). 특히 확인 —
- `test_creature_prompt_all_combos_inject_object_no_braces[themed-*]`: `"coffee mug"` 주입·no-braces 여전히 통과(guard 생략은 object 주입과 무관).
- `test_flux_no_desc_has_no_empty_parens`: S3 `_THEMED_NO_DESC`에 괄호 없어 `"()"` 미포함 통과.
- `test_flux_body_appends_positive_guard` / `test_flux_themed_omits_positive_guard`: 방식 b 분리 통과.
- `test_sdxl_has_no_positive_guard`: sdxl(body) 여전히 guard 없음 통과.
- `test_registry_keys`: `TEMPLATES == {"body","themed"}` 통과(키 보존).

- [ ] **Step 5: 명시적 staging + 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_fal_gen.py
git commit -m "feat(gen): themed 템플릿 → S3 문구(물체 자체가 살아남·실루엣 유지) + themed 경로 POSITIVE_GUARD 생략(방식 b, spike 조건 정합) — 의도된 스타일 전환"
```

---

### Task 2: 포즈 프롬프트 → object-어휘 세트

**Files:**
- Modify: `apps/backend/app/integrations/fal_gen.py:138-155`
- Test: `apps/backend/tests/test_fal_gen.py:105-108`, `apps/backend/tests/test_pose_generation.py:151-162`

**Interfaces:**
- Consumes: `_pose_instr(kind, attack_type)` (기존 시그니처 그대로) — `"walk"→WALK_INSTR`, `"attack"+"ranged"→ATTACK_RANGED_INSTR`, else `ATTACK_MELEE_INSTR`.
- Produces: 3개 포즈 상수가 object-어휘 방출. 공통 마커 `"object silhouette"`, `"biological"`, `"small limbs"` + WALK=`"identical"`,`"walking"` / MELEE=`"melee"`,`"lunging"` / RANGED=`"ranged"`,`"firing"`. `_walk_args`가 `WALK_INSTR`을 참조(자동 추종), Kontext arg 구조(steps 28·guidance 2.5) 불변.

- [ ] **Step 1: 포즈 문구 테스트를 object-어휘로 갱신(먼저 RED)**

`apps/backend/tests/test_fal_gen.py`의 `test_walk_instr_mentions_identity_and_walking`을 아래로 교체:

```python
def test_walk_instr_mentions_identity_and_walking():
    # S3 전환(2026-07-07): 크리처-어휘 → object-어휘. "the object walking on its small
    # limbs" + 생물화 금지 가드(spike에서 포즈 생물반전 억제 검증). 의도된 갱신.
    assert "identical" in WALK_INSTR
    assert "walking" in WALK_INSTR
    assert "object silhouette" in WALK_INSTR
    assert "small limbs" in WALK_INSTR
    assert "biological" in WALK_INSTR
```

`apps/backend/tests/test_pose_generation.py`의 두 wording 테스트를 아래로 교체:

```python
async def test_pose_instr_attack_melee_wording():
    """S3 전환 — melee: object-정체성 보존(생물화 금지) + 근접 돌진 문구."""
    instr = fal_gen._pose_instr("attack", "melee")
    assert "identical" in instr
    assert "melee" in instr and "lunging" in instr
    assert "object silhouette" in instr and "biological" in instr and "small limbs" in instr


async def test_pose_instr_attack_ranged_wording():
    """S3 전환 — ranged: object-정체성 보존(생물화 금지) + 원거리 발사 문구."""
    instr = fal_gen._pose_instr("attack", "ranged")
    assert "identical" in instr
    assert "ranged" in instr and "firing" in instr
    assert "object silhouette" in instr and "biological" in instr and "small limbs" in instr
```

- [ ] **Step 2: 테스트 실행 → 실패 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py::test_walk_instr_mentions_identity_and_walking tests/test_pose_generation.py::test_pose_instr_attack_melee_wording tests/test_pose_generation.py::test_pose_instr_attack_ranged_wording -v`
Expected: FAIL — 현재 프롬프트는 `"creature identical"`/`"same body shape"`라 `"object silhouette"`·`"small limbs"`·`"biological"` assert에서 AssertionError.

- [ ] **Step 3: 3개 포즈 상수를 object-어휘로 교체**

`apps/backend/app/integrations/fal_gen.py:138-155`를 아래로 교체(위쪽 근거 주석 136–137, 144–145는 유지):

```python
WALK_INSTR = (
    "Keep this object-creature identical — same object silhouette, exact shape, "
    "proportions, colors, and face. Do NOT make it more biological or animal-like. "
    "Change only the pose: the object walking on its small limbs, mid-stride, "
    "legs apart. Plain background."
)

# attack 포즈: 병종(attack_type)별. WALK_INSTR과 같은 object-정체성 보존 preamble(생물화
# 금지) + 포즈 지시. spike(2026-07-07)에서 생물반전 억제 검증된 object-어휘 계열.
ATTACK_MELEE_INSTR = (
    "Keep this object-creature identical — same object silhouette, exact shape, "
    "proportions, colors, and face. Do NOT make it more biological or animal-like. "
    "Change only the pose: mid-attack, lunging forward with a melee strike on its "
    "small limbs, aggressive. Plain background."
)
ATTACK_RANGED_INSTR = (
    "Keep this object-creature identical — same object silhouette, exact shape, "
    "proportions, colors, and face. Do NOT make it more biological or animal-like. "
    "Change only the pose: mid-attack, firing/projecting a ranged attack forward on "
    "its small limbs, aiming. Plain background."
)
```

(`_pose_instr`/`_pose_args`/`_walk_args`/`generate_pose`/`generate_walk` 시그니처·로직 무변경.)

- [ ] **Step 4: 관련 테스트 그린 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py tests/test_pose_generation.py -v`
Expected: PASS (all). 특히 `test_walk_args_kontext_params`(`a["prompt"] == WALK_INSTR` — 상수 참조라 자동 추종)·attack 캐시 파이프라인 테스트 불변 통과.

- [ ] **Step 5: 명시적 staging + 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_fal_gen.py apps/backend/tests/test_pose_generation.py
git commit -m "feat(pose): walk/attack 포즈 프롬프트 → object-어휘(물체 실루엣 유지·생물화 금지, melee/ranged 각각) — spike 검증 계열"
```

---

### Task 3: 전체 그린 + 골든 불변 검증 게이트

**Files:**
- 코드 변경 없음(검증 전용). 필요 시 발견 결함만 수정.

**Interfaces:**
- Consumes: T1·T2 완료분.
- Produces: 백엔드 전체 그린 증거 + 골든/Dart 무접촉 증거(구조적) + 기기 검증 체크리스트 핸드오프.

- [ ] **Step 1: 백엔드 전체 스위트 그린**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest -q`
Expected: PASS (all). repo 통합 테스트가 postgres/pgvector를 요구하면 `docker compose up -d` 선행(불가 시 해당 통합 테스트만 스킵되고 순수 테스트 전부 그린임을 로그로 명시).

- [ ] **Step 2: 변경 표면이 백엔드-파이썬 문구에 국한됨을 증명(골든 불변 by construction)**

Run: `cd /Users/lim_younghoon/Desktop/snapforge && git diff --name-only main...HEAD`
Expected: 딱 3개 —
```
apps/backend/app/integrations/fal_gen.py
apps/backend/tests/test_fal_gen.py
apps/backend/tests/test_pose_generation.py
```
Dart/`sim`/`render`/골든 픽스처 파일이 **하나도** 없음 → 전투 골든·`flutter test` 불변(본 트랙 미접촉). 이 사실을 검증 노트로 기록.

- [ ] **Step 3: 구조 무변경(문구만) 확인**

Run: `cd /Users/lim_younghoon/Desktop/snapforge && git diff main...HEAD -- apps/backend/app/integrations/fal_gen.py`
Expected: 변경 hunk가 (1) `_THEMED`/`_THEMED_NO_DESC`/`WALK_INSTR`/`ATTACK_MELEE_INSTR`/`ATTACK_RANGED_INSTR`의 **문자열 리터럴 라인** + (2) 방식 b 승인 예외 = `_GUARDLESS_TMPLS` 상수 1개 + `build_creature_prompt`의 guard 조건 1줄, **딱 여기까지만** 국한. 함수 def 시그니처·`TEMPLATES`/`MODELS` 맵·`DEFAULT_*` 라인은 diff에 없음. (그 외 변경 있으면 결함 — 되돌린다.)

- [ ] **Step 4: 검증 완료 기록(커밋 없음)**

전체 그린 로그 + Step 2/3 증거를 리뷰에 첨부. 코드 변경 없으므로 커밋 없음.

---

## Definition of Done

- [ ] `feat/object-identity` 브랜치에 T1·T2 커밋 2개(명시 staging).
- [ ] `DEBUG=false pytest` 전부 그린.
- [ ] `git diff --name-only main...HEAD` = 백엔드 파이썬 3파일뿐(골든/Dart 무접촉 증명).
- [ ] `fal_gen.py` diff가 문자열 리터럴 라인에 국한(구조 무변경).
- [ ] point 4(구 카드: 신규만 자동 S3, 기존은 [아트 재생성] 수동) — 추가 작업 0, 정책 그대로.

## 완료 후 기기 검증(수동 — 코드 아님)

`flutter run --dart-define=BACKEND_URL=...` (실기기, 2콜 파이프라인)로:
- **(a) 물체 인식성:** 형태가 서로 다른 새 물체 2~3개 촬영 → 생성 카드가 원래 물체로 알아보이나. (약하면 → 해석 노트의 POSITIVE_GUARD 발산이 첫 튜닝 노브.)
- **(b) 포즈 형태 유지:** 같은 카드의 걷기/공격 포즈에서도 물체 실루엣 유지되나(생물반전 없나).
- **(c) 재생성 사슬:** 기존 카드 하나 상세 → [아트 재생성] → S3로 idle 갱신 + 포즈 사슬 리셋(motionPending) → walk/attack 재완성 → 다시 편성 가능. (기존 [[deck-eligibility-v1]] 게이트 재사용, 신규 배관 0.)

## 비목표 (범위 밖)

- 모듈형 visualFeatures 파라미터/`visual_features` 컬럼/인식 필드/Alembic 6번째 — 별도 트랙(설계문서 존재, 미구현). S3 스타일이 먼저 랜딩해야 그 트랙의 "features=None byte-identical" 베이스라인이 S3 위에서 정의됨(순서 의존성).
- `POSITIVE_GUARD` **문구** 자체 object-어휘화 — 본 플랜은 themed 경로에서 guard를 *생략*(방식 b)만 함. 가드 문구 자체 수정은 body 경로에도 영향이라 별도(필요 시 기기 검증 후).
- `body` 템플릿 변경 — A/B 대안으로 그대로 유지.
- Dart/전투 sim/골든 — 무접촉.

## Self-Review

**Spec coverage(사용자 범위 1~4 + 체크포인트):**
- 범위1(themed→S3, DEFAULT_TMPL·A/B 노브 유지, 무회귀 갱신) → T1. ✅
- 범위2(포즈 object-어휘, melee/ranged 각각, 크리처-어휘 diff 명시) → T2. ✅
- 범위3(visualFeatures 주입 슬롯 = `({description})` 유지) → T1 템플릿이 `{description}` 슬롯 보존 + 해석 노트. ✅
- 범위4(구 카드 정책 유지, 추가 작업 0) → DoD·비목표에 명시, 코드 작업 없음. ✅
- POSITIVE_GUARD 정합(방식 b, 사용자 승인) → T1 Step 3b/3c(`_GUARDLESS_TMPLS` + 조건 1줄) + Step 1/2 테스트 분리(body-부착/themed-생략). ✅
- 체크포인트(구조 무변경/문구만 + 승인된 단일 예외) → T3 Step 3 diff 게이트(문자열 리터럴 + guard 조건 1줄 + `_GUARDLESS_TMPLS`까지만). ✅
- 체크포인트(무회귀 갱신 근거 명시) → T1/T2 주석 + Global Constraints. ✅
- 체크포인트(전체 그린 + 골든 불변) → T3 Step 1/2. ✅

**Placeholder scan:** 모든 코드 스텝에 실제 문자열/명령/기대 출력 포함. TBD/TODO 없음. ✅

**Type/이름 일관성:** 상수명(`_THEMED`,`_THEMED_NO_DESC`,`WALK_INSTR`,`ATTACK_MELEE_INSTR`,`ATTACK_RANGED_INSTR`)·함수명(`build_creature_prompt`,`_pose_instr`,`_walk_args`) 전 태스크 동일. 테스트 assert 마커(`"brought to life"`,`"silhouette"`,`"object silhouette"`,`"small limbs"`,`"biological"`,`"walking"`,`"melee"`,`"lunging"`,`"ranged"`,`"firing"`)가 T1/T2 신규 문자열에 실제 포함됨을 교차 확인 완료. ✅
