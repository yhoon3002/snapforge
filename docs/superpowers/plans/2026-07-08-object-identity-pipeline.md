# Object-Identity 파이프라인 (typicalShape + temperament) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** 촬영→카드 생성이 물체를 **카테고리 전형 형태(typicalShape)로 몸을 짓고** 물체별 **성격(temperament: dark/cool/good)**을 입힌 수집형 몬스터를 만들도록, 인식에 2필드 + canonical에 2컬럼 + 생성 프롬프트에 2슬롯을 가산한다. 스탯·타입상성·전투 무관(순수 코스메틱).

**Architecture:** 기존 `description`(전형 영어 묘사) 핸드오프 패턴을 그대로 답습해 **`typicalShape`(전형 지오메트리 문구) + `temperament`(enum-in-app: dark/cool/good)** 2필드를 인식→클라 payload→generate-art로 왕복시키고, `canonical_item`에 2컬럼으로 캐시(HIT 재사용·regen 일관), `fal_gen`에 **신규 `monster` 템플릿**(R3/R4 검증: 물체=몸+성격 레지스터, DEFAULT)을 추가해 주입. `body`/`themed`(S3)는 A/B 대안으로 무변경 유지.

**Tech Stack:** Python 3.9 / FastAPI / SQLModel(asyncpg) / Alembic / Anthropic SDK / pytest. 백엔드 전용 — Dart/전투 sim/골든 무접촉.

## Global Constraints

- **순수 코스메틱 · 스탯 무관.** typicalShape/temperament는 아트 프롬프트에만 쓰고 **스탯·element·effect·rarity·cost·타입상성·dedup·canonical_key에 절대 관여 안 함**(CLAUDE.md 절대 규칙). temperament는 카드 정체성(canonical_key)과 무관 — dedup 로직 무접촉.
- **가산 확장 · 후방호환.** 2컬럼 nullable(None ≡ 기본값). 구 캐시 행·구 클라 무영향. `parse_draft`/`normalize_card`(정체성·스탯) 무변경(dict 전체 통과). 기존 인식/정규화 테스트 무수정.
- **body/themed byte-identical.** `build_creature_prompt(tmpl="body")`·`(tmpl="themed")` 출력 **비트 동일**(신규는 `monster` 템플릿뿐) → 기존 `test_fal_gen` body/themed 조합 테스트 **무수정 그린 = 무회귀**. 신규는 monster 전용 테스트.
- **DEFAULT_TMPL = "monster".** 신규 생성은 monster 스타일. 구 캐시 카드는 캐시 sprite 유지(재생성 전까지) — 기존 "신규만 자동" 정책 답습.
- **temperament enum(in-app str): `("dark","cool","good")`, DEFAULT="cool".** DB enum 신설 안 함(attack_type/effect_key 선례 = 평문 nullable str). 미상/None → "cool".
- **temperament 레지스터 문구:** dark/good은 R4 검증(락). **cool은 provisional**(R4에서 fierce로 붕괴 → 아래 문구는 "중립" 재정의안. ⚠️ 머지 전 cool 미니-스파이크 1회로 검증, dark/good은 확정).
- **명시 staging.** `git add -A` 금지 — 미커밋 dev 파일 보호([[explicit-staging-rule]]).
- **브랜치:** `feat/object-identity-pipeline` (main 기준).
- **테스트:** `cd apps/backend && DEBUG=false .venv/bin/python -m pytest`. repo 통합은 `snapforge_test`(pgvector). Alembic head 현재 = `bf5c1322705a`.

---

## 확정 결정 (착수 전 확인 — 사용자 승인 대기 항목 명시)

| # | 결정 | 근거 / 대안 |
|---|------|------------|
| D1 | **신규 `monster` 템플릿 추가**(themed 대체 아님), DEFAULT_TMPL="monster" | themed(S3)/body A/B 보존 + 기존 테스트 무회귀. 대안(themed 덮어쓰기)은 S3 폐기 + themed 테스트 rebaseline 필요 → 비채택. |
| D2 | **temperament 결정 주체 = Claude 인식**(타입 파생 아님) | 사용자 확정: 포켓몬 원리("물체가 성격 시사") + 타입파생은 원소 내 수렴 재도입. |
| D3 | **visualFeatures 트랙 supersede.** 색/마킹 field 신설 안 함 — typicalShape(지오메트리)가 차별성 목적을 R3/R4에서 이미 달성 | 색/마킹 differentiation은 v2 옵션(백로그). 설계문서 `2026-07-07-creature-differentiation-design.md`는 이 플랜으로 대체. |
| D4 | **regen([아트 재생성]) 범위 밖** | 현재 미구현(설계만). 본 플랜=신규 카드 자동. 구 카드 regen은 별도 후속(저장 photo 재인식→typicalShape/temperament만 취함, 정체성 보존). |
| D5 | **cool 레지스터 문구 provisional** | R4서 cool=fierce 붕괴. 아래 "중립" 재정의안 + 머지 전 미니-스파이크 검증. dark/good 락. |

