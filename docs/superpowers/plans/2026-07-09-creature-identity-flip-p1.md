# 크리처 정체성 플립 P1 (플립 + 재생성 스켈레톤) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 스윕 검증된 neutral-monster(geometry+temperament, negation-free) 스타일을 프로덕션 LIVE로 플립하고, 구 카드용 재생성 엔드포인트를 "코스메틱 세트 전부" 캐리로 세우는 것(P2 features 봉합면 포함).

**Architecture:** 백엔드 먼저(컬럼→인식 프롬프트→왕복→템플릿 문구→재생성 엔드포인트, 전부 pytest 독립검증) → 그다음 클라 3필드 배선을 **DEFAULT_TMPL 플립과 원자 커밋**으로 통합(플립만 먼저 가면 geometry 안 실린 채 monster LIVE). 코스메틱 필드는 dedup/스탯/canonical_key와 완전 격리(CLAUDE.md 절대 규칙).

**Tech Stack:** FastAPI + SQLModel(async asyncpg) + Alembic + pgvector / Flutter(Dart) / fal t2i / Anthropic Claude.

## Global Constraints
- **코스메틱 격리:** geometry(`typical_shape`)·`geometry_style`·`temperament`는 아트 프롬프트 전용. `canonical_key`·dedup·스탯·effect·rarity·cost·타입상성에 **절대 관여 안 함**.
- **byte-identical 심:** `themed`/`body`/sdxl 템플릿 상수·조합 **무변경** → 기존 `test_fal_gen.py` 그 조합 테스트 **무수정 그린**. `monster` 문구만 신동작.
- **전투 무접촉:** 생성 파이프라인만. `flutter test` 전투 골든 불변, `sim/` 무접촉.
- **커밋 위생:** 명시적 파일 staging만(`git add <경로>`), **`git add -A` 금지**(미커밋 dev 파일·spike·튜널 URL 보호).
- **DB 스키마 진실 = Alembic.** 새 컬럼 = nullable(구 행 안전, `attack_type` NULL→melee 선례).
- **테스트 실행:** 백엔드 `cd apps/backend && DEBUG=false pytest`, 클라 `cd apps/mobile && flutter test`.
- 상수: STAT_BUDGET=100, `geometry_style` 화이트리스트 = `("part_mapping","shape_description")`, None≡미상.

---

### Task 1: `geometry_style` 컬럼 + Alembic 7번째

**Files:**
- Modify: `apps/backend/app/models/canonical_item.py` (typical_shape/temperament 옆 필드 + 상수)
- Create: `apps/backend/alembic/versions/<hash>_add_geometry_style.py`
- Test: `apps/backend/tests/test_migrations.py` (기존 drift 테스트 — 모델+마이그 일치 시 그린)

**Interfaces:**
- Produces: `CanonicalItem.geometry_style: Optional[str]`, 상수 `GEOMETRY_STYLES = ("part_mapping","shape_description")`.

- [ ] **Step 1: 모델에 컬럼 + 상수 추가**

`canonical_item.py` — `typical_shape`/`temperament` 블록(89행 부근) 바로 아래에 추가:
```python
    # geometryStyle 레버(part_mapping|shape_description). 코스메틱·디버깅·재생성 노출 신호.
    # None ≡ 미상(플립 전 생성 행) — 재생성 버튼 노출 신호로 사용.
    geometry_style: Optional[str] = Field(default=None, nullable=True)
```
그리고 `TEMPERAMENTS` 상수 블록(112행 부근) 옆에:
```python
# geometry_style 값(평문 str; None ≡ 미상). geometryStyle 레버(코스메틱).
GEOMETRY_STYLES = ("part_mapping", "shape_description")
```

- [ ] **Step 2: Alembic 마이그레이션 생성**

Run: `cd apps/backend && alembic revision --autogenerate -m "add geometry_style"`
생성물을 **리뷰**(다른 컬럼 drift 없이 `geometry_style` add_column 1개만인지, down_revision=`b4ea8ca69053`). server_default 없음(nullable None). 예상 본문:
```python
def upgrade() -> None:
    op.add_column('canonical_item', sa.Column('geometry_style', sa.String(), nullable=True))

def downgrade() -> None:
    op.drop_column('canonical_item', 'geometry_style')
```

- [ ] **Step 3: 업그레이드 적용 + drift 테스트**

Run: `cd apps/backend && DEBUG=true python -m app.scripts.reset_db && DEBUG=false pytest tests/test_migrations.py -v`
Expected: PASS (모델 = 마이그 일치, autogenerate diff 없음, nullable noise 0).

- [ ] **Step 4: Commit**

```bash
git add apps/backend/app/models/canonical_item.py apps/backend/alembic/versions/*_add_geometry_style.py
git commit -m "feat(gen): canonical_item.geometry_style 컬럼 + Alembic 7번째(nullable 코스메틱)"
```

---

### Task 2: 인식 `_PROMPT` — geometryStyle 판단 + geometry 프로즈 승격(2b/2c)

