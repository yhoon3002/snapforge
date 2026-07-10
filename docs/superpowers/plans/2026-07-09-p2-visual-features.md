# P2 visualFeatures Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 인식이 반환하는 카테고리-전형 색·마킹 시그니처(`visualFeatures`)를 neutral-monster 아트 프롬프트에 주입해 범주 내 시각 차별(색이 임의로 나오던 문제)을 해결한다.

**Architecture:** P1(creature-identity-flip)이 깐 4-표면 코스메틱 배관(인식 `_PROMPT` → canonical 컬럼 → 생성 템플릿 → `/regenerate`)에 필드 하나를 **가산**한다. `geometry_style`(P1, 7번째 컬럼)이 지나간 seam을 `visual_features`(8번째)가 그대로 따라간다. 순수 코스메틱 — dedup/스탯/effect/cost/전투 sim 무접촉. D6 미니 스파이크(`spike_visual_features.py`)에서 features-in-monster가 (a)색 입힘·(b)형태 무회귀 검증 완료.

**Tech Stack:** FastAPI + SQLModel(async, asyncpg) + Alembic + PostgreSQL(pgvector) / Flutter(Dart) / Claude 멀티모달 인식 · fal Flux t2i.

## Global Constraints

- **코스메틱 격리(CLAUDE.md 절대 규칙).** `visual_features`는 **아트 프롬프트 전용**. `canonical_key`·dedup·스탯·effect·rarity·타입상성·cost·전투 sim에 **절대 관여 안 함**. 프롬프트에 "카테고리 전형, 개체색/브랜드 아님" 명시.
- **명시적 staging만.** 각 태스크 커밋은 그 태스크가 만진 파일만 `git add <경로>`. **`git add -A` 금지**([[explicit-staging-rule]]) — 미커밋 dev 파일(특히 `card_gen_service.dart` 로컬 튜널 URL) 보호.
- **nullable None-safe.** `visual_features` nullable, `None ≡ 없음`(구 행 안전, `attack_type` NULL→melee 패턴 동형). 자동 백필 없음(수동 재생성만).
- **byte-identical 무회귀.** `themed`/`body`/`sdxl` 조합·`features=None` monster는 **문자열 불변** → 기존 `build_creature_prompt` 테스트 무수정 그린 = 무회귀 증명.
- **전투 골든 불변.** 생성 파이프라인만 — `flutter test` 전투 sim/렌더 골든 무접촉.
- **백엔드 테스트 = `DEBUG=false pytest`** (repo/마이그 통합은 `snapforge_test` pgvector DB, `tests/conftest.py`가 `alembic upgrade head`).
- **⚠️ 실행 전제:** 루트 `docker compose up -d`로 Postgres(pgvector) 기동 + `cd apps/backend && alembic upgrade head`(또는 `DEBUG=true python -m app.scripts.reset_db`)로 스키마 최신화. **T1 autogenerate는 라이브 DB가 이전 head(`dd081e11c113`)여야 정확.**
- **커밋 트레일러:** 모든 커밋 메시지 끝에
  `Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>`

## visual_features 데이터 형태 (확정)
`visual_features: Optional[str]` — **콤마-join 문자열**(list 아님). 근거: 스파이크 검증 지시문의 출력 형태 + 형제 컬럼 `typical_shape`(prose-string·`_safe` 코어스)와 동형. 코어스 헬퍼는 **list·str 모두 허용** → 각 `_safe`·빈값 제거·≤4개 콤마-join. `FALLBACK_DRAFT` 기본값 = `""`.

## Task ↔ 사용자 6-포인트 ↔ ⭐ 체크포인트
- **T1** = 컬럼+마이그(8번째) — 포인트 2. ⭐ **1컬럼 노이즈 0**.
- **T2** = 인식 `_PROMPT`+FALLBACK+추출 — 포인트 1.
- **T3** = 왕복 seam 전수(card_to_values·item_to_card·_UPSERT_COLS)+스키마+핸드오프 — 포인트 3. ⭐ **3곳 전수**.
- **T4** = `_MONSTER {features}` 슬롯+생성 배선 — 포인트 4. ⭐ **features=None byte-identical**.
- **T5** = `/regenerate` 코스메틱 세트 합류 — 포인트 5.
- **T6** = 클라 배선 — 포인트 6. ⭐ **round-trip + 터널 제외**.

의존 순서: **T1 → T2 → T3 → T4 → T5 → T6** (각 태스크는 앞 태스크가 만든 필드/컬럼에 의존).

---

## File Structure (touch map)

| 파일 | 태스크 | 책임 |
|------|-------|------|
| `apps/backend/app/models/canonical_item.py` | T1 | `visual_features` 컬럼 선언 |
| `apps/backend/alembic/versions/*_add_visual_features.py` | T1 | 8번째 마이그(add_column, nullable) |
| `apps/backend/app/integrations/claude_card.py` | T2 | `_PROMPT` visualFeatures 필드 + FALLBACK |
| `apps/backend/app/services/card_pipeline.py` | T2·T4·T5 | 추출 코어스 + 생성/재생성 features 배선 |
| `apps/backend/app/services/canonical_repo.py` | T3·T5 | 왕복 3곳 + apply_regeneration |
| `apps/backend/app/schemas/card.py` | T3 | RecognizeResponse·RecognitionInput 필드 |
| `apps/backend/app/routers/cards.py` | T3 | recognize_endpoint 매핑 |
| `apps/backend/app/integrations/fal_gen.py` | T4 | `_MONSTER {surface}` 슬롯 + build_creature_prompt/generate features |
| `apps/mobile/lib/data/card_gen_service.dart` | T6 | RecognitionResult·parseRecognize·raw |
| `apps/backend/tests/*` · `apps/mobile/test/data/card_gen_service_test.dart` | 전 태스크 | TDD |