---

## 데이터 흐름 (전 구간)

```
recognize: draft_card_from_photo → draft{...,typicalShape,temperament}
  → 추출·살균(_safe/coerce) → RecognizeResponse(+typicalShape,+temperament)  [description 선례]
클라 payload 왕복 → RecognitionInput(+typicalShape,+temperament)
generate-art: recog dict → generate_art → _generate_sprite(key,description,typicalShape,temperament,...)
  → generate → _build_args → build_creature_prompt(geometry=typicalShape, temperament=temperament)
  → card_to_values(+typical_shape,+temperament) → upsert(canonical_item 2컬럼)
HIT: item_to_card(+typical_shape,+temperament 무해 노출) — 클라 미사용
```

## File Structure

- **Modify** `app/models/canonical_item.py`: `typical_shape: Optional[str]`, `temperament: Optional[str]` 2컬럼(nullable) + 상수 `TEMPERAMENTS`/`DEFAULT_TEMPERAMENT`.
- **Create** `alembic/versions/<rev>_add_typical_shape_temperament.py`: 6번째 마이그(down_revision=`bf5c1322705a`), add_column 2개(sa.String nullable).
- **Modify** `app/services/canonical_repo.py`: `card_to_values`·`item_to_card`·`_UPSERT_COLS` **3곳 동시** + temperament coerce.
- **Modify** `app/integrations/claude_card.py`: `_PROMPT`에 typicalShape/temperament 스키마+지시(anti-skew), `FALLBACK_DRAFT` 2필드.
- **Modify** `app/services/card_pipeline.py`: `recognize`(draft에서 추출·살균·coerce → 응답), `generate_art`/`_generate_sprite`(threading), 상수.
- **Modify** `app/schemas/card.py`: `RecognizeResponse`·`RecognitionInput`에 `typicalShape:str=""`, `temperament:str="cool"`.
- **Modify** `app/routers/cards.py`: `recognize_endpoint`·`generate_art_endpoint` 2필드 wiring + X-Gen-Config echo.
- **Modify** `app/integrations/fal_gen.py`: `_MONSTER`/`_MONSTER_NO_GEO` 템플릿 + `TEMPLATES["monster"]` + `DEFAULT_TMPL` + `_GUARDLESS_TMPLS`에 monster + `_TEMPERAMENT_PHRASES`/`DEFAULT_TEMPERAMENT` + `build_creature_prompt`(geometry/temperament 파라미터) + `_build_args`/`generate` threading.
- **Tests**: `test_migrations.py`, `test_canonical_repo.py`, `test_recognition_handoff.py`(또는 신규), `test_fal_gen.py`, `test_cards_endpoint.py`, `test_card_pipeline_cache.py` 확장.

---

### Task 1: canonical_item 2컬럼 + Alembic 6번째

**Files:**
- Modify: `app/models/canonical_item.py` (attack_retry_count 뒤, 82–83줄 근처)
- Create: `alembic/versions/<rev>_add_typical_shape_temperament.py`
- Test: `tests/test_migrations.py`

**Interfaces:**
- Produces: `CanonicalItem.typical_shape: Optional[str]`, `CanonicalItem.temperament: Optional[str]` (nullable, default None). 상수 `TEMPERAMENTS=("dark","cool","good")`, `DEFAULT_TEMPERAMENT="cool"`.

- [ ] **Step 1: 컬럼 존재 테스트(먼저 RED)**

`tests/test_migrations.py`에 추가:

```python
def test_typical_shape_temperament_columns_present(sync_engine):
    insp = inspect(sync_engine)
    cols = {c["name"] for c in insp.get_columns("canonical_item")}
    assert "typical_shape" in cols
    assert "temperament" in cols
```

(파일 상단에 `from sqlalchemy import inspect`가 이미 있으면 재사용; `sync_engine` 픽스처는 기존 컬럼 테스트가 쓰는 것과 동일하게.)