**Files:**
- Modify: `apps/backend/app/integrations/claude_card.py` (`_PROMPT`, `FALLBACK_DRAFT`)
- Test: `apps/backend/tests/test_parse_draft.py`

**Interfaces:**
- Produces: 인식 드래프트 dict에 `"geometryStyle"` 키(part_mapping|shape_description|"") + 승격된 `"typicalShape"` 프로즈.

- [ ] **Step 1: FALLBACK 테스트(실패 먼저)**

`test_parse_draft.py`에 추가:
```python
def test_fallback_has_geometry_style():
    from app.integrations.claude_card import FALLBACK_DRAFT
    assert FALLBACK_DRAFT["geometryStyle"] == ""
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/backend && DEBUG=false pytest tests/test_parse_draft.py::test_fallback_has_geometry_style -v`
Expected: FAIL (KeyError 'geometryStyle')

- [ ] **Step 3: `_PROMPT` + FALLBACK 확장**

`claude_card.py` — `_PROMPT`의 `"typicalShape"` 항목을 **geometryStyle 필드 추가 + style-conditional 프로즈**로 교체. 기존:
```python
        '"typicalShape": "short ENGLISH description of the CATEGORY-TYPICAL geometry/form of the '
        'object — its overall shape, main parts and materials, ignore brand/color/model '
        '(e.g. \\"a tall cylindrical bottle with a screw cap and a wraparound label\\", '
        '\\"a soft rectangular pouch with a flip lid and a wipe sheet\\"). 형태만, 판타지 금지", '
```
로:
```python
        '"geometryStyle": "part_mapping | shape_description — if the object is normally HELD or '
        'WIELDED in the hand (tools, umbrella, hammer) use part_mapping; if it stands on its own '
        'or is a container (bottle, pouch, box, plush) use shape_description", '
        '"typicalShape": "ONE English sentence for the creature body, written in the chosen '
        'geometryStyle. part_mapping = map the CATEGORY-TYPICAL parts to creature anatomy so the '
        'WHOLE object stands on its own as one body and holds nothing, never a separate tool held '
        'in a hand (e.g. hammer: the handle is the upright standing body and legs, the head sits '
        'on top as the head; grips no tool). shape_description = the CATEGORY-TYPICAL overall form '
        'as ONE solid whole body, any lid/sheet/opening a small surface detail, never a container '
        'the creature climbs out of (e.g. wet-wipes: the soft pouch is the entire rounded body, '
        'the flip-lid and a peeking wipe are tiny details). 카테고리 전형만(개체색/브랜드 무시), '
        '판타지 금지", '
```
그리고 `FALLBACK_DRAFT`에 `"geometryStyle": ""` 추가(`"typicalShape": ""` 옆):
```python
    "typicalShape": "", "temperament": "cool", "geometryStyle": "",
```

- [ ] **Step 4: 통과 확인 + 기존 parse 무회귀**

Run: `cd apps/backend && DEBUG=false pytest tests/test_parse_draft.py -v`
Expected: PASS 전부(`parse_draft`는 dict 전체 통과라 기존 테스트 무영향).

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/integrations/claude_card.py apps/backend/tests/test_parse_draft.py
git commit -m "feat(recognize): geometryStyle 판단 + typicalShape 프로즈 승격(2b/2c) + FALLBACK"
```

---

### Task 3: geometryStyle 왕복(스키마·repo·pipeline·router)

**Files:**
- Modify: `apps/backend/app/schemas/card.py` (`RecognizeResponse`, `RecognitionInput`)
- Modify: `apps/backend/app/services/canonical_repo.py` (`_UPSERT_COLS`, `card_to_values`, `item_to_card`, `_coerce_geometry_style`)
- Modify: `apps/backend/app/services/card_pipeline.py` (`recognize` 반환, `_retake`, coerce)
- Modify: `apps/backend/app/routers/cards.py` (`recognize_endpoint` 반환, `X-Gen-Config`)
- Test: `apps/backend/tests/test_canonical_repo.py`, `apps/backend/tests/test_recognition_handoff.py`

**Interfaces:**
- Consumes: `GEOMETRY_STYLES` (Task 1).
- Produces: `canonical_repo._coerce_geometry_style(v) -> str|None`; 왕복 필드 `geometryStyle`.

- [ ] **Step 1: repo 왕복 테스트(실패 먼저)**

`test_canonical_repo.py`에 추가:
```python
def test_geometry_style_roundtrip():
    from app.services.canonical_repo import card_to_values, _coerce_geometry_style
    vals = card_to_values({"name":"x","element":"metal","attack":25,"health":25,
        "speed":25,"special":25,"effect":"none","rarity":"common",
        "geometryStyle":"part_mapping"}, key="k", source_b64=None, degraded=False)
    assert vals["geometry_style"] == "part_mapping"
    assert _coerce_geometry_style("bogus") is None
    assert _coerce_geometry_style("shape_description") == "shape_description"
    assert "geometry_style" in __import__("app.services.canonical_repo",
        fromlist=["_UPSERT_COLS"])._UPSERT_COLS
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/backend && DEBUG=false pytest tests/test_canonical_repo.py::test_geometry_style_roundtrip -v`
Expected: FAIL (ImportError `_coerce_geometry_style` / KeyError)

- [ ] **Step 3: repo 구현**

`canonical_repo.py` — import에 `GEOMETRY_STYLES` 추가:
```python
from app.models.canonical_item import (ATTACK_MELEE, CanonicalItem,
    DEFAULT_TEMPERAMENT, GEOMETRY_STYLES, TEMPERAMENTS)