---

### Task 1: `visual_features` 컬럼 + 8번째 마이그레이션

**Files:**
- Modify: `apps/backend/app/models/canonical_item.py` (geometry_style 컬럼 선언 뒤)
- Create: `apps/backend/alembic/versions/<autogen>_add_visual_features.py`
- Test: `apps/backend/tests/test_migrations.py`

**Interfaces:**
- Produces: `CanonicalItem.visual_features: Optional[str]`(nullable). 마이그 down_revision = `dd081e11c113`.

- [ ] **Step 1: 컬럼-존재 실패 테스트 추가**

`apps/backend/tests/test_migrations.py`에 `test_typical_shape_temperament_columns_present` 바로 뒤에 추가:

```python
async def test_visual_features_column_present(session):
    """8번째 마이그레이션: canonical_item에 visual_features 컬럼(nullable)."""
    conn = await session.connection()
    rows = await conn.execute(text(
        "SELECT column_name, is_nullable FROM information_schema.columns "
        "WHERE table_name='canonical_item' AND column_name='visual_features'"))
    cols = {r[0]: r[1] for r in rows}
    assert cols == {"visual_features": "YES"}
```

- [ ] **Step 2: 모델 컬럼 추가 → 드리프트 테스트가 실패하는지 확인**

`apps/backend/app/models/canonical_item.py`의 `geometry_style` 선언(파일 내 `geometry_style: Optional[str] = Field(...)` 줄) **바로 뒤**에 추가:

```python
    # visualFeatures(P2): 카테고리-전형 색/마킹 시각 시그니처(콤마-join 문자열, 순수 코스메틱).
    # None ≡ 없음(플립/features 전 생성 행) — 재생성 버튼 노출 신호. 아트 프롬프트 전용.
    visual_features: Optional[str] = Field(default=None, nullable=True)
```

Run: `cd apps/backend && DEBUG=false pytest tests/test_migrations.py::test_no_drift_baseline_matches_models tests/test_migrations.py::test_visual_features_column_present -v`
Expected: **FAIL** — 드리프트 테스트가 "모델에 있으나 DB에 없는 visual_features" diff 보고 + column_present가 빈 dict.

- [ ] **Step 3: 마이그레이션 autogenerate**

Run: `cd apps/backend && alembic revision --autogenerate -m "add visual_features"`
생성 파일을 열어 **⭐ 노이즈 0 리뷰**: `upgrade()`가 **정확히 이 한 줄**인지 확인하고, autogenerate가 끼워 넣은 다른 op(enum·index·server_default·무관 컬럼)는 **전부 삭제**:

```python
def upgrade() -> None:
    op.add_column("canonical_item", sa.Column("visual_features", sa.String(), nullable=True))


def downgrade() -> None:
    op.drop_column("canonical_item", "visual_features")
```

`down_revision`이 `'dd081e11c113'`인지 확인(현 head). 아니면 수정.

- [ ] **Step 4: upgrade + 테스트 그린**