- [ ] **Step 2: 실행 → 실패 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_migrations.py::test_typical_shape_temperament_columns_present -v`
Expected: FAIL — 컬럼 없음(마이그 전).

- [ ] **Step 3: 모델 컬럼 + 상수 추가**

`app/models/canonical_item.py`의 `attack_retry_count` 정의(83줄) 바로 뒤에 추가:

```python
    # 크리처 정체성/성격(순수 코스메틱, 아트 프롬프트 전용). nullable·None≡기본값.
    # typical_shape = 카테고리 전형 지오메트리 문구(R3: 비아이코닉 물체 인식 해결).
    # temperament = 성격 레지스터(R4: 물체별 dark/cool/good 범위). 스탯·dedup·canonical_key 무관.
    typical_shape: Optional[str] = Field(default=None, nullable=True)
    temperament: Optional[str] = Field(default=None, nullable=True)  # None ≡ DEFAULT_TEMPERAMENT
```

파일 하단 상수 구역(POSE_ATTACK 뒤, 103줄 근처)에 추가:

```python
# temperament 값(평문 str; None ≡ DEFAULT_TEMPERAMENT). 아트 성격 레지스터(코스메틱).
TEMPERAMENTS = ("dark", "cool", "good")
DEFAULT_TEMPERAMENT = "cool"
```

- [ ] **Step 4: Alembic 6번째 생성(수동 검토)**

```bash
cd apps/backend && DEBUG=false .venv/bin/python -m alembic revision -m "add typical_shape temperament"
```

생성 파일을 아래로 편집(autogenerate 대신 수동 — 2컬럼만 명시, down_revision 확인):

```python
"""add typical_shape temperament

Revision ID: <생성된 rev>
Revises: bf5c1322705a
"""
from alembic import op
import sqlalchemy as sa

revision = "<생성된 rev>"
down_revision = "bf5c1322705a"
branch_labels = None
depends_on = None


def upgrade() -> None:
    op.add_column("canonical_item", sa.Column("typical_shape", sa.String(), nullable=True))
    op.add_column("canonical_item", sa.Column("temperament", sa.String(), nullable=True))


def downgrade() -> None:
    op.drop_column("canonical_item", "temperament")
    op.drop_column("canonical_item", "typical_shape")
```

- [ ] **Step 5: 마이그 적용 + 테스트 그린**

```bash
cd apps/backend && DEBUG=true .venv/bin/python -m app.scripts.reset_db   # drop + upgrade head
DEBUG=false .venv/bin/python -m pytest tests/test_migrations.py -v
```
Expected: PASS(신규 컬럼 테스트 + 기존 drift/head 단일 그린).

- [ ] **Step 6: 명시 staging + 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/models/canonical_item.py apps/backend/alembic/versions/<rev>_add_typical_shape_temperament.py apps/backend/tests/test_migrations.py
git commit -m "feat(model): canonical_item typical_shape·temperament 2컬럼 + Alembic 6번째(nullable·코스메틱)"
```

---

### Task 2: repo 왕복(card_to_values / item_to_card / _UPSERT_COLS)

**Files:**
- Modify: `app/services/canonical_repo.py:15-51`
- Test: `tests/test_canonical_repo.py`

**Interfaces:**
- Consumes: T1 컬럼.
- Produces: `card_to_values(card,...)`가 `card["typicalShape"]`/`card["temperament"]`를 `typical_shape`/`temperament` 컬럼값으로 매핑(temperament coerce: 미상→DEFAULT). `item_to_card(item)`가 `typicalShape`/`temperament` 키로 역매핑. `_UPSERT_COLS`에 2컬럼 포함(누락 시 저장 no-op).

- [ ] **Step 1: 왕복 테스트(먼저 RED)**

`tests/test_canonical_repo.py`에 추가(기존 `session` 픽스처 사용):

```python
async def test_typical_shape_temperament_roundtrip(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common",
            "typicalShape": "a tall cylindrical bottle body, a screw cap",
            "temperament": "dark"}
    vals = repo.card_to_values(card, key="k1", source_b64="s", degraded=False)
    assert vals["typical_shape"] == "a tall cylindrical bottle body, a screw cap"
    assert vals["temperament"] == "dark"
    assert "typical_shape" in repo._UPSERT_COLS and "temperament" in repo._UPSERT_COLS
    item = await repo.upsert(session, values=vals, force=False)
    back = repo.item_to_card(item)
    assert back["typicalShape"] == "a tall cylindrical bottle body, a screw cap"
    assert back["temperament"] == "dark"


async def test_temperament_coerce_default_when_missing(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common"}
    vals = repo.card_to_values(card, key="k2", source_b64="s", degraded=False)
    assert vals["temperament"] == "cool"   # DEFAULT_TEMPERAMENT
    assert vals["typical_shape"] is None
```