```
coerce 헬퍼 추가(`_coerce_temperament` 옆):
```python
def _coerce_geometry_style(v) -> Optional[str]:
    """화이트리스트 외/None → None(코스메틱·미상 신호)."""
    return v if v in GEOMETRY_STYLES else None
```
`_UPSERT_COLS`에 `"geometry_style"` 추가(`"temperament"` 옆). `card_to_values` 반환 dict에:
```python
        "geometry_style": _coerce_geometry_style(card.get("geometryStyle")),
```
`item_to_card` 반환 dict에:
```python
        "geometryStyle": item.geometry_style or "",
```

- [ ] **Step 4: 스키마 + pipeline + router**

`schemas/card.py` — `RecognizeResponse`·`RecognitionInput` 양쪽에(temperament 옆):
```python
    geometryStyle: str = ""               # geometryStyle 레버(코스메틱)
```
`card_pipeline.py` — `_retake`에 `"geometryStyle": ""` 추가; `recognize`에서 추출 + 3반환(hit/miss)에 포함:
```python
    from app.services.canonical_repo import _coerce_geometry_style
    geometry_style = _coerce_geometry_style(draft.get("geometryStyle")) or ""
```
hit/miss 반환 dict 양쪽에 `"geometryStyle": geometry_style` 추가.
`routers/cards.py` — `recognize_endpoint` 반환에 `geometryStyle=out.get("geometryStyle", "")` 추가; `generate-art`의 `X-Gen-Config` 문자열에 `f";geometryStyle={recog.get('geometryStyle','') or 'n'}"` append.

- [ ] **Step 5: 통과 + 핸드오프 회귀**

Run: `cd apps/backend && DEBUG=false pytest tests/test_canonical_repo.py tests/test_recognition_handoff.py tests/test_cards_endpoint.py -v`
Expected: PASS 전부.

- [ ] **Step 6: Commit**

```bash
git add apps/backend/app/schemas/card.py apps/backend/app/services/canonical_repo.py apps/backend/app/services/card_pipeline.py apps/backend/app/routers/cards.py apps/backend/tests/test_canonical_repo.py
git commit -m "feat(gen): geometryStyle 왕복 3곳(card_to_values·item_to_card·_UPSERT_COLS)+스키마+핸드오프"
```

---

### Task 4: 생성 템플릿 문구 교체(neutral-monster, negation-free)

**Files:**
- Modify: `apps/backend/app/integrations/fal_gen.py` (`_MONSTER`, `_MONSTER_NO_GEO`)
- Test: `apps/backend/tests/test_fal_gen.py`

**Interfaces:**
- Consumes/Produces: `build_creature_prompt(tmpl="monster", geometry=, temperament=)` 신문구. themed/body 무변경(byte-identical).

- [ ] **Step 1: 신문구 테스트(실패 먼저) + byte-identical 가드 확인**

`test_fal_gen.py`에 추가(themed/body 기존 테스트는 그대로 둠 = 무회귀 가드):
```python
def test_monster_neutral_negation_free():
    from app.integrations.fal_gen import build_creature_prompt
    p = build_creature_prompt("hammer", "", model="flux", tmpl="monster",
                              geometry="the handle is the body", temperament="good")
    assert "its whole body is formed from a hammer: the handle is the body" in p
    assert "gory horror demon" not in p          # negation 제거
    assert "excessive gore or flames" not in p   # flames-backfire 절 제거
    assert "dominating the entire silhouette" not in p  # 전략 절 제거
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/backend && DEBUG=false pytest tests/test_fal_gen.py::test_monster_neutral_negation_free -v`
Expected: FAIL (기존 문구에 "gory horror demon" 존재)

- [ ] **Step 3: 문구 교체**

`fal_gen.py` — `_MONSTER`/`_MONSTER_NO_GEO`(60~72행) 교체:
```python
# monster(스윕 v2 확정): 중립·negation-free. 스타일은 {geometry}(part_mapping/shape_description)가 흡수.
# 데몬 캡은 {temperament} 레지스터 + "appealing"에 위임(프로브 n=2: gore/flames negation은 backfire).
_MONSTER = (
    "{temperament}; its whole body is formed from a {object}: {geometry}; one unified "
    "creature-character with a characterful face, expressive eyes and small limbs; appealing "
    "stylized collectible creature game art; centered full body, plain background"
)
_MONSTER_NO_GEO = (
    "{temperament}; its whole body is formed from a {object}; one unified creature-character "
    "with a characterful face, expressive eyes and small limbs; appealing stylized "
    "collectible creature game art; centered full body, plain background"
)
```
(`_GUARDLESS_TMPLS`에 monster 이미 포함 — POSITIVE_GUARD 미부착 유지, 변경 불필요.)

- [ ] **Step 4: 신문구 통과 + themed/body byte-identical 그린**

Run: `cd apps/backend && DEBUG=false pytest tests/test_fal_gen.py -v`
Expected: 신규 PASS + **기존 themed/body/sdxl 조합 테스트 무수정 PASS**(무회귀 증명). monster 기대 문자열을 pin하던 기존 테스트가 있으면 신문구로 갱신(신동작).

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_fal_gen.py
git commit -m "feat(gen): monster 템플릿 neutral·negation-free 확정본 교체(themed/body byte-identical)"
```