Run: `cd apps/backend && alembic upgrade head && DEBUG=false pytest tests/test_migrations.py -v`
Expected: **PASS** — 드리프트 빈 diff(노이즈 0) + column_present 그린.

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/models/canonical_item.py \
        apps/backend/alembic/versions/*_add_visual_features.py \
        apps/backend/tests/test_migrations.py
git commit -m "feat(gen): visual_features 컬럼(8번째 마이그·nullable 코스메틱)"
```

---

### Task 2: 인식 `_PROMPT` visualFeatures 필드 + FALLBACK + 추출 코어스

**Files:**
- Modify: `apps/backend/app/integrations/claude_card.py` (`_PROMPT`, `FALLBACK_DRAFT`)
- Modify: `apps/backend/app/services/card_pipeline.py` (`_coerce_visual_features`, `recognize`, `_retake`)
- Test: `apps/backend/tests/test_recognition_handoff.py`

**Interfaces:**
- Consumes: 없음(T1 컬럼과 독립).
- Produces: `recognize()` 반환 dict(hit/miss/retake)에 `"visualFeatures": str` 키. `card_pipeline._coerce_visual_features(v) -> str`(list|str→≤4 콤마-join sanitized, 빈값 "").

- [ ] **Step 1: 추출/코어스 실패 테스트 추가**

`apps/backend/tests/test_recognition_handoff.py` 끝에 추가:

```python
def test_coerce_visual_features_list_str_and_cap():
    from app.services.card_pipeline import _coerce_visual_features
    assert _coerce_visual_features(["a", "b", "c", "d", "e"]) == "a, b, c, d"   # ≤4 절단
    assert _coerce_visual_features("red, blue") == "red, blue"                  # str 통과
    assert _coerce_visual_features(None) == ""
    assert _coerce_visual_features("") == ""


@pytest.mark.asyncio
async def test_recognize_extracts_visual_features(monkeypatch):
    from tests.test_card_pipeline_cache import _patch
    draft = {**_CARD, "canonical_key": "bow", "description": "a bow",
             "visualFeatures": "brown wood, curved limbs, taut string"}
    _patch(monkeypatch, claude=draft)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["visualFeatures"] == "brown wood, curved limbs, taut string"


@pytest.mark.asyncio
async def test_recognize_visual_features_defaults_empty(monkeypatch):
    from tests.test_card_pipeline_cache import _patch
    draft = {**_CARD, "canonical_key": "bow", "description": "a bow"}
    _patch(monkeypatch, claude=draft)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["visualFeatures"] == ""
```

Run: `cd apps/backend && DEBUG=false pytest tests/test_recognition_handoff.py -k visual_features -v`
Expected: **FAIL** — `_coerce_visual_features` ImportError / `out`에 `visualFeatures` 키 없음(KeyError).

- [ ] **Step 2: `_coerce_visual_features` + recognize 추출 구현**

`apps/backend/app/services/card_pipeline.py`:

(a) 상단 상수 근처(`_T2I_RETRIES = 1` 뒤)에 헬퍼 추가:

```python
_MAX_VISUAL_FEATURES = 4


def _coerce_visual_features(v) -> str:
    """카테고리-전형 색/마킹 시각 시그니처. list|str 모두 허용 → 각 _safe·빈값 제거·≤4개
    콤마-join. 순수 코스메틱(아트 프롬프트 전용)·개체색 아님. 빈 값 → ''."""
    parts = v if isinstance(v, (list, tuple)) else str(v or "").split(",")
    cleaned = [s for s in (_safe_text(str(p)) for p in parts) if s][:_MAX_VISUAL_FEATURES]
    return ", ".join(cleaned)
```

(b) `_retake()` dict에 키 추가(`"geometryStyle": "",` 뒤):

```python
            "geometryStyle": "", "visualFeatures": "", "message": msg}
```

(c) `recognize()`에서 `geometry_style = ...` 줄 **뒤**에 추출 추가:

```python
    visual_features = _coerce_visual_features(draft.get("visualFeatures"))
```

(d) hit 반환 dict과 miss 반환 dict **양쪽**에 `"visualFeatures": visual_features` 추가(각 `"geometryStyle": geometry_style` 뒤):

```python
                    "geometryStyle": geometry_style,
                    "visualFeatures": visual_features}
```
(hit·miss 두 군데 동일하게.)

- [ ] **Step 3: 테스트 그린**

Run: `cd apps/backend && DEBUG=false pytest tests/test_recognition_handoff.py -k visual_features -v`
Expected: **PASS**.

- [ ] **Step 4: `_PROMPT` + FALLBACK 확장 (스파이크 검증 지시문)**

`apps/backend/app/integrations/claude_card.py`:

(a) `_PROMPT` 스키마의 `temperament` 필드 문자열이 `...범위 있게)"}\n'`로 닫히는 부분을 `...범위 있게)", '`로 바꾸고 그 뒤에 visualFeatures 필드 + 닫기를 삽입:

```python
    '물체의 본래 성격에서 판정하고 한쪽으로 쏠리지 말 것(도감처럼 범위 있게)", '
    '"visualFeatures": "2 to 4 SHORT comma-separated English phrases naming the '
    'CATEGORY-TYPICAL surface COLORS and MARKINGS of the category you chose (canonical_key) '
    '— what a generic member of that category looks like on its surface (e.g. banana: '
    'yellow skin, brown speckled tips; basketball: orange surface, black seam lines; '
    'toothbrush: white handle, colored bristles). Category-typical ONLY — do NOT use one '
    "specific unit's brand/flavor/variant color. If the category has no single typical "
    'color, use assorted bright colors. 순수 코스메틱(아트 전용)·dedup/스탯/effect 무관"}\n'
```

(b) 후행 한국어 가이드에서 `typicalShape는 카테고리 전형 형태...` 문장이 있는 줄 뒤에 한 줄 추가:

```python
    "visualFeatures는 카테고리 전형 색/마킹(개체색·브랜드 금지, 코스메틱·dedup 무관). "
```

(c) `FALLBACK_DRAFT`에 `"geometryStyle": ""` 뒤로 키 추가:

```python
    "typicalShape": "", "temperament": "cool", "geometryStyle": "",
    "visualFeatures": "",
}
```

- [ ] **Step 5: FALLBACK 회귀 확인 + 전체 인식 테스트**

Run: `cd apps/backend && DEBUG=false pytest tests/test_parse_draft.py tests/test_recognition_handoff.py -v`
Expected: **PASS** — 기존 parse/handoff 무회귀 + 신규 visualFeatures 그린.
(빠른 스모크: `python -c "from app.integrations.claude_card import FALLBACK_DRAFT; assert FALLBACK_DRAFT['visualFeatures']==''"`)

- [ ] **Step 6: Commit**

```bash
git add apps/backend/app/integrations/claude_card.py \
        apps/backend/app/services/card_pipeline.py \
        apps/backend/tests/test_recognition_handoff.py
git commit -m "feat(gen): 인식 _PROMPT에 visualFeatures(스파이크 지시문)+코어스+FALLBACK"
```

---

### Task 3: 왕복 seam 전수 (⭐ 3곳) + 스키마 + 핸드오프

**Files:**
- Modify: `apps/backend/app/services/canonical_repo.py` (`_UPSERT_COLS`, `card_to_values`, `item_to_card`)
- Modify: `apps/backend/app/schemas/card.py` (`RecognizeResponse`, `RecognitionInput`)
- Modify: `apps/backend/app/routers/cards.py` (`recognize_endpoint` 매핑)
- Test: `apps/backend/tests/test_canonical_repo.py`, `apps/backend/tests/test_recognition_handoff.py`

**Interfaces:**
- Consumes: T2의 `recognize()` dict `visualFeatures` 키.
- Produces: `card_to_values` vals에 `"visual_features"`; `item_to_card` dict에 `"visualFeatures"`; 스키마 두 모델에 `visualFeatures: str = ""`.

- [ ] **Step 1: 왕복 실패 테스트 추가**

`apps/backend/tests/test_canonical_repo.py` 끝에 추가:

```python
async def test_visual_features_roundtrip(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common",
            "visualFeatures": "yellow skin, brown speckles"}
    vals = repo.card_to_values(card, key="vf", source_b64="s", degraded=False)
    assert vals["visual_features"] == "yellow skin, brown speckles"
    assert "visual_features" in repo._UPSERT_COLS          # ⭐ _UPSERT_COLS 전수
    item = await repo.upsert(session, values=vals, force=False)
    assert repo.item_to_card(item)["visualFeatures"] == "yellow skin, brown speckles"


async def test_visual_features_empty_becomes_null(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common"}
    vals = repo.card_to_values(card, key="vf2", source_b64="s", degraded=False)
    assert vals["visual_features"] is None                 # 빈값 → NULL
    item = await repo.upsert(session, values=vals, force=False)
    assert repo.item_to_card(item)["visualFeatures"] == "" # NULL → ""
```

`apps/backend/tests/test_recognition_handoff.py` 끝에 추가(핸드오프 왕복):

```python
def test_recognition_input_dict_feeds_card_to_values_visual_features():
    payload = {**_RECOG_PAYLOAD, "visualFeatures": "orange surface, black seam lines"}
    recog = RecognitionInput(**payload).model_dump()
    vals = repo.card_to_values(dict(recog), key="ball", source_b64="s", degraded=False)
    assert vals["visual_features"] == "orange surface, black seam lines"
```

Run: `cd apps/backend && DEBUG=false pytest tests/test_canonical_repo.py -k visual_features tests/test_recognition_handoff.py::test_recognition_input_dict_feeds_card_to_values_visual_features -v`
Expected: **FAIL** — `visual_features` KeyError / `RecognitionInput`에 필드 없음(무시돼 dict에 없음).

- [ ] **Step 2: 왕복 3곳 구현**

`apps/backend/app/services/canonical_repo.py`:

(a) `_UPSERT_COLS` 튜플 마지막(`"typical_shape", "temperament", "geometry_style",` 뒤)에 추가:

```python
    "typical_shape", "temperament", "geometry_style", "visual_features",
)
```

(b) `card_to_values` 반환 dict의 `"geometry_style": ...` 뒤에 추가:

```python
        "geometry_style": _coerce_geometry_style(card.get("geometryStyle")),
        "visual_features": card.get("visualFeatures") or None,
    }
```

(c) `item_to_card` 반환 dict의 `"geometryStyle": ...` 뒤에 추가:

```python
        "geometryStyle": item.geometry_style or "",
        "visualFeatures": item.visual_features or "",
    }
```

- [ ] **Step 3: 스키마 + 라우터 매핑**

`apps/backend/app/schemas/card.py`: `RecognizeResponse`와 `RecognitionInput` **양쪽**의 `geometryStyle: str = ""` 줄 뒤에 추가:

```python
    geometryStyle: str = ""               # geometryStyle 레버(코스메틱)
    visualFeatures: str = ""              # 카테고리-전형 색/마킹(코스메틱, generate-art 핸드오프)
```

`apps/backend/app/routers/cards.py`: `recognize_endpoint`의 `RecognizeResponse(...)` 생성에서 `geometryStyle=out.get("geometryStyle", ""),` 뒤에 추가:

```python
                             geometryStyle=out.get("geometryStyle", ""),
                             visualFeatures=out.get("visualFeatures", ""),
                             message=out.get("message"))
```

- [ ] **Step 4: 테스트 그린 + 전 백엔드 회귀**

Run: `cd apps/backend && DEBUG=false pytest tests/test_canonical_repo.py tests/test_recognition_handoff.py tests/test_cards_endpoint.py -v`
Expected: **PASS** — 왕복·핸드오프·엔드포인트 그린, 기존 테스트 무회귀.

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/services/canonical_repo.py \
        apps/backend/app/schemas/card.py \
        apps/backend/app/routers/cards.py \
        apps/backend/tests/test_canonical_repo.py \
        apps/backend/tests/test_recognition_handoff.py
git commit -m "feat(gen): visual_features 왕복 3곳(card_to_values·item_to_card·_UPSERT_COLS)+스키마+핸드오프"
```

---

### Task 4: `_MONSTER {features}` 슬롯 + 생성 배선 (⭐ features=None byte-identical)

**Files:**
- Modify: `apps/backend/app/integrations/fal_gen.py` (`_MONSTER`, `_MONSTER_NO_GEO`, `build_creature_prompt`, `_build_args`, `generate`)
- Modify: `apps/backend/app/services/card_pipeline.py` (`_generate_sprite`, `generate_art`)
- Test: `apps/backend/tests/test_fal_gen.py`, `apps/backend/tests/test_card_pipeline_cache.py`

**Interfaces:**
- Consumes: T2 `recognize()` dict `visualFeatures`.
- Produces: `build_creature_prompt(..., features: str | None = None)`; `generate(..., features=None)`; `_generate_sprite(..., features=None)`. monster 템플릿에 `{surface}` 슬롯.

- [ ] **Step 1: 프롬프트 주입/byte-identical 실패 테스트 추가**

`apps/backend/tests/test_fal_gen.py` 끝에 추가:

```python
def test_monster_features_injected_after_geometry():
    p = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                              geometry="a curved body", temperament="good",
                              features="yellow skin, brown speckles")
    assert "its surface is yellow skin, brown speckles" in p
    # 위치 = geometry 직후, "one unified" 앞
    assert "a curved body; its surface is yellow skin, brown speckles; one unified" in p
    assert "{" not in p and "}" not in p


def test_monster_features_none_byte_identical():
    base = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                                 geometry="a curved body", temperament="good")
    none = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                                 geometry="a curved body", temperament="good",
                                 features=None)
    assert base == none                              # 기본=None
    assert "surface" not in base                     # 절 미주입(현행 byte-identical)
    assert "a curved body; one unified" in base
```

`apps/backend/tests/test_card_pipeline_cache.py` 끝에 추가(파이프라인 스레딩):

```python
async def test_generate_art_threads_visual_features_to_generate(monkeypatch):
    _patch(monkeypatch)
    captured = {}

    async def fake_generate(key, desc, *, seed=0, model="sdxl", tmpl="body",
                            guidance=None, geometry=None, temperament=None,
                            features=None):
        captured.update(features=features)
        return b"x"

    monkeypatch.setattr(cp, "generate", fake_generate)
    recog = {**_RECOG, "canonicalKey": "banana", "description": "x",
             "visualFeatures": "yellow skin, brown speckles"}
    await cp.generate_art(None, b"p", recog)
    assert captured == {"features": "yellow skin, brown speckles"}
```

Run: `cd apps/backend && DEBUG=false pytest tests/test_fal_gen.py -k "monster_features" tests/test_card_pipeline_cache.py -k visual_features -v`
Expected: **FAIL** — `features` kwarg 미지원(TypeError) / `surface` 미주입.

- [ ] **Step 2: monster 템플릿에 `{surface}` 슬롯 추가**

`apps/backend/app/integrations/fal_gen.py`:

`_MONSTER` 상수 — `: {geometry}; one unified` 를 `: {geometry}{surface}; one unified` 로:

```python
_MONSTER = (
    "{temperament}; its whole body is formed from a {object}: {geometry}{surface}; one unified "
    "creature-character with a characterful face, expressive eyes and small limbs; appealing "
    "stylized collectible creature game art; centered full body, plain background"
)
```

`_MONSTER_NO_GEO` 상수 — `from a {object}; one unified` 를 `from a {object}{surface}; one unified` 로:

```python
_MONSTER_NO_GEO = (
    "{temperament}; its whole body is formed from a {object}{surface}; one unified creature-character "
    "with a characterful face, expressive eyes and small limbs; appealing stylized "
    "collectible creature game art; centered full body, plain background"
)
```

- [ ] **Step 3: `build_creature_prompt` + `_build_args` + `generate`에 features 배선**

`build_creature_prompt` 시그니처에 `features` 추가(`temperament` 파라미터 뒤):

```python
def build_creature_prompt(canonical_key: str | None, description: str | None,
                          *, model: str = "sdxl", tmpl: str = "body",
                          geometry: str | None = None,
                          temperament: str | None = None,
                          features: str | None = None) -> str:
```

monster 분기(`if tmpl == "monster":` 블록)를 교체:

```python
    if tmpl == "monster":
        geo = _safe(geometry)
        feat = _safe(features)
        surface = f"; its surface is {feat}" if feat else ""
        phrase = _TEMPERAMENT_PHRASES.get(temperament, _TEMPERAMENT_PHRASES[DEFAULT_TEMPERAMENT])
        with_geo, no_geo = TEMPLATES["monster"]
        prompt = (with_geo if geo else no_geo).format(
            object=obj, geometry=geo, surface=surface, temperament=phrase)
```

`_build_args` 시그니처에 `features: str | None = None`(temperament 뒤) 추가하고 `build_creature_prompt(...)` 호출에 `features=features` 추가:

```python
def _build_args(canonical_key: str | None, description: str | None, *, seed: int,
                model: str, tmpl: str, guidance: float | None,
                geometry: str | None = None, temperament: str | None = None,
                features: str | None = None) -> dict:
    spec = MODELS[model]
    args: dict = {
        "prompt": build_creature_prompt(canonical_key, description, model=model, tmpl=tmpl,
                                        geometry=geometry, temperament=temperament,
                                        features=features),
```

`generate` 시그니처에 `features: str | None = None`(temperament 뒤) 추가하고 `_build_args(...)` 호출에 `features=features` 추가:

```python
async def generate(canonical_key: str | None, description: str | None, *,
                   seed: int = 0, model: str = "sdxl", tmpl: str = "body",
                   guidance: float | None = None,
                   geometry: str | None = None, temperament: str | None = None,
                   features: str | None = None) -> bytes:
    import fal_client  # 지연 임포트

    handler = await fal_client.submit_async(
        MODELS[model].model_id,
        arguments=_build_args(canonical_key, description, seed=seed, model=model,
                              tmpl=tmpl, guidance=guidance,
                              geometry=geometry, temperament=temperament,
                              features=features),
    )
```

- [ ] **Step 4: `_generate_sprite` + `generate_art` 배선**

`apps/backend/app/services/card_pipeline.py`:

`_generate_sprite` 시그니처에 `features: str | None = None`(temperament 뒤) 추가, `generate(...)` 호출에 `features=features` 추가:

```python
async def _generate_sprite(canonical_key: str, description: str, *,
                           model: str = DEFAULT_MODEL, tmpl: str = DEFAULT_TMPL,
                           guidance: float | None = DEFAULT_GUIDANCE,
                           geometry: str | None = None,
                           temperament: str | None = None,
                           features: str | None = None) -> tuple:
    ...
            gen = await generate(canonical_key, description, seed=attempt,
                                 model=model, tmpl=tmpl, guidance=guidance,
                                 geometry=geometry, temperament=temperament,
                                 features=features)
```

`generate_art`에서 `temperament = recognition.get("temperament")` 뒤에 추출 + `_generate_sprite` 호출에 전달:

```python
    temperament = recognition.get("temperament")
    features = recognition.get("visualFeatures")
    sprite_b64, degraded, cacheable, seed = await _generate_sprite(
        key, description, model=model, tmpl=tmpl, guidance=guidance,
        geometry=typical_shape, temperament=temperament, features=features)
```

- [ ] **Step 5: 테스트 그린 (byte-identical 무회귀 포함)**

Run: `cd apps/backend && DEBUG=false pytest tests/test_fal_gen.py tests/test_card_pipeline_cache.py -v`
Expected: **PASS** — 신규 features 주입·byte-identical + **기존 monster/themed/body 전 조합 무수정 그린**(⭐ 무회귀).

- [ ] **Step 6: Commit**

```bash
git add apps/backend/app/integrations/fal_gen.py \
        apps/backend/app/services/card_pipeline.py \
        apps/backend/tests/test_fal_gen.py \
        apps/backend/tests/test_card_pipeline_cache.py
git commit -m "feat(gen): _MONSTER {surface} 슬롯+features 배선(None byte-identical)"
```

---

### Task 5: `/regenerate` 코스메틱 세트에 features 합류

**Files:**
- Modify: `apps/backend/app/services/canonical_repo.py` (`apply_regeneration`)
- Modify: `apps/backend/app/services/card_pipeline.py` (`regenerate`)
- Test: `apps/backend/tests/test_card_pipeline_cache.py`

**Interfaces:**
- Consumes: T2 `_coerce_visual_features`, T4 `_generate_sprite(features=)`.
- Produces: `apply_regeneration(..., visual_features)`; 재생성이 `visual_features` 갱신(정체성·원자성 불변).

- [ ] **Step 1: 재생성 features 실패 테스트 추가**

`apps/backend/tests/test_card_pipeline_cache.py`의 `test_regenerate_swaps_cosmetic_set_and_resets_poses`에서 `fake_draft` 반환 dict에 `visualFeatures` 추가하고, 검증 어서션 추가:

```python
    async def fake_draft(*a, **k): return {"name":"IGNORE","element":"liquid","attack":99,
        "health":1,"speed":1,"special":1,"effect":"explode","rarity":"legendary",
        "canonical_key":"IGNORE","description":"d","typicalShape":"a mug body",
        "geometryStyle":"shape_description","temperament":"good",
        "visualFeatures":"glazed ceramic, ring handle"}
```
그리고 성공 검증 블록(`assert fresh.temperament == "good"` 뒤)에:

```python
    assert fresh.visual_features == "glazed ceramic, ring handle"   # 코스메틱 세트에 features 합류
```

Run: `cd apps/backend && DEBUG=false pytest tests/test_card_pipeline_cache.py::test_regenerate_swaps_cosmetic_set_and_resets_poses -v`
Expected: **FAIL** — `apply_regeneration`가 `visual_features` 미지원 / `fresh.visual_features` 미갱신.

- [ ] **Step 2: `apply_regeneration`에 visual_features 추가**

`apps/backend/app/services/canonical_repo.py`의 `apply_regeneration` 시그니처에 `visual_features` 추가하고 컬럼 세팅:

```python
async def apply_regeneration(session: AsyncSession, item: CanonicalItem, *,
                             sprite_b64: str, typical_shape, geometry_style,
                             temperament: str, visual_features=None) -> None:
    """재생성 원자 교체: 스프라이트 + 코스메틱 세트 + 포즈 리셋(idle 파생 무효화). 단일 커밋."""
    item.sprite_base64 = sprite_b64
    item.typical_shape = typical_shape
    item.geometry_style = geometry_style
    item.temperament = temperament
    item.visual_features = visual_features
```

- [ ] **Step 3: `regenerate`에서 features 추출·전달**

`apps/backend/app/services/card_pipeline.py`의 `regenerate`에서 `temperament = _coerce_temperament(...)` 뒤에 추출, `_generate_sprite`와 `apply_regeneration` 호출에 전달:

```python
    temperament = _coerce_temperament(draft.get("temperament"))
    visual_features = _coerce_visual_features(draft.get("visualFeatures")) or None
    sprite_b64, degraded, cacheable, seed = await _generate_sprite(
        key, description, model=model, tmpl=tmpl, guidance=guidance,
        geometry=typical_shape, temperament=temperament, features=visual_features)
    if sprite_b64 is None or not cacheable:   # placeholder → 커밋 안 함
        logger.warning("regenerate: gen failed key=%s → 원본 유지", key)
        return {"status": "gen_failed"}
    await repo.apply_regeneration(session, item, sprite_b64=sprite_b64,
        typical_shape=typical_shape, geometry_style=geometry_style,
        temperament=temperament, visual_features=visual_features)
```

- [ ] **Step 4: 테스트 그린 (성공 갱신 + 실패 무변경)**

Run: `cd apps/backend && DEBUG=false pytest tests/test_card_pipeline_cache.py -k regenerate -v`
Expected: **PASS** — 성공 시 `visual_features` 원자 갱신 + `test_regenerate_failure_leaves_original` 무회귀(커밋 안 됨→무변경).

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/services/canonical_repo.py \
        apps/backend/app/services/card_pipeline.py \
        apps/backend/tests/test_card_pipeline_cache.py
git commit -m "feat(gen): /regenerate 코스메틱 세트에 visual_features 합류(원자·정체성 불변)"
```

- [ ] **Step 6: 백엔드 전체 회귀**

Run: `cd apps/backend && DEBUG=false pytest -q`
Expected: **PASS** (전 스위트). 실패 시 해당 태스크로 복귀.

---

### Task 6: 클라 배선 (⭐ round-trip + 터널 제외)

**Files:**
- Modify: `apps/mobile/lib/data/card_gen_service.dart` (`RecognitionResult`, `parseRecognize`)
- Test: `apps/mobile/test/data/card_gen_service_test.dart`

**Interfaces:**
- Consumes: T3 recognize 응답 JSON `visualFeatures`.
- Produces: `RecognitionResult.visualFeatures`; `parseRecognize`가 `raw['visualFeatures']`로 generate-art 왕복.

> **⚠️ 커밋 위생(터널 보호):** `card_gen_service.dart`는 로컬 튜널 URL(`kBackendBaseUrl` 기본값) **미커밋 변경**을 품고 있음(세션 시작 `git status`에서 `M`). 배선 커밋에 이 URL이 섞이면 안 됨. **revert-stage-restore**로 처리(Step 4). T1–T5 동안 이 파일은 절대 `git add` 하지 말 것(명시적 staging).

- [ ] **Step 1: 왕복 실패 테스트 추가**

`apps/mobile/test/data/card_gen_service_test.dart`의 `'parseRecognize carries 3 cosmetic fields into raw'` 테스트를 4필드로 확장(같은 파일에 새 테스트로 추가):

```dart
  test('parseRecognize carries visualFeatures into raw (round-trip 생존)', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"miss",
       "card":{"name":"x","element":"metal","attack":25,"health":25,"speed":25,
                "special":25,"effect":"none","rarity":"common"},
       "canonicalKey":"banana","description":"a banana",
       "typicalShape":"a curved body","geometryStyle":"shape_description",
       "temperament":"good","visualFeatures":"yellow skin, brown speckles"}''')
        as Map<String, dynamic>);
    expect(r.visualFeatures, 'yellow skin, brown speckles');
    expect(r.raw['visualFeatures'], 'yellow skin, brown speckles'); // generate-art 핸드오프
  });
```

Run: `cd apps/mobile && flutter test test/data/card_gen_service_test.dart`
Expected: **FAIL** — `RecognitionResult`에 `visualFeatures` 게터 없음(컴파일 에러) / `raw`에 키 없음.

- [ ] **Step 2: `RecognitionResult`에 필드 추가**

`apps/mobile/lib/data/card_gen_service.dart`의 `RecognitionResult`에 `geometryStyle`/`temperament` 사이 패턴을 따라 필드 + 생성자 파라미터 추가:

```dart
  final String geometryStyle; // typicalShape의 스타일 태그(generate-art 핸드오프용)
  final String visualFeatures; // 카테고리-전형 색/마킹(generate-art monster surface용)
  final String temperament; // 인식 물체 성격 레지스터(generate-art monster tone용)
  final String? message; // retake 안내문
  RecognitionResult(this.status, this.card, this.canonicalKey, this.raw,
      {this.description = '',
      this.typicalShape = '',
      this.geometryStyle = '',
      this.visualFeatures = '',
      this.temperament = 'cool',
      this.message});
```

- [ ] **Step 3: `parseRecognize`에서 파싱 + raw 실기**

`parseRecognize`에서 `final tm = ...` 근처에 파싱 추가하고, raw dict과 생성자에 전달:

```dart
  final gs = j['geometryStyle'] as String? ?? '';
  final vf = j['visualFeatures'] as String? ?? '';
  final tm = j['temperament'] as String? ?? 'cool';
  return RecognitionResult(
    status,
    ownedCardFromResponse(card, id: id, canonicalKey: key),
    key,
    {
      ...card,
      'canonicalKey': key,
      'description': desc,
      'typicalShape': ts,
      'geometryStyle': gs,
      'visualFeatures': vf,
      'temperament': tm
    },
    description: desc,
    typicalShape: ts,
    geometryStyle: gs,
    visualFeatures: vf,
    temperament: tm,
  );
```

- [ ] **Step 4: 테스트 그린 (전 dart 스위트, 전투 골든 불변 확인)**

Run: `cd apps/mobile && flutter test test/data/card_gen_service_test.dart && flutter test`
Expected: **PASS** — 신규 왕복 + 기존 카드/전투 골든 전부 그린(생성 파이프라인만 변경, sim 무접촉).

- [ ] **Step 5: Commit — revert-stage-restore(터널 보호, stash 불필요)**

이 시점 파일 = **로컬 튜널 URL(상단 12–15줄)** + **visualFeatures 배선(83·101줄대)** 공존. 둘은 멀리 떨어져 있어 URL 줄만 교체하면 배선은 안 건드림. `git add <파일>`이 전부 스테이지하므로, **URL 줄을 커밋값으로 되돌린 뒤 커밋하고 다시 로컬값으로 복원**:

```bash
cd /Users/lim_younghoon/Desktop/snapforge
# a. 현재(로컬 튜널) URL과 커밋된 URL을 각각 기록해 둔다:
grep defaultValue apps/mobile/lib/data/card_gen_service.dart              # ← 로컬 튜널 URL(복원용)
git show HEAD:apps/mobile/lib/data/card_gen_service.dart | grep defaultValue  # ← 커밋된 URL(되돌릴 값)
```

- **revert:** Edit로 `kBackendBaseUrl`의 `defaultValue`를 **커밋된 URL**로 되돌린다(배선 줄은 그대로 유지). 이제 파일 = 커밋URL + 배선.
- **stage + commit:**

```bash
git add apps/mobile/lib/data/card_gen_service.dart apps/mobile/test/data/card_gen_service_test.dart
git diff --cached -- apps/mobile/lib/data/card_gen_service.dart | grep -i defaultValue \
  && echo "⛔ URL이 스테이지됨 — revert 다시" || echo "✅ URL 미포함, 배선만"
git commit -m "feat(gen): 클라 visualFeatures 배선(RecognitionResult·raw 왕복)

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>"
```

- **restore:** Edit로 `defaultValue`를 (a)에서 기록한 **로컬 튜널 URL**로 되돌린다 → 튜널 변경이 다시 미커밋 로컬 상태로 복귀.

> 요지: **커밋 diff = visualFeatures 배선만**. 스테이지 직전 `grep` 가드로 URL 유출을 차단(⭐ 터널 제외).

- [ ] **Step 6: 커밋 위생 검증**

Run: `git show --stat HEAD && git diff HEAD -- apps/mobile/lib/data/card_gen_service.dart | grep -i defaultValue || echo "OK: 튜널 URL 미커밋 상태 유지"`
Expected: 커밋에 `card_gen_service.dart`+테스트만, 워킹트리에 튜널 URL 변경이 여전히 미커밋(`git status`에 `M`).

---

## Self-Review (완료)

**Spec 커버리지(2026-07-09 스펙 P2 절):** visual_features 컬럼 8번째(T1) ✓ · `_PROMPT`+visualFeatures(T2) ✓ · `build_creature_prompt(features=)` None-byte-identical(T4) ✓ · `/regenerate` features 1필드 추가(T5) ✓ · 왕복 3곳(T3) ✓ · 클라 배선(T6) ✓ · 노출조건은 P1 `geometry_style==null`이 이미 커버(features 전용 조건 조정은 비목표로 보류 — 아래).

**타입 일관성:** `visualFeatures`(카멜, 핸드오프/스키마/dart) ↔ `visual_features`(스네이크, 컬럼/vals). `_coerce_visual_features(v)->str` 반환 str, 빈값 "" → `card_to_values`에서 `or None`으로 NULL 변환, `item_to_card`에서 `or ""` 복원 — `typical_shape` 선례와 동형.

**Placeholder 스캔:** 없음(전 스텝 실제 코드).

**의도적 비목표(스펙 후방호환·비목표 절):**
- P2 재생성 노출조건을 `visual_features==null && source!=null`로 세분하는 것은 **보류** — P1의 `geometry_style==null` 조건이 "플립+features 전 카드"를 이미 노출하므로 (플립과 features는 같은 재생성으로 함께 갱신) 실익 없음. features-only 노출이 필요해지면 fast-follow.
- `X-Gen-Config` 헤더에 features 플래그 추가 안 함(디버그 optional·스펙 미요구).
- features-only 경량 Claude 호출(재생성이 전체 인식 재호출) — v2 최적화(비목표).

---

## 실행 핸드오프
- **권장: Subagent-Driven** — T당 fresh 서브에이전트 + 2단계 리뷰(사용자 지정), 태스크 간 사용자 리뷰. ⭐ 체크포인트(T1 노이즈0·T3 3곳·T4 byte-identical·T6 터널제외)를 리뷰 게이트로.
- **전제:** `docker compose up -d` + `alembic upgrade head`(T1 autogenerate는 라이브 DB 필요). 백엔드 `DEBUG=false pytest`, 클라 `flutter test`.