- [ ] **Step 2: 실행 → 실패 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_canonical_repo.py::test_typical_shape_temperament_roundtrip tests/test_canonical_repo.py::test_temperament_coerce_default_when_missing -v`
Expected: FAIL — card_to_values에 키 없음(KeyError 아님, .get 미존재로 assert 실패).

- [ ] **Step 3: repo 3곳 확장**

`app/services/canonical_repo.py` 상단 import에 추가:

```python
from app.models.canonical_item import ATTACK_MELEE, CanonicalItem, DEFAULT_TEMPERAMENT, TEMPERAMENTS
```

`_UPSERT_COLS`(15–20줄)에 2컬럼 추가:

```python
_UPSERT_COLS = (
    "canonical_name", "element_type", "rarity",
    "base_attack", "base_health", "base_speed", "base_special",
    "canonical_key", "effect_key", "attack_type",
    "sprite_base64", "source_image_base64", "category", "degraded",
    "typical_shape", "temperament",
)
```

`card_to_values`(23–39줄) 리턴 dict에 추가(closing `}` 앞, `capture_count` 근처):

```python
        "typical_shape": card.get("typicalShape") or None,
        "temperament": _coerce_temperament(card.get("temperament")),
```

`item_to_card`(42–51줄) 리턴 dict에 추가:

```python
        "typicalShape": item.typical_shape or "",
        "temperament": item.temperament or DEFAULT_TEMPERAMENT,
```

`card_to_values` 위에 coerce 헬퍼 추가:

```python
def _coerce_temperament(t) -> str:
    """미상/None/비허용 → DEFAULT. enum 방어(평문 str 컬럼이라 값 검증은 여기)."""
    return t if t in TEMPERAMENTS else DEFAULT_TEMPERAMENT
```

- [ ] **Step 4: 테스트 그린**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_canonical_repo.py -v`
Expected: PASS(신규 2 + 기존 왕복 무회귀).

- [ ] **Step 5: 명시 staging + 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/services/canonical_repo.py apps/backend/tests/test_canonical_repo.py
git commit -m "feat(repo): typical_shape·temperament 왕복 3곳(card_to_values·item_to_card·_UPSERT_COLS)+coerce"
```

---

### Task 3: 인식 확장(프롬프트 + 추출 + 스키마 + 엔드포인트)

**Files:**
- Modify: `app/integrations/claude_card.py:10-49`
- Modify: `app/schemas/card.py` (RecognizeResponse, RecognitionInput)
- Modify: `app/services/card_pipeline.py` (recognize + 상수)
- Modify: `app/routers/cards.py:37-42` (recognize_endpoint)
- Test: `tests/test_recognition_handoff.py`, `tests/test_parse_draft.py`

**Interfaces:**
- Consumes: 없음(인식은 dict/schema 확장).
- Produces: `recognize()` 결과 dict에 `typicalShape:str`, `temperament:str` 키. `RecognizeResponse`·`RecognitionInput`에 동명 필드. 추출 = `_safe`(typicalShape)·`_coerce_temperament`(temperament, card_pipeline 로컬 or repo에서 import).

- [ ] **Step 1: 인식 추출/스키마 테스트(먼저 RED)**

`tests/test_recognition_handoff.py`에 추가(기존 recognize mock 패턴 재사용; draft mock에 신규 키 포함):

```python
def test_recognize_extracts_typical_shape_and_temperament(monkeypatch, ...):
    # draft_card_from_photo가 typicalShape/temperament 포함 draft 반환하도록 mock
    # (기존 recognize 테스트의 mock 구조 답습)
    ...
    assert out["typicalShape"] == "a tall cylindrical bottle body"
    assert out["temperament"] == "dark"


def test_recognize_temperament_defaults_when_missing(monkeypatch, ...):
    # draft에 temperament 없으면 "cool"
    ...
    assert out["temperament"] == "cool"
    assert out["typicalShape"] == ""    # 없으면 빈 문자열(description 선례)
```

`tests/test_parse_draft.py`: parse_draft는 dict 전체 통과 → 신규 키 보존 테스트 1개 추가:

```python
def test_parse_draft_passes_through_new_fields():
    d = parse_draft('{"typicalShape":"x","temperament":"good","name":"n"}')
    assert d["typicalShape"] == "x" and d["temperament"] == "good"