---

### Task 5: 재생성 엔드포인트(코스메틱 세트 캐리 + generate-then-swap)

**Files:**
- Modify: `apps/backend/app/services/canonical_repo.py` (`apply_regeneration`)
- Modify: `apps/backend/app/services/card_pipeline.py` (`regenerate`)
- Modify: `apps/backend/app/routers/cards.py` (`POST /canonical/{key}/regenerate`)
- Test: `apps/backend/tests/test_card_pipeline_cache.py`, `apps/backend/tests/test_cards_endpoint.py`

**Interfaces:**
- Consumes: `_generate_sprite`(기존), `_coerce_geometry_style`·`_coerce_temperament`, `item_to_card`.
- Produces: `repo.apply_regeneration(session, item, *, sprite_b64, typical_shape, geometry_style, temperament)`; `card_pipeline.regenerate(session, key, *, model, tmpl, guidance) -> dict(status=ok|not_found|no_source|gen_failed, card?, seed?)`.

- [ ] **Step 1: generate-then-swap 테스트(실패 먼저)**

`test_card_pipeline_cache.py`에 추가(mock: `draft_card_from_photo`·`_generate_sprite`. **P2 봉합 확인**: 재생성이 코스메틱 세트 전부 + 포즈 리셋 + 정체성 불변):
```python
async def test_regenerate_swaps_cosmetic_set_and_resets_poses(session):
    from app.services import card_pipeline as cp, canonical_repo as repo
    # 씨드: 구 카드(walk ready, geometry_style None, source 있음)
    vals = repo.card_to_values({"name":"낡은컵","element":"metal","attack":30,"health":30,
        "speed":20,"special":20,"effect":"none","rarity":"common"},
        key="mug", source_b64="Zm90bw==", degraded=False)
    item = await repo.upsert(session, values=vals, force=False)
    item.walk_status="ready"; item.walk_sprite_base64="OLD"; session.add(item); await session.commit()
    # mock 재인식(정체성은 다르게 와도 무시돼야 함) + 성공 스프라이트
    import app.services.card_pipeline as m
    async def fake_draft(*a, **k): return {"name":"IGNORE","element":"liquid","attack":99,
        "health":1,"speed":1,"special":1,"effect":"explode","rarity":"legendary",
        "canonical_key":"IGNORE","description":"d","typicalShape":"a mug body",
        "geometryStyle":"shape_description","temperament":"good"}
    async def fake_sprite(*a, **k): return ("NEWSPRITE", False, True, 0)
    monkeypatch = __import__("pytest").MonkeyPatch()
    monkeypatch.setattr(m, "draft_card_from_photo", fake_draft)
    monkeypatch.setattr(m, "_generate_sprite", fake_sprite)
    out = await cp.regenerate(session, "mug")
    monkeypatch.undo()
    assert out["status"] == "ok"
    fresh = await repo.get_by_key(session, "mug")
    assert fresh.sprite_base64 == "NEWSPRITE"          # 스프라이트 교체
    assert fresh.geometry_style == "shape_description"  # 코스메틱 세트 갱신
    assert fresh.typical_shape == "a mug body"
    assert fresh.temperament == "good"
    assert fresh.walk_status == "none" and fresh.walk_sprite_base64 is None  # 포즈 리셋
    assert fresh.canonical_name == "낡은컵" and fresh.base_attack == 30      # 정체성 불변

async def test_regenerate_failure_leaves_original(session):
    from app.services import card_pipeline as cp, canonical_repo as repo
    vals = repo.card_to_values({"name":"컵","element":"metal","attack":30,"health":30,
        "speed":20,"special":20,"effect":"none","rarity":"common"},
        key="mug2", source_b64="Zm90bw==", degraded=False)
    await repo.upsert(session, values=vals, force=False)
    import app.services.card_pipeline as m
    async def fake_draft(*a, **k): return {"name":"x","element":"metal","attack":25,"health":25,
        "speed":25,"special":25,"effect":"none","rarity":"common","canonical_key":"mug2",
        "description":"","typicalShape":"s","geometryStyle":"shape_description","temperament":"cool"}
    async def fake_sprite_fail(*a, **k): return (None, True, False, 1)  # placeholder=uncacheable
    mp = __import__("pytest").MonkeyPatch()
    mp.setattr(m, "draft_card_from_photo", fake_draft)
    mp.setattr(m, "_generate_sprite", fake_sprite_fail)
    out = await cp.regenerate(session, "mug2")
    mp.undo()
    assert out["status"] == "gen_failed"
    fresh = await repo.get_by_key(session, "mug2")
    assert fresh.geometry_style is None  # 무변경(커밋 안 됨)

async def test_regenerate_no_source(session):
    from app.services import card_pipeline as cp, canonical_repo as repo
    vals = repo.card_to_values({"name":"c","element":"metal","attack":25,"health":25,
        "speed":25,"special":25,"effect":"none","rarity":"common"},
        key="nosrc", source_b64=None, degraded=False)
    await repo.upsert(session, values=vals, force=False)
    out = await cp.regenerate(session, "nosrc")
    assert out["status"] == "no_source"
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/backend && DEBUG=false pytest tests/test_card_pipeline_cache.py -k regenerate -v`
Expected: FAIL (`regenerate`/`apply_regeneration` 없음)