```

- [ ] **Step 2: 실행 → 실패 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_recognition_handoff.py -k "typical_shape or temperament" tests/test_parse_draft.py::test_parse_draft_passes_through_new_fields -v`
Expected: FAIL — recognize 응답에 키 없음.

- [ ] **Step 3a: 인식 프롬프트 확장 (claude_card.py)**

`_PROMPT`(10–42줄)의 JSON 스키마에 canonical_key 뒤에 2필드 추가(닫는 `}` 앞):

```python
    '"typicalShape": "short ENGLISH description of the CATEGORY-TYPICAL geometry/form of the '
    'object — its overall shape, main parts and materials, ignore brand/color/model '
    '(e.g. \\"a tall cylindrical bottle with a screw cap and a wraparound label\\", '
    '\\"a soft rectangular pouch with a flip lid and a wipe sheet\\"). 형태만, 판타지 금지", '
    '"temperament": "one of dark|cool|good — the creature personality suggested by the '
    'object itself (sharp/dangerous→dark, soft/cozy/cute→good, functional/neutral→cool). '
    '물체의 본래 성격에서 판정하고 한쪽으로 쏠리지 말 것(도감처럼 범위 있게)"}\n'
```

`_PROMPT` 하단 지시부에 anti-skew 한 줄 추가(rarity 지시 근처):

```python
    "typicalShape는 카테고리 전형 형태(개체 아님). temperament는 물체 성격 힌트(코스메틱·전투 무관): "
    "날카롭/위험=dark, 포근/귀엽/식물=good, 도구/중립=cool. dark/good/cool 어느 하나로 몰지 말 것. "
```

`FALLBACK_DRAFT`(45–49줄)에 추가:

```python
    "typicalShape": "", "temperament": "cool",
```

- [ ] **Step 3b: recognize 추출 (card_pipeline.py)**

`app/services/card_pipeline.py` import에 추가:

```python
from app.models.canonical_item import DEFAULT_TEMPERAMENT, TEMPERAMENTS
from app.integrations.fal_gen import _safe as _safe_text  # 프롬프트 살균 재사용
```

`recognize()`의 `description = str(draft.get("description", ""))`(54줄) 뒤에 추가:

```python
    typical_shape = _safe_text(str(draft.get("typicalShape", "")))
    temperament = _coerce_temperament(draft.get("temperament"))
```

파일에 로컬 coerce 추가(repo와 중복 회피 위해 repo에서 import해도 됨 — 단순히):

```python
def _coerce_temperament(t) -> str:
    return t if t in TEMPERAMENTS else DEFAULT_TEMPERAMENT
```

`_retake()`(32–34줄)에 2필드 추가(retake도 스키마 일관):

```python
    return {"status": "retake", "card": None, "canonicalKey": "",
            "description": "", "typicalShape": "", "temperament": DEFAULT_TEMPERAMENT,
            "message": msg}
```

HIT 리턴(63–64줄)·MISS 리턴(66–67줄) 양쪽에 추가:

```python
                    "typicalShape": typical_shape, "temperament": temperament}
```

(HIT: `return {"status": "hit", "card": ..., "canonicalKey": key, "description": description, "typicalShape": typical_shape, "temperament": temperament}` / MISS 동일.)

- [ ] **Step 3c: 스키마 (schemas/card.py)**

`RecognizeResponse`(21–26줄)·`RecognitionInput`(29–40줄) 양쪽에 추가:

```python
    typicalShape: str = ""
    temperament: str = "cool"
```

- [ ] **Step 3d: 엔드포인트 wiring (cards.py)**

`recognize_endpoint`의 `RecognizeResponse(...)`(38–42줄)에 추가:

```python
                             typicalShape=out.get("typicalShape", ""),
                             temperament=out.get("temperament", "cool"),
```

- [ ] **Step 4: 테스트 그린**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_recognition_handoff.py tests/test_parse_draft.py tests/test_cards_endpoint.py -v`
Expected: PASS(신규 + 기존 인식/파싱/엔드포인트 무회귀; normalize_card·parse_draft 무변경 확인).

- [ ] **Step 5: 명시 staging + 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/integrations/claude_card.py apps/backend/app/schemas/card.py apps/backend/app/services/card_pipeline.py apps/backend/app/routers/cards.py apps/backend/tests/test_recognition_handoff.py apps/backend/tests/test_parse_draft.py
git commit -m "feat(recognize): typicalShape·temperament 인식 필드 + 핸드오프(anti-skew·description 선례)"
```

---

### Task 4: 생성 주입(monster 템플릿 + build_creature_prompt + threading)