- [ ] **Step 3: repo `apply_regeneration`**

`canonical_repo.py`에 추가:
```python
async def apply_regeneration(session: AsyncSession, item: CanonicalItem, *,
                             sprite_b64: str, typical_shape, geometry_style,
                             temperament: str) -> None:
    """재생성 원자 교체: 스프라이트 + 코스메틱 세트 + 포즈 리셋(idle 파생 무효화). 단일 커밋."""
    item.sprite_base64 = sprite_b64
    item.typical_shape = typical_shape
    item.geometry_style = geometry_style
    item.temperament = temperament
    for status_c, sprite_c, _, _ in _POSE_COLUMNS.values():   # walk/attack 리셋
        setattr(item, status_c, "none")
        setattr(item, sprite_c, None)
    session.add(item)
    await session.commit()
```

- [ ] **Step 4: pipeline `regenerate`**

`card_pipeline.py`에 추가(import에 `_coerce_geometry_style` 편입):
```python
async def regenerate(session, key: str, *, model: str = DEFAULT_MODEL,
                     tmpl: str = DEFAULT_TMPL,
                     guidance: float | None = DEFAULT_GUIDANCE) -> dict:
    """저장 원본 사진 재인식 → 코스메틱만 취함 → generate-then-swap. 정체성 불변."""
    from app.services.canonical_repo import _coerce_geometry_style
    item = await repo.get_by_key(session, key)
    if item is None:
        return {"status": "not_found"}
    if not item.source_image_base64:
        return {"status": "no_source"}
    photo = base64.standard_b64decode(item.source_image_base64)
    draft = await draft_card_from_photo(normalize_to_jpeg(photo), "image/jpeg")
    description = str(draft.get("description", ""))
    typical_shape = _safe_text(str(draft.get("typicalShape", ""))) or None
    geometry_style = _coerce_geometry_style(draft.get("geometryStyle"))
    temperament = _coerce_temperament(draft.get("temperament"))
    sprite_b64, degraded, cacheable, seed = await _generate_sprite(
        key, description, model=model, tmpl=tmpl, guidance=guidance,
        geometry=typical_shape, temperament=temperament)
    if sprite_b64 is None or not cacheable:   # placeholder → 커밋 안 함
        logger.warning("regenerate: gen failed key=%s → 원본 유지", key)
        return {"status": "gen_failed"}
    await repo.apply_regeneration(session, item, sprite_b64=sprite_b64,
        typical_shape=typical_shape, geometry_style=geometry_style, temperament=temperament)
    item = await repo.get_by_key(session, key)
    return {"status": "ok", "card": repo.item_to_card(item), "seed": seed}
```

- [ ] **Step 5: 라우터 엔드포인트**

`routers/cards.py`에 추가(`from app.services.card_pipeline import generate_art, recognize, regenerate`):
```python
@router.post("/canonical/{key}/regenerate", response_model=CardPayload)
async def regenerate_endpoint(key: str, response: Response,
                              model: str = fal_gen.DEFAULT_MODEL,
                              tmpl: str = fal_gen.DEFAULT_TMPL,
                              guidance: Optional[float] = fal_gen.DEFAULT_GUIDANCE,
                              session: AsyncSession = Depends(get_session)):
    if model not in fal_gen.MODELS:
        raise HTTPException(status_code=400, detail="bad model")
    if tmpl not in fal_gen.TEMPLATES:
        raise HTTPException(status_code=400, detail="bad tmpl")
    try:
        out = await regenerate(session, key, model=model, tmpl=tmpl, guidance=guidance)
    except Exception:
        logger.exception("regenerate failed")
        raise HTTPException(status_code=502, detail="art generation failed") from None
    if out["status"] == "not_found":
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    if out["status"] == "no_source":
        raise HTTPException(status_code=409, detail="원본 사진 없음")
    if out["status"] == "gen_failed":
        raise HTTPException(status_code=502, detail="재생성 실패 — 원본 유지")
    response.headers["X-Gen-Config"] = f"regen;seed={out.get('seed', 0)}"
    return CardPayload(**out["card"])
```

- [ ] **Step 6: 통과 확인**

Run: `cd apps/backend && DEBUG=false pytest tests/test_card_pipeline_cache.py tests/test_cards_endpoint.py -v`
Expected: PASS 전부(성공 원자 교체·실패 무변경·404·409).

- [ ] **Step 7: Commit**

```bash
git add apps/backend/app/services/canonical_repo.py apps/backend/app/services/card_pipeline.py apps/backend/app/routers/cards.py apps/backend/tests/test_card_pipeline_cache.py
git commit -m "feat(gen): /regenerate 엔드포인트(코스메틱 세트 캐리·generate-then-swap·포즈 리셋·정체성 불변)"
```

---

### Task 6: 클라 3필드 배선 + DEFAULT_TMPL 플립(원자 커밋)

**Files:**
- Modify: `apps/mobile/lib/data/card_gen_service.dart` (`RecognitionResult`, `parseRecognize`)
- Modify: `apps/backend/app/integrations/fal_gen.py` (`DEFAULT_TMPL`)
- Test: `apps/mobile/test/data/card_gen_service_test.dart`, `apps/backend/tests/test_fal_gen.py`

**Interfaces:**
- Consumes: 백엔드 recognize 응답의 `typicalShape`/`geometryStyle`/`temperament`(Task 3).
- Produces: `RecognitionResult.raw`에 3 코스메틱 필드 → generate-art가 monster geometry 수신.

- [ ] **Step 1: parseRecognize 왕복 테스트(실패 먼저)**

`card_gen_service_test.dart`에 추가:
```dart
test('parseRecognize carries 3 cosmetic fields into raw', () {
  final r = parseRecognize({
    'status': 'miss',
    'card': {'name':'x','element':'metal','attack':25,'health':25,'speed':25,
             'special':25,'effect':'none','rarity':'common'},
    'canonicalKey': 'mug',
    'description': 'a mug',
    'typicalShape': 'a mug body',
    'geometryStyle': 'shape_description',
    'temperament': 'good',
  });
  expect(r.raw['typicalShape'], 'a mug body');
  expect(r.raw['geometryStyle'], 'shape_description');
  expect(r.raw['temperament'], 'good');
});
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/data/card_gen_service_test.dart -n "3 cosmetic"`
Expected: FAIL (raw에 필드 없음)

- [ ] **Step 3: 클라 배선 (revert-stage-restore로 튜널 보호)**

⚠️ `card_gen_service.dart`는 미커밋 튜널 URL(`kBackendBaseUrl` 기본값)을 품고 있음 → 편집 후 커밋 시:
```bash
git stash push apps/mobile/lib/data/card_gen_service.dart   # 튜널 변경 포함 전체 대피
# (편집은 워킹트리에 있으므로 stash 전에 배선 완료 상태여야 함 — 아래 순서: 편집 → 부분 stage)
```
실제 배선 — `RecognitionResult`에 3필드 추가:
```dart
class RecognitionResult {
  final String status;
  final OwnedCard? card;
  final String canonicalKey;
  final Map<String, dynamic> raw;
  final String description;
  final String typicalShape;
  final String geometryStyle;
  final String temperament;
  final String? message;
  RecognitionResult(this.status, this.card, this.canonicalKey, this.raw,
      {this.description = '', this.typicalShape = '', this.geometryStyle = '',
       this.temperament = 'cool', this.message});
}
```
`parseRecognize`의 miss/hit 분기(104~113행)에서 파싱 + raw 편입:
```dart
  final ts = j['typicalShape'] as String? ?? '';
  final gs = j['geometryStyle'] as String? ?? '';
  final tm = j['temperament'] as String? ?? 'cool';
  return RecognitionResult(
    status,
    ownedCardFromResponse(card, id: id, canonicalKey: key),
    key,
    {...card, 'canonicalKey': key, 'description': desc,
     'typicalShape': ts, 'geometryStyle': gs, 'temperament': tm},
    description: desc, typicalShape: ts, geometryStyle: gs, temperament: tm,
  );
```

- [ ] **Step 4: DEFAULT_TMPL 플립(백엔드)**

`fal_gen.py` — `DEFAULT_TMPL = "themed"` → `DEFAULT_TMPL = "monster"`. 백엔드 테스트에 가드 추가(`test_fal_gen.py`):
```python
def test_default_tmpl_is_monster():
    from app.integrations import fal_gen
    assert fal_gen.DEFAULT_TMPL == "monster"
```

- [ ] **Step 5: 양쪽 통과**

Run: `cd apps/mobile && flutter test test/data/card_gen_service_test.dart` → PASS
Run: `cd apps/backend && DEBUG=false pytest tests/test_fal_gen.py -v` → PASS