**Files:**
- Modify: `app/integrations/fal_gen.py:44-133`
- Modify: `app/services/card_pipeline.py` (generate_art, _generate_sprite)
- Modify: `app/routers/cards.py:45-75` (generate_art_endpoint, X-Gen-Config)
- Test: `tests/test_fal_gen.py`, `tests/test_card_pipeline_cache.py`

**Interfaces:**
- Consumes: T2(저장), T3(인식 필드).
- Produces: `build_creature_prompt(canonical_key, description, *, model, tmpl, geometry=None, temperament=None)`. `tmpl="monster"` → 물체=몸+지오메트리+성격 레지스터 프롬프트. `TEMPLATES` = {body, themed, monster}. `DEFAULT_TMPL="monster"`. `generate(...)`·`_generate_sprite(...)`·`generate_art(...)`가 geometry(=typicalShape)/temperament 전달.

- [ ] **Step 1: build_creature_prompt monster 테스트(먼저 RED)**

`tests/test_fal_gen.py`에 추가:

```python
def test_monster_template_injects_object_geometry_temperament():
    p = build_creature_prompt("sports_drink", "a sports drink",
                              model="flux", tmpl="monster",
                              geometry="a tall cylindrical bottle with a screw cap",
                              temperament="dark")
    assert "sports drink" in p
    assert "a tall cylindrical bottle with a screw cap" in p    # 지오메트리 주입
    assert "dark-type" in p                                     # dark 레지스터 문구
    assert "{" not in p and "}" not in p


def test_monster_no_geometry_fallback_no_empty_parens():
    p = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                              geometry="", temperament="good")
    assert "banana" in p
    assert "()" not in p          # 지오메트리 없으면 빈 괄호 금지
    assert "starter Pokemon" in p # good 레지스터


def test_monster_temperament_defaults_when_none():
    p = build_creature_prompt("mug", "", model="flux", tmpl="monster",
                              geometry="", temperament=None)
    # None → DEFAULT_TEMPERAMENT("cool") 레지스터
    assert "cool" in p.lower()


def test_registry_keys_include_monster():
    assert set(TEMPLATES) == {"body", "themed", "monster"}
    assert DEFAULT_TMPL == "monster"
```

(기존 `test_registry_keys`가 `{"body","themed"}`를 단언하면 위로 대체 — 의도된 확장.)

- [ ] **Step 2: 실행 → 실패 확인**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py -k "monster or registry" -v`
Expected: FAIL — monster 템플릿·파라미터 없음.

- [ ] **Step 3a: monster 템플릿 + 레지스터 문구 + build_creature_prompt (fal_gen.py)**

`TEMPLATES` 정의(58–61줄) 위에 monster 템플릿 추가(R3/R4 검증 문구):

```python
# monster(R3/R4 검증·기본): 물체 형태(typicalShape)가 실루엣 지배 + 성격 레지스터(temperament).
# {geometry} 있으면 괄호로 형태 명시, 없으면 생략. {temperament}=레지스터 문구.
_MONSTER = (
    "{temperament}; its whole body and silhouette ARE a {object} ({geometry}), the "
    "{object}'s shape dominating the entire silhouette, with a characterful face, eyes and "
    "small limbs; appealing stylized collectible creature game art, a single cute-cool "
    "character, NOT a gory horror demon, no excessive gore or flames; centered full body, "
    "plain background"
)
_MONSTER_NO_GEO = (
    "{temperament}; its whole body and silhouette ARE a {object}, the {object}'s shape "
    "dominating the entire silhouette, with a characterful face, eyes and small limbs; "
    "appealing stylized collectible creature game art, a single cute-cool character, NOT a "
    "gory horror demon, no excessive gore or flames; centered full body, plain background"
)
```

`TEMPLATES`(58–61줄)에 monster 추가 + DEFAULT_TMPL 변경(66줄) + _GUARDLESS_TMPLS(83줄):

```python
TEMPLATES = {
    "body": (_BODY, _BODY_NO_DESC),
    "themed": (_THEMED, _THEMED_NO_DESC),
    "monster": (_MONSTER, _MONSTER_NO_GEO),
}
...
DEFAULT_TMPL = "monster"          # R4 검증 스타일 = 기본
...
_GUARDLESS_TMPLS = frozenset({"themed", "monster"})   # monster는 자체 anti-demon 가드 보유
```

레지스터 문구 상수 추가(GENERIC_OBJECT 근처 80줄):

```python
# temperament → 레지스터 문구. dark/good=R4 검증(락). cool=provisional(중립 재정의·머지 전 미니스파이크).
_TEMPERAMENT_PHRASES = {
    "dark": "a sleek sinister dark-type collectible monster, menacing and cool but appealing, "
            "like a ghost or dark-type Pokemon",
    "cool": "a calm, cool, composed collectible creature-monster, sturdy and balanced, "
            "neither cute nor scary",
    "good": "a bright, friendly, good-natured collectible creature, cute-cool with big "
            "expressive eyes, like a cheerful starter Pokemon",
}
DEFAULT_TEMPERAMENT = "cool"
```

`build_creature_prompt`(96–106줄)를 아래로 교체(monster 분기 추가, body/themed 경로 byte-identical 유지):

```python
def build_creature_prompt(canonical_key: str | None, description: str | None,
                          *, model: str = "sdxl", tmpl: str = "body",
                          geometry: str | None = None,
                          temperament: str | None = None) -> str:
    """model/tmpl은 MODELS/TEMPLATES 키여야 함(엔드포인트가 400 검증).
    monster 템플릿만 geometry(typicalShape)/temperament(레지스터) 사용; body/themed는 무시."""
    obj = _safe(canonical_key).replace("_", " ").strip() or GENERIC_OBJECT
    if tmpl == "monster":
        geo = _safe(geometry)
        phrase = _TEMPERAMENT_PHRASES.get(temperament, _TEMPERAMENT_PHRASES[DEFAULT_TEMPERAMENT])
        with_geo, no_geo = TEMPLATES["monster"]
        prompt = (with_geo if geo else no_geo).format(object=obj, geometry=geo, temperament=phrase)
    else:
        desc = _safe(description)
        with_desc, no_desc = TEMPLATES[tmpl]
        prompt = (with_desc if desc else no_desc).format(object=obj, description=desc)
    if not MODELS[model].supports_negative and tmpl not in _GUARDLESS_TMPLS:
        prompt = f"{prompt}; {POSITIVE_GUARD}"
    return prompt