- [ ] **Step 6: Commit (원자 — 튜널 보호 명시 staging)**

플립과 배선이 같은 커밋이어야 함(플립만 먼저 가면 geometry 안 실린 채 monster LIVE). 튜널 URL 라인은 **stage 안 함**:
```bash
git add -p apps/mobile/lib/data/card_gen_service.dart   # 3필드 배선 hunk만 stage, kBackendBaseUrl hunk 제외
git add apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_fal_gen.py apps/mobile/test/data/card_gen_service_test.dart
git commit -m "feat(gen): 클라 코스메틱 3필드 배선 + DEFAULT_TMPL=monster 플립(원자·튜널 미커밋)"
```

---

### Task 7: 클라 재생성 UI(카드 상세 버튼 + 스토어)

**Files:**
- Modify: `apps/mobile/lib/data/card_gen_service.dart` (`regenerateArt`)
- Modify: `apps/mobile/lib/data/models/game_models.dart` (`OwnedCard.withRegeneratedArt`)
- Modify: `apps/mobile/lib/data/collection_store.dart` (`applyRegeneratedArt`)
- Modify: `apps/mobile/lib/features/collection/card_detail_screen.dart` (버튼)
- Test: `apps/mobile/test/data/collection_store_test.dart`, `apps/mobile/test/collection/card_detail_failure_test.dart`

**Interfaces:**
- Consumes: `regenerate` 엔드포인트(Task 5), `motionPending`(기존).
- Produces: `OwnedCard.withRegeneratedArt(Uint8List) -> OwnedCard`(포즈 null); `CollectionStore.applyRegeneratedArt(String id, Uint8List)`.

- [ ] **Step 1: 스토어 재생성 테스트(실패 먼저)**

`collection_store_test.dart`에 추가:
```dart
test('applyRegeneratedArt swaps art and clears poses -> motionPending', () {
  final store = CollectionStore();
  final c = store.cards.firstWhere((x) => x.canonicalKey.isNotEmpty,
      orElse: () => store.cards.first);
  // canonicalKey 있는 카드 필요 — 없으면 seed
  final card = c.canonicalKey.isEmpty
      ? c.copyWith() : c;
  store.applyRegeneratedArt(card.id, Uint8List.fromList([1,2,3]));
  final updated = store.cards.firstWhere((x) => x.id == card.id);
  expect(updated.artBytes, isNotNull);
  expect(updated.walkArtBytes, isNull);       // 포즈 리셋
  expect(updated.attackArtBytes, isNull);
});
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/data/collection_store_test.dart -n "applyRegeneratedArt"`
Expected: FAIL (메서드 없음)

- [ ] **Step 3: OwnedCard.withRegeneratedArt**

`game_models.dart` — `copyWith`(219행 부근) 옆에 추가(copyWith는 artBytes/null-clear 미지원이므로 전용):
```dart
  /// 재생성: 새 idle artBytes + 포즈 바이트 null(→ motionPending → 재편성 게이트 + ensurePose 재킥).
  OwnedCard withRegeneratedArt(Uint8List artBytes) => OwnedCard(
        id: id, name: name, element: element, rarity: rarity, icon: icon,
        level: level, attack: attack, health: health, speed: speed,
        special: special, effectName: effectName, effectDesc: effectDesc,
        effect: effect, artBytes: artBytes, canonicalKey: canonicalKey,
        attackType: attackType, walkArtBytes: null, attackArtBytes: null,
      );
```
(생성자 인자명은 기존 OwnedCard 생성자와 정확히 일치시킬 것.)

- [ ] **Step 4: CollectionStore.applyRegeneratedArt + 서비스 regenerateArt**

`collection_store.dart` — `_applyPose` 옆에 추가:
```dart
  /// 재생성 성공: 카드 아트 교체 + 포즈 비움 → notify → 포즈 재킥(motionPending 게이트).
  void applyRegeneratedArt(String id, Uint8List artBytes) {
    final i = _cards.indexWhere((c) => c.id == id);
    if (i < 0) return;
    final card = _cards[i].withRegeneratedArt(artBytes);
    _cards[i] = card;
    _repo?.addCaptured(card).ignore();   // best-effort 재영속
    notifyListeners();
    ensurePose('walk', card);
    ensurePose('attack', card);
  }
```
`card_gen_service.dart` — 재생성 호출(**409=원본없음을 UI에서 사유형으로 분기**하도록 statusCode 보존 예외):
```dart
class RegenerateException implements Exception {
  final int statusCode;
  RegenerateException(this.statusCode);
}

Future<Uint8List> regenerateArt(String canonicalKey) async {
  final resp = await http
      .post(Uri.parse('$kBackendBaseUrl/api/v1/cards/canonical/$canonicalKey/regenerate'))
      .timeout(const Duration(seconds: 120));
  if (resp.statusCode != 200) throw RegenerateException(resp.statusCode); // 409=원본없음, 502=생성실패
  final j = jsonDecode(resp.body) as Map<String, dynamic>;
  final s = j['spriteBase64'];
  if (s is! String) throw RegenerateException(resp.statusCode);
  return base64Decode(s);
}
```