```

- [ ] **Step 3b: _build_args / generate threading (fal_gen.py)**

`_build_args`(109–116줄+) 시그니처에 geometry/temperament 추가하고 build_creature_prompt에 전달:

```python
def _build_args(canonical_key, description, *, seed, model, tmpl, guidance,
                geometry=None, temperament=None) -> dict:
    spec = MODELS[model]
    args: dict = {
        "prompt": build_creature_prompt(canonical_key, description, model=model, tmpl=tmpl,
                                        geometry=geometry, temperament=temperament),
        ...
```

`generate(...)` 시그니처·호출에 geometry/temperament 추가(async def generate → _build_args로 전달). (기존 seed/model/tmpl/guidance 옆에 `geometry: str | None = None, temperament: str | None = None`.)

- [ ] **Step 3c: 파이프라인 threading (card_pipeline.py)**

`_generate_sprite`(70–100줄) 시그니처에 추가 + generate 호출에 전달:

```python
async def _generate_sprite(canonical_key, description, *, model=DEFAULT_MODEL,
                           tmpl=DEFAULT_TMPL, guidance=DEFAULT_GUIDANCE,
                           geometry=None, temperament=None) -> tuple:
    ...
    gen = await generate(canonical_key, description, seed=attempt, model=model,
                         tmpl=tmpl, guidance=guidance,
                         geometry=geometry, temperament=temperament)
```

`generate_art`(103–124줄): recognition에서 추출 + _generate_sprite·card_to_values로:

```python
    key = canonical_slug(str(recognition.get("canonicalKey", "")))
    description = str(recognition.get("description", ""))
    typical_shape = str(recognition.get("typicalShape", "")) or None
    temperament = recognition.get("temperament")
    sprite_b64, degraded, cacheable, seed = await _generate_sprite(
        key, description, model=model, tmpl=tmpl, guidance=guidance,
        geometry=typical_shape, temperament=temperament)
    card = dict(recognition)
    card["spriteBase64"] = sprite_b64
    # card_to_values가 card["typicalShape"]/card["temperament"]를 저장(dict(recognition)에 이미 포함)
```

(card = dict(recognition) → recognition의 typicalShape/temperament가 card에 그대로 → card_to_values가 저장. 별도 세팅 불필요.)

- [ ] **Step 3d: 엔드포인트 X-Gen-Config echo (cards.py)**

`generate_art_endpoint`의 X-Gen-Config(73–74줄)에 temperament/geometry-유무 echo(디버깅):

```python
    tshape = recog.get("typicalShape") or ""
    response.headers["X-Gen-Config"] = (
        f"model={model};tmpl={tmpl};guidance={g_str};seed={out.get('seed', 0)};"
        f"temperament={recog.get('temperament','cool')};geometry={'y' if tshape else 'n'}")
```

- [ ] **Step 4: 테스트 그린(무회귀 포함)**

Run: `cd apps/backend && DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py tests/test_card_pipeline_cache.py tests/test_cards_endpoint.py -v`
Expected: PASS. 특히 —
- body/themed 조합 테스트 **무수정 그린**(byte-identical, monster 분기가 그 경로 무영향).
- 신규 monster 4테스트 그린.
- 파이프라인 캐시 테스트: typicalShape/temperament가 저장·왕복(mock generate).

- [ ] **Step 5: 명시 staging + 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/integrations/fal_gen.py apps/backend/app/services/card_pipeline.py apps/backend/app/routers/cards.py apps/backend/tests/test_fal_gen.py apps/backend/tests/test_card_pipeline_cache.py
git commit -m "feat(gen): monster 템플릿(물체=몸+지오메트리+temperament) 기본 + build_creature_prompt 2슬롯 threading — R3/R4 검증"
```

---

## Definition of Done

- [ ] `feat/object-identity-pipeline`에 T1~T4 커밋(명시 staging).
- [ ] `DEBUG=false pytest` 전부 그린. body/themed byte-identical(무수정 그린) + monster 신규 테스트.
- [ ] `git diff --name-only main...HEAD` = 백엔드 파이썬만(Dart/sim/골든 0 — 골든 불변 by construction).
- [ ] 스탯·element·effect·rarity·cost·dedup·canonical_key 무접촉(코스메틱 순수) — repo/normalize diff에 스탯 로직 변경 0.

## 머지 전 필수 체크포인트

- **⚠️ cool 미니-스파이크(D5).** T4 완료 후 머지 전, `_TEMPERAMENT_PHRASES["cool"]` 중립 재정의안을 R4식 미니-스파이크(3물체×2seed)로 확인 — cool이 dark/good과 구분되는 중립으로 나오나(fierce 재붕괴 아님). 실패 시 cool 문구만 조여 재확인. dark/good은 락(재검증 불필요).
- **기기 검증(수동).** 새 물체 2~3개 촬영 → (a) 물체 인식·차별 (b) 성격이 물체별로 dark/cool/good 갈리나 (c) 골든/전투 무영향(코스메틱).

## 비목표 (백로그)

- **regen([아트 재생성])** — 구 카드 typical_shape/temperament backfill·재생성(저장 photo 재인식→정체성 보존). 별도 플랜(D4).
- **visualFeatures(색/마킹/재질)** — typicalShape로 차별성 달성, 색/마킹은 v2(D3).
- temperament의 per-user 분리(현재 글로벌 canonical) — A1 멀티유저 하드닝과 함께.
- Alembic downgrade는 dev 편의(prod 롤백 아님).

## Self-Review

**Spec coverage(사용자 요청):**
- 인식 필드 typicalShape → T3(프롬프트+추출+스키마). ✅
- 인식 필드 temperament(enum dark/cool/good + anti-skew) → T3(프롬프트 anti-skew 지시)+T2(coerce). ✅
- canonical 컬럼 2개(Alembic) → T1. ✅
- build_creature_prompt {geometry}/{temperament} 슬롯 → T4(monster 템플릿+파라미터). ✅
- visualFeatures 합류 → D3(supersede) 명시. ✅
- 코스메틱·스탯무관·dedup안전·기존패턴 동형 → Global Constraints. ✅

**Placeholder scan:** 코드 스텝 실제 문자열/명령/기대. `<rev>`(Alembic revision id)는 생성 시 확정 — 유일한 런타임 확정값(플레이스홀더 아님·명시). 인식 테스트 mock 구조는 "기존 recognize 테스트 패턴 답습"으로 지시(기존 파일 구조 의존) — 구현자가 기존 mock을 읽어 맞춤.

**Type/이름 일관성:** `typical_shape`/`temperament`(컬럼·snake) vs `typicalShape`/`temperament`(payload·camel) 매핑 T2/T3 일관. `TEMPERAMENTS`/`DEFAULT_TEMPERAMENT`(canonical_item 상수) T1 정의 → T2·T3·T4 import. `build_creature_prompt(geometry=,temperament=)` 시그니처 T4 정의 → generate/_build_args/_generate_sprite/generate_art 전 구간 동일 kwarg. monster 템플릿 마커(`dark-type`/`starter Pokemon`/`cool`)가 T4 테스트 assert와 문구 교차확인 완료.