- [ ] **Step 5: 카드 상세 버튼**

`card_detail_screen.dart` — 하단 "강화하기" 버튼(204행) 위에 조건부 "아트 재생성"(canonicalKey 있을 때). 로딩 상태 `bool _regenerating` state 추가 + 다이얼로그 + 성공/실패 스낵바:
```dart
  bool _regenerating = false;
  Future<void> _regenerate() async {
    final ok = await showDialog<bool>(context: context, builder: (_) => AlertDialog(
      title: const Text('아트 재생성'),
      content: const Text('walk/attack 포즈도 다시 만들어요 · 잠시 편성 불가 · 이 물체 쓰는 모두에게 적용'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(context, false), child: const Text('취소')),
        FilledButton(onPressed: () => Navigator.pop(context, true), child: const Text('재생성')),
      ]));
    if (ok != true) return;
    setState(() => _regenerating = true);
    try {
      final bytes = await CardGenRegen().regenerateArt(widget.card.canonicalKey);
      collectionStore.applyRegeneratedArt(widget.card.id, bytes);
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('재생성 완료')));
    } on RegenerateException catch (e) {
      final msg = e.statusCode == 409
          ? '원본 사진이 없어 재생성 불가'   // 409 사유형(no_source)
          : '재생성 실패 — 원본 유지';       // 502 등
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    } catch (_) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('재생성 실패 — 원본 유지')));
    } finally {
      if (mounted) setState(() => _regenerating = false);
    }
  }
```
버튼(강화하기 위, `if (card.canonicalKey.isNotEmpty)`):
```dart
            if (card.canonicalKey.isNotEmpty)
              OutlinedButton.icon(
                onPressed: _regenerating ? null : _regenerate,
                icon: _regenerating
                    ? const SizedBox(width: 16, height: 16, child: CircularProgressIndicator(strokeWidth: 2))
                    : const Icon(Icons.refresh),
                label: Text(_regenerating ? '재생성 중…' : '아트 재생성'),
              ),
```
(`regenerateArt`를 top-level 함수로 두면 `import`만; 위 예시의 `CardGenRegen()`은 top-level 함수 직접 호출로 대체 — `regenerateArt(widget.card.canonicalKey)`.)
> 노출 정련(deferred): spec의 `geometry_style==null && source!=null` 정밀 노출은 서버-권위라 로컬 OwnedCard가 알 수 없음 → P1은 "canonicalKey 있으면 노출 + 서버 409 방어". 서버 `regenerable` 플래그는 fast-follow.

- [ ] **Step 6: 통과 확인**

Run: `cd apps/mobile && flutter test test/data/collection_store_test.dart test/collection/card_detail_failure_test.dart`
Expected: PASS(재생성 아트 교체+포즈 리셋, 버튼 노출/로딩, **409→"원본 사진이 없어 재생성 불가" 사유형 스낵바** 위젯 테스트, 성공→"재생성 완료").

- [ ] **Step 7: Commit**

```bash
git add -p apps/mobile/lib/data/card_gen_service.dart   # regenerateArt hunk만(튜널 제외)
git add apps/mobile/lib/data/models/game_models.dart apps/mobile/lib/data/collection_store.dart apps/mobile/lib/features/collection/card_detail_screen.dart apps/mobile/test/data/collection_store_test.dart apps/mobile/test/collection/card_detail_failure_test.dart
git commit -m "feat(gen): 카드 상세 아트 재생성 UI(포즈 리셋→motionPending 게이트·성공/실패 스낵바)"
```

---

## 최종 회귀 게이트
- Run: `cd apps/backend && DEBUG=false pytest` → 전부 PASS(themed/body byte-identical·신 monster·왕복·재생성·마이그).
- Run: `cd apps/mobile && flutter test` → 전부 PASS(3필드 왕복·재생성 UI·**전투 골든 불변**).
- 기기 스모크(선택): 같은 물체 2회(MISS→HIT) + monster 아트 확인 + 구 카드 [아트 재생성]→포즈 재생성→재편성.

## Self-Review 반영(스펙 커버리지)
- 스펙 D2(typical_shape 유지)·D3(geometry_style 7번째)·D4(negation 제거) = Task1/4/2 ✓.
- 사용자 P1 4점: 재생성 코스메틱-세트+포즈리셋+정체성불변(Task5·P2 봉합 apply_regeneration에 있음) ✓ / 클라 3필드 T + revert-stage-restore(Task6) ✓ / DEFAULT_TMPL 플립=클라 배선 원자(Task6) ✓ / Alembic 7번째 1컬럼(Task1) ✓.
- P2 봉합면: `apply_regeneration`/`regenerate`가 "코스메틱 세트"로 짜여 P2는 `visual_features` 필드 1개 추가만(리워크 0).
- 노출 정련(geometry_style-null) = P1에서 단순화(canonicalKey 노출+서버 409), fast-follow로 명시.
```
