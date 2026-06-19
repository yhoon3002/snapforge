# A1 — Canonical 캐시 + Two-Call 인식/생성 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:subagent-driven-development 또는 executing-plans. 백엔드 먼저(B1~B5, 순수/repo는 TDD), 그담 모바일(M1~M3, 2콜 UI는 빌드+수동), V 검증. Steps use checkbox (`- [ ]`).

**Goal:** 같은 개념 물체를 canonical_item 하나로 캐시(슬러그 dedup) + 인식(빠름)/생성(느림) 2콜 분리 + 생성물 검증으로 캐시 독 방지.

**Architecture:** `/recognize`(Claude+슬러그+캐시조회) → HIT 즉시 / MISS 인식반환. `/generate-art`(MISS만, fal+rembg+**모드별 검증**+fallback 사다리+ON CONFLICT upsert). 기존 `CanonicalItem` 확장(embedding nullable=A2). 핸드오프=클라 payload(`RecognitionResult`). force 양콜. sim 무관.

**Tech Stack:** FastAPI/SQLModel/asyncpg/PIL, Flutter/http, pytest(+asyncio)·flutter_test.

설계: `docs/superpowers/specs/2026-06-19-canonical-cache-a1-design.md`. 브랜치: B1 전 `feat/canonical-cache`(현재 main).

---

## File Structure
**백엔드:** `services/canonical_key.py`(`canonical_slug`), `services/sprite_validate.py`(`validate_sprite`), `services/canonical_repo.py`(repo), `services/card_pipeline.py`(recognize/generate_art 분리), `models/canonical_item.py`(컬럼+6), `schemas/card.py`(CardPayload·RecognizeResponse), `routers/cards.py`(2콜+DELETE), `integrations/claude_card.py`(key 프롬프트), `integrations/fal_gen.py`(판타지·pre-rembg 노출), `scripts/reset_db.py`(신규); 테스트 `tests/test_canonical_key.py`·`test_sprite_validate.py`·`test_card_pipeline_cache.py`·`test_canonical_repo.py`(integration).
**모바일:** `data/card_gen_service.dart`(2콜), `features/capture/capture_screen.dart`(프레임 미리보기·재촬영·인식·처리애니), `features/capture/card_reveal_screen.dart`, `features/battle/render/battle_game.dart`(렌더 floor); 테스트 `test/data/card_gen_service_test.dart`.

**핵심 시그니처(전 태스크 일관):**
- `canonical_slug(raw: str) -> str`
- `validate_sprite(img_bytes: bytes, *, require_alpha: bool) -> bool`
- `CanonicalItem` += `canonical_key: str|None`(unique), `effect_key: str`, `sprite_base64: str|None`, `source_image_base64: str|None`, `category: str|None`, `degraded: bool`
- repo: `get_by_key(s,key)`, `upsert(s,*,values,force)->CanonicalItem`, `delete_by_key(s,key)->bool`, `bump_capture(s,item)`, `item_to_card(item)->dict`, `card_to_values(card,*,key,source_b64,degraded)->dict`
- pipeline: `recognize(s,photo,media_type,*,force=False)->dict{status,card,canonicalKey}`, `generate_art(s,photo,recognition,*,force=False)->dict{card}`

---

## Task 1: 브랜치
- [ ] **Step 1**
```bash
cd /Users/lim_younghoon/Desktop/snapforge && git checkout -b feat/canonical-cache && git branch --show-current
```
Expected: `feat/canonical-cache`

---

## Task 2 (B1): canonical_slug(순수 TDD) + CanonicalItem 컬럼 + reset_db

**Files:** Create `apps/backend/app/services/canonical_key.py`·`tests/test_canonical_key.py`·`apps/backend/app/scripts/__init__.py`·`scripts/reset_db.py`. Modify `apps/backend/app/models/canonical_item.py`.

- [ ] **Step 1: 슬러그 실패 테스트**

Create `apps/backend/tests/test_canonical_key.py`:
```python
from app.services.canonical_key import canonical_slug

def test_basic_lower_and_underscore():
    assert canonical_slug("Coffee Mug") == "coffee_mug"
    assert canonical_slug("coffee-mug.") == "coffee_mug"
    assert canonical_slug("  Wrist-Watch  ") == "wrist_watch"

def test_collapse_and_trim():
    assert canonical_slug("a   b__c--") == "a_b_c"
    assert canonical_slug("banana") == "banana"

def test_empty_or_non_ascii_returns_empty():
    assert canonical_slug("") == ""
    assert canonical_slug("물병🍶") == ""   # 비ascii → 빈 → 캐시 우회
    assert canonical_slug("   ") == ""
```

- [ ] **Step 2: 실패 확인** — `cd apps/backend && .venv/bin/pytest tests/test_canonical_key.py -q` → FAIL(미정의).

- [ ] **Step 3: 구현**

Create `apps/backend/app/services/canonical_key.py`:
```python
"""canonical_key 정규화(언어무관 슬러그). 순수·결정적. LLM 응답 불신 가드."""
import re

_NON_ALNUM = re.compile(r"[^a-z0-9]+")


def canonical_slug(raw: str) -> str:
    """소문자 영숫자 슬러그. 비ascii/빈 → "" (호출부에서 캐시 우회 신호)."""
    s = (raw or "").strip().lower()
    s = _NON_ALNUM.sub("_", s)   # 영숫자 외 → _
    s = re.sub(r"_+", "_", s).strip("_")
    return s
```

- [ ] **Step 4: 통과** — `pytest tests/test_canonical_key.py -q` → 3 passed.

- [ ] **Step 5: CanonicalItem 컬럼 6개 추가**

`apps/backend/app/models/canonical_item.py`의 `created_at` 필드 **아래**(관계 위)에:
```python
    # A1 canonical 캐시(슬러그 dedup). embedding은 A2 backfill.
    canonical_key: Optional[str] = Field(default=None, index=True, unique=True)
    effect_key: str = Field(default="none")         # sim 효과 문자열
    sprite_base64: Optional[str] = Field(default=None)
    source_image_base64: Optional[str] = Field(default=None)  # 정규화 원본(A2)
    category: Optional[str] = Field(default=None)
    degraded: bool = Field(default=False)           # 검증 강등(불투명 캐릭터)·force-regen 후보
```

- [ ] **Step 6: reset_db 스크립트**

Create `apps/backend/app/scripts/__init__.py`(빈). Create `apps/backend/app/scripts/reset_db.py`:
```python
"""dev 전용: 테이블 drop 후 재생성(A1 컬럼 반영). DEBUG에서만."""
import asyncio

from sqlmodel import SQLModel

from app.core.config import settings
from app.core.db import engine, init_db
from app import models  # noqa: F401  메타데이터 등록


async def _reset() -> None:
    if not settings.debug:
        raise SystemExit("reset_db는 DEBUG=true에서만 (운영 데이터 보호)")
    async with engine.begin() as conn:
        await conn.run_sync(SQLModel.metadata.drop_all)
    await init_db()
    print("DB reset: drop_all + create_all 완료")


if __name__ == "__main__":
    asyncio.run(_reset())
```

- [ ] **Step 7: 임포트 확인** — `cd apps/backend && .venv/bin/python -c "import app.models.canonical_item, app.scripts.reset_db; print('ok')"` → ok. (DB 미연결이라 reset 실행은 docker compose 후 수동.)

- [ ] **Step 8: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/services/canonical_key.py apps/backend/tests/test_canonical_key.py apps/backend/app/models/canonical_item.py apps/backend/app/scripts/
git commit -m "feat(backend): canonical_slug(순수 TDD) + CanonicalItem A1 컬럼 + reset_db(dev)"
```

---

## Task 3 (B3): sprite_validate — 모드별(알파상한 버그 가드) 순수 TDD

**Files:** Create `apps/backend/app/services/sprite_validate.py`·`tests/test_sprite_validate.py`

- [ ] **Step 1: 실패 테스트(모드별)**

Create `apps/backend/tests/test_sprite_validate.py`:
```python
import io

from PIL import Image

from app.services.sprite_validate import validate_sprite


def _png(img: Image.Image) -> bytes:
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


def _varied_rgba(cover: float) -> bytes:
    # 32x32, 가운데 cover 비율만 불투명·여러 색
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    n = int(32 * 32 * cover)
    px = im.load()
    for i in range(n):
        x, y = i % 32, i // 32
        px[x, y] = ((x * 7) % 256, (y * 11) % 256, (i * 13) % 256, 255)
    return _png(im)


def test_alpha_mode_rejects_empty_and_full_and_solid():
    assert validate_sprite(_varied_rgba(0.0), require_alpha=True) is False  # 빈(투명)
    # 불투명 직사각(커버리지 ~1.0) → 상한 reject (rembg 미제거)
    full = Image.new("RGBA", (32, 32))
    px = full.load()
    for x in range(32):
        for y in range(32):
            px[x, y] = ((x * 7) % 256, (y * 11) % 256, (x + y) % 256, 255)
    assert validate_sprite(_png(full), require_alpha=True) is False
    solid = Image.new("RGBA", (32, 32), (120, 120, 120, 255))
    assert validate_sprite(_png(solid), require_alpha=True) is False  # 단색

def test_alpha_mode_accepts_varied_blob():
    assert validate_sprite(_varied_rgba(0.4), require_alpha=True) is True

def test_opaque_mode_accepts_varied_full_no_alpha_cap():
    # 불투명 다양 RGB(커버리지 100%) → require_alpha=False면 통과(상한 미적용)
    rgb = Image.new("RGB", (32, 32))
    px = rgb.load()
    for x in range(32):
        for y in range(32):
            px[x, y] = ((x * 9) % 256, (y * 5) % 256, (x * y) % 256)
    assert validate_sprite(_png(rgb), require_alpha=False) is True

def test_opaque_mode_rejects_solid_and_empty():
    assert validate_sprite(_png(Image.new("RGB", (32, 32), (10, 10, 10))),
                           require_alpha=False) is False
    assert validate_sprite(b"", require_alpha=False) is False
```

- [ ] **Step 2: 실패 확인** — `pytest tests/test_sprite_validate.py -q` → FAIL.

- [ ] **Step 3: 구현(모드별)**

Create `apps/backend/app/services/sprite_validate.py`:
```python
"""생성 스프라이트 콘텐츠 검증(캐시 독 방지). 모드별: rembg=알파, 불투명 fallback=알파상한 미적용."""
import io

from PIL import Image

_MIN_COVER = 0.03   # 알파 모드 하한(과다제거)
_MAX_COVER = 0.98   # 알파 모드 상한(미제거) — 불투명 fallback엔 미적용
_MIN_BBOX = 0.02
_MIN_STD = 8.0      # 보이는 픽셀 luminance std(단색 reject)


def _luma_std(pixels: list[tuple[int, int, int]]) -> float:
    if len(pixels) < 2:
        return 0.0
    lumas = [0.299 * r + 0.587 * g + 0.114 * b for r, g, b in pixels]
    m = sum(lumas) / len(lumas)
    return (sum((x - m) ** 2 for x in lumas) / len(lumas)) ** 0.5


def validate_sprite(img_bytes: bytes, *, require_alpha: bool) -> bool:
    if not img_bytes:
        return False
    try:
        img = Image.open(io.BytesIO(img_bytes))
        img.load()
    except Exception:
        return False
    w, h = img.size
    if w < 8 or h < 8:
        return False

    if require_alpha:
        rgba = img.convert("RGBA")
        px = rgba.load()
        visible = []
        minx, miny, maxx, maxy = w, h, -1, -1
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                if a > 16:
                    visible.append((r, g, b))
                    minx, miny = min(minx, x), min(miny, y)
                    maxx, maxy = max(maxx, x), max(maxy, y)
        cover = len(visible) / (w * h)
        if not (_MIN_COVER <= cover <= _MAX_COVER):
            return False
        if maxx < 0:
            return False
        bbox = (maxx - minx + 1) * (maxy - miny + 1) / (w * h)
        if bbox < _MIN_BBOX:
            return False
        return _luma_std(visible) >= _MIN_STD

    # 불투명 fallback: 알파 상한 미적용. 전체 픽셀 단색 아님 + 치수만.
    rgb = img.convert("RGB")
    px = rgb.load()
    allpx = [px[x, y] for y in range(h) for x in range(w)]
    return _luma_std(allpx) >= _MIN_STD
```

- [ ] **Step 4: 통과** — `pytest tests/test_sprite_validate.py -q` → 4 passed.

- [ ] **Step 5: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/services/sprite_validate.py apps/backend/tests/test_sprite_validate.py
git commit -m "feat(backend): sprite_validate 모드별(rembg 알파 / 불투명 fallback 상한 미적용) + TDD"
```

---

## Task 4 (B2): canonical_repo — upsert/ON CONFLICT/get/delete/bump (통합 TDD)

**Files:** Create `apps/backend/app/services/canonical_repo.py`·`tests/test_canonical_repo.py`·`tests/conftest.py`

- [ ] **Step 1: 통합 테스트 fixture + 실패 테스트**

Create `apps/backend/tests/conftest.py`:
```python
import os

import pytest
import pytest_asyncio
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlmodel import SQLModel

from app import models  # noqa: F401

# 통합 테스트용 DB(없으면 skip). docker compose의 postgres 사용.
TEST_DB = os.environ.get(
    "TEST_DATABASE_URL",
    "postgresql+asyncpg://postgres:postgres@localhost:5432/snapforge_test",
)


@pytest_asyncio.fixture
async def session():
    engine = create_async_engine(TEST_DB)
    try:
        async with engine.begin() as conn:
            await conn.run_sync(SQLModel.metadata.create_all)
    except Exception:
        pytest.skip("통합 DB 없음(TEST_DATABASE_URL/postgres) — repo 통합 테스트 skip")
    maker = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)
    async with maker() as s:
        yield s
    async with engine.begin() as conn:
        await conn.run_sync(SQLModel.metadata.drop_all)
    await engine.dispose()
```
Create `apps/backend/tests/test_canonical_repo.py`:
```python
import pytest

from app.services import canonical_repo as repo

pytestmark = pytest.mark.asyncio

_CARD = {"name": "바나나", "element": "organic", "attack": 40, "health": 30,
         "speed": 20, "special": 10, "effect": "explode", "rarity": "epic"}


async def test_insert_then_get(session):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="src", degraded=False)
    vals["sprite_base64"] = "spr"
    item = await repo.upsert(session, values=vals, force=False)
    got = await repo.get_by_key(session, "banana")
    assert got is not None and got.canonical_key == "banana"
    assert repo.item_to_card(got)["name"] == "바나나"
    assert repo.item_to_card(got)["effect"] == "explode"


async def test_on_conflict_do_nothing_returns_winner(session):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    vals["sprite_base64"] = "first"
    await repo.upsert(session, values=vals, force=False)
    vals2 = dict(vals)
    vals2["sprite_base64"] = "second"
    item = await repo.upsert(session, values=vals2, force=False)  # 충돌
    assert item.sprite_base64 == "first"  # 승자(먼저) 유지


async def test_force_overwrites(session):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    vals["sprite_base64"] = "old"
    await repo.upsert(session, values=vals, force=False)
    vals2 = dict(vals)
    vals2["sprite_base64"] = "new"
    item = await repo.upsert(session, values=vals2, force=True)  # 덮어쓰기
    assert item.sprite_base64 == "new"


async def test_delete_and_bump(session):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    item = await repo.upsert(session, values=vals, force=False)
    await repo.bump_capture(session, item)
    assert (await repo.get_by_key(session, "banana")).capture_count == 2
    assert await repo.delete_by_key(session, "banana") is True
    assert await repo.get_by_key(session, "banana") is None
```

- [ ] **Step 2: 실패 확인** — `cd apps/backend && .venv/bin/pip install -q pytest-asyncio && DEBUG=false .venv/bin/pytest tests/test_canonical_repo.py -q` → FAIL(repo 미정의) 또는 DB 없으면 skip. (docker compose 권장.)

- [ ] **Step 3: repo 구현**

Create `apps/backend/app/services/canonical_repo.py`:
```python
"""canonical_item 캐시 repo. UNIQUE(canonical_key) + ON CONFLICT 동시성·force 덮어쓰기."""
from sqlalchemy import delete as sa_delete
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.canonical_item import CanonicalItem
from app.models.enums import ElementType, Rarity

# A1 컬럼만(엔진이 채우는 id/created_at/capture_count 제외)
_UPSERT_COLS = (
    "canonical_name", "element_type", "rarity",
    "base_attack", "base_health", "base_speed", "base_special",
    "deck_cost", "canonical_key", "effect_key",
    "sprite_base64", "source_image_base64", "category", "degraded",
)
_DECK_COST = {"common": 1, "rare": 2, "epic": 3, "legendary": 4}


def card_to_values(card: dict, *, key: str, source_b64: str | None,
                   degraded: bool) -> dict:
    rarity = card.get("rarity", "common")
    return {
        "canonical_name": card["name"],
        "element_type": ElementType(card["element"]),
        "rarity": Rarity(rarity),
        "base_attack": card["attack"], "base_health": card["health"],
        "base_speed": card["speed"], "base_special": card["special"],
        "deck_cost": _DECK_COST.get(rarity, 1),
        "canonical_key": key, "effect_key": card.get("effect", "none"),
        "sprite_base64": card.get("spriteBase64"),
        "source_image_base64": source_b64, "category": card.get("category"),
        "degraded": degraded, "capture_count": 1,
    }


def item_to_card(item: CanonicalItem) -> dict:
    return {
        "name": item.canonical_name,
        "element": item.element_type.value,
        "attack": item.base_attack, "health": item.base_health,
        "speed": item.base_speed, "special": item.base_special,
        "effect": item.effect_key, "rarity": item.rarity.value,
        "spriteBase64": item.sprite_base64,
    }


async def get_by_key(session: AsyncSession, key: str) -> CanonicalItem | None:
    res = await session.execute(
        select(CanonicalItem).where(CanonicalItem.canonical_key == key))
    return res.scalar_one_or_none()


async def upsert(session: AsyncSession, *, values: dict, force: bool) -> CanonicalItem:
    set_cols = {c: values[c] for c in _UPSERT_COLS if c in values}
    stmt = pg_insert(CanonicalItem).values(**values)
    if force:
        stmt = stmt.on_conflict_do_update(
            index_elements=["canonical_key"], set_=set_cols)
    else:
        stmt = stmt.on_conflict_do_nothing(index_elements=["canonical_key"])
    await session.execute(stmt)
    await session.commit()
    item = await get_by_key(session, values["canonical_key"])
    assert item is not None
    return item


async def delete_by_key(session: AsyncSession, key: str) -> bool:
    res = await session.execute(
        sa_delete(CanonicalItem).where(CanonicalItem.canonical_key == key))
    await session.commit()
    return res.rowcount > 0


async def bump_capture(session: AsyncSession, item: CanonicalItem) -> None:
    item.capture_count += 1
    session.add(item)
    await session.commit()
```

- [ ] **Step 4: 통과(통합 DB)** — docker compose 기동 후 `createdb snapforge_test`(또는 TEST_DATABASE_URL 지정) → `cd apps/backend && DEBUG=false TEST_DATABASE_URL=... .venv/bin/pytest tests/test_canonical_repo.py -q` → 4 passed. (DB 없으면 skip — CI는 순수 테스트로 그린.)

- [ ] **Step 5: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/services/canonical_repo.py apps/backend/tests/test_canonical_repo.py apps/backend/tests/conftest.py apps/backend/requirements.txt
git commit -m "feat(backend): canonical_repo(upsert ON CONFLICT·force DO UPDATE·get/delete/bump) + 통합 TDD"
```

---

## Task 5 (B4): 파이프라인 recognize/generate_art 분리 + Claude key + fal 판타지

**Files:** Modify `apps/backend/app/services/card_pipeline.py`, `apps/backend/app/integrations/claude_card.py`, `apps/backend/app/integrations/fal_gen.py`. Create `apps/backend/tests/test_card_pipeline_cache.py`.

- [ ] **Step 1: Claude 프롬프트/스키마에 canonical_key**

`claude_card.py`의 `_PROMPT` 스키마 줄에 `canonical_key` 추가, 지침 추가:
```python
    '"effect": "explode|healAura|shield|none", '
    '"canonical_key": "lowercase english singular common noun for the object '
    'category, underscores, no brand/adjective/plural (e.g. banana, coffee_mug)"}\n'
```
(`parse_draft`는 그대로 — canonical_key는 dict에 자연 포함.)

- [ ] **Step 2: fal 판타지 프롬프트 + pre-rembg 노출**

`fal_gen.py`의 `STYLE_PROMPT` 교체:
```python
STYLE_PROMPT = (
    "fantasy RPG character, painterly fantasy game art, magical aura, "
    "ornate details, vibrant, dramatic lighting, stylized concept art"
)
```
(`characterize`는 그대로 — pre-rembg bytes를 반환하므로 파이프라인이 rembg 전후를 모두 가짐.)

- [ ] **Step 3: 파이프라인 분리 실패 테스트(mock)**

Create `apps/backend/tests/test_card_pipeline_cache.py`:
```python
import base64

import pytest

import app.services.card_pipeline as cp

pytestmark = pytest.mark.asyncio

_RECOG = {"name": "바나나", "element": "organic", "attack": 40, "health": 30,
          "speed": 20, "special": 10, "effect": "explode", "rarity": "epic"}


class _FakeRepo:
    def __init__(self, existing=None):
        self.store = {}
        if existing:
            self.store[existing] = {"item": True}
        self.upserted = []

    async def get_by_key(self, s, key):
        return _Item(self.store[key]) if key in self.store else None

    async def upsert(self, s, *, values, force):
        self.store[values["canonical_key"]] = values
        self.upserted.append(values)
        return _Item(values)

    async def bump_capture(self, s, item):
        item.bumped = True


class _Item:
    def __init__(self, v):
        self.v = v
        self.bumped = False


def _patch(monkeypatch, *, hit_key=None, claude=None, fal_img=b"", rembg=b""):
    repo = _FakeRepo(existing=hit_key)
    monkeypatch.setattr(cp, "repo", _RepoFacade(repo))
    monkeypatch.setattr(cp, "draft_card_from_photo",
                        _afn(claude or {**_RECOG, "canonical_key": "banana"}))
    monkeypatch.setattr(cp, "normalize_to_jpeg", lambda b: b"jpeg")
    monkeypatch.setattr(cp, "characterize", _afn(fal_img))
    monkeypatch.setattr(cp, "remove_background", _afn(rembg))
    return repo


def _afn(ret):
    async def f(*a, **k):
        return ret
    return f


class _RepoFacade:
    def __init__(self, r): self.r = r
    async def get_by_key(self, s, k): return await self.r.get_by_key(s, k)
    async def upsert(self, s, **kw): return await self.r.upsert(s, **kw)
    async def bump_capture(self, s, i): return await self.r.bump_capture(s, i)
    def card_to_values(self, *a, **k):
        from app.services.canonical_repo import card_to_values
        return card_to_values(*a, **k)
    def item_to_card(self, item):
        return item.v if isinstance(item.v, dict) else _RECOG


async def test_recognize_miss_no_insert(monkeypatch):
    repo = _patch(monkeypatch)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "miss"
    assert out["canonicalKey"] == "banana"
    assert repo.upserted == []  # MISS는 insert 안 함


async def test_generate_art_valid_caches_not_degraded(monkeypatch):
    # rembg 출력이 검증 통과 → degraded=false 캐시
    from tests.test_sprite_validate import _png, _varied_rgba  # 재사용
    repo = _patch(monkeypatch, fal_img=_varied_rgba(0.5), rembg=_varied_rgba(0.4))
    out = await cp.generate_art(None, b"p", {**_RECOG, "canonicalKey": "banana"})
    assert repo.upserted and repo.upserted[-1]["degraded"] is False
    assert out["card"]["spriteBase64"]


async def test_generate_art_rembg_not_removed_falls_to_degraded(monkeypatch):
    # [필수 가드] rembg 미제거(불투명)→상한 실패→pre-rembg fal(불투명)→require_alpha=False 통과→degraded
    from PIL import Image
    import io
    def opaque(seed):
        im = Image.new("RGBA", (32, 32))
        px = im.load()
        for x in range(32):
            for y in range(32):
                px[x, y] = ((x*7+seed) % 256, (y*11) % 256, (x+y) % 256, 255)
        b = io.BytesIO(); im.save(b, "PNG"); return b.getvalue()
    repo = _patch(monkeypatch, fal_img=opaque(1), rembg=opaque(2))  # 둘 다 불투명
    out = await cp.generate_art(None, b"p", {**_RECOG, "canonicalKey": "banana"})
    assert repo.upserted and repo.upserted[-1]["degraded"] is True  # degraded 캐시됨
    assert out["card"]["spriteBase64"]
```

- [ ] **Step 4: 실패 확인** — `cd apps/backend && DEBUG=false .venv/bin/pytest tests/test_card_pipeline_cache.py -q` → FAIL(recognize/generate_art 미정의).

- [ ] **Step 5: 파이프라인 구현(분리·검증·fallback·force)**

`card_pipeline.py` 교체(기존 `generate_card`는 제거, 2함수로):
```python
"""촬영→인식/생성 2콜 + canonical 캐시. recognize(싸고 빠름)/generate_art(비싼 fal·검증)."""
import base64
import io

from PIL import Image

from app.integrations.claude_card import draft_card_from_photo
from app.integrations.fal_bg import remove_background
from app.integrations.fal_gen import characterize
from app.services import canonical_repo as repo
from app.services.canonical_key import canonical_slug
from app.services.card_normalize import normalize_card
from app.services.image_normalize import normalize_to_jpeg
from app.services.sprite_validate import validate_sprite

_RECOG_KEYS = ("name", "element", "attack", "health", "speed", "special",
               "effect", "rarity")


def _recog_from_card(card: dict) -> dict:
    return {k: card[k] for k in _RECOG_KEYS}


async def recognize(session, photo_bytes: bytes, media_type: str, *,
                    force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    draft = await draft_card_from_photo(jpeg, "image/jpeg")
    card = normalize_card(draft)
    key = canonical_slug(str(draft.get("canonical_key", "")))
    if key and not force:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await repo.bump_capture(session, item)
            full = repo.item_to_card(item)
            return {"status": "hit", "card": full, "canonicalKey": key}
    return {"status": "miss", "card": _recog_from_card(card), "canonicalKey": key}


async def _sprite_with_fallback(jpeg: bytes) -> tuple[str, bool, bool]:
    """fal+rembg → (sprite_base64, degraded, cacheable). 검증 사다리."""
    fal_img = await characterize(jpeg, "image/jpeg")
    rembg = await remove_background(fal_img)
    if validate_sprite(rembg, require_alpha=True):
        return base64.standard_b64encode(rembg).decode(), False, True
    if validate_sprite(fal_img, require_alpha=False):  # 불투명 fallback(상한 미적용)
        return base64.standard_b64encode(fal_img).decode(), True, True
    # 원본 사진 → 캐시 안 함
    return base64.standard_b64encode(jpeg).decode(), True, False


async def generate_art(session, photo_bytes: bytes, recognition: dict, *,
                       force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    sprite_b64, degraded, cacheable = await _sprite_with_fallback(jpeg)
    card = dict(recognition)
    card["spriteBase64"] = sprite_b64
    key = canonical_slug(str(recognition.get("canonicalKey", "")))
    if key and cacheable:
        vals = repo.card_to_values(
            card, key=key,
            source_b64=base64.standard_b64encode(jpeg).decode(), degraded=degraded)
        item = await repo.upsert(session, values=vals, force=force)
        return {"card": repo.item_to_card(item)}
    return {"card": card}
```

- [ ] **Step 6: 통과** — `cd apps/backend && DEBUG=false .venv/bin/pytest tests/test_card_pipeline_cache.py -q` → 3 passed(가드 테스트 포함).

- [ ] **Step 7: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/services/card_pipeline.py apps/backend/app/integrations/claude_card.py apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_card_pipeline_cache.py
git commit -m "feat(backend): 파이프라인 recognize/generate_art 분리(캐시·모드별검증·fallback·force) + Claude key + fal 판타지"
```

---

## Task 6 (B5): 라우터 2콜 + DELETE + force + 스키마

**Files:** Modify `apps/backend/app/schemas/card.py`, `apps/backend/app/routers/cards.py`, `apps/backend/tests/test_cards_endpoint.py`

- [ ] **Step 1: 스키마**

`schemas/card.py` 교체:
```python
from typing import Optional

from pydantic import BaseModel


class CardPayload(BaseModel):
    name: str
    element: str
    attack: int
    health: int
    speed: int
    special: int
    effect: str
    rarity: str
    spriteBase64: Optional[str] = None  # 인식(MISS)엔 없음, hit/생성엔 있음


class RecognizeResponse(BaseModel):
    status: str            # "hit" | "miss"
    card: CardPayload
    canonicalKey: str
```

- [ ] **Step 2: 라우터 2콜 + DELETE**

`routers/cards.py` 교체:
```python
import json
import logging

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.db import get_session
from app.schemas.card import CardPayload, RecognizeResponse
from app.services import canonical_repo as repo
from app.services.card_pipeline import generate_art, recognize

router = APIRouter()
logger = logging.getLogger(__name__)


@router.post("/recognize", response_model=RecognizeResponse)
async def recognize_endpoint(photo: UploadFile = File(...), force: bool = False,
                             session: AsyncSession = Depends(get_session)):
    data = await photo.read()
    if not data:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        out = await recognize(session, data, photo.content_type or "image/jpeg",
                              force=force)
    except Exception:
        logger.exception("recognize failed")
        raise HTTPException(status_code=502, detail="recognition failed") from None
    return RecognizeResponse(status=out["status"],
                             card=CardPayload(**out["card"]),
                             canonicalKey=out["canonicalKey"])


@router.post("/generate-art", response_model=CardPayload)
async def generate_art_endpoint(photo: UploadFile = File(...),
                                recognition: str = Form(...), force: bool = False,
                                session: AsyncSession = Depends(get_session)):
    data = await photo.read()
    if not data:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        recog = json.loads(recognition)
        out = await generate_art(session, data, recog, force=force)
    except Exception:
        logger.exception("generate-art failed")
        raise HTTPException(status_code=502, detail="art generation failed") from None
    return CardPayload(**out["card"])


@router.delete("/canonical/{key}", status_code=204)
async def delete_canonical(key: str, session: AsyncSession = Depends(get_session)):
    await repo.delete_by_key(session, key)
```

- [ ] **Step 3: 엔드포인트 테스트(파이프라인 monkeypatch)**

`tests/test_cards_endpoint.py` 교체:
```python
import json

import pytest
from fastapi.testclient import TestClient

import app.routers.cards as cards_mod
from app.core.db import get_session
from app.main import app


@pytest.fixture
def client(monkeypatch):
    async def fake_recognize(session, data, mt, *, force=False):
        return {"status": "miss", "canonicalKey": "banana",
                "card": {"name": "테스트", "element": "metal", "attack": 25,
                         "health": 25, "speed": 25, "special": 25,
                         "effect": "none", "rarity": "common"}}
    async def fake_art(session, data, recog, *, force=False):
        return {"card": {**recog, "spriteBase64": "QQ=="}}
    monkeypatch.setattr(cards_mod, "recognize", fake_recognize)
    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None  # DB 미사용(mock)
    c = TestClient(app)
    yield c
    app.dependency_overrides.clear()


def test_recognize_miss(client):
    r = client.post("/api/v1/cards/recognize",
                    files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")})
    assert r.status_code == 200
    b = r.json()
    assert b["status"] == "miss" and b["canonicalKey"] == "banana"
    assert b["card"]["spriteBase64"] is None


def test_generate_art(client):
    recog = {"name": "테스트", "element": "metal", "attack": 25, "health": 25,
             "speed": 25, "special": 25, "effect": "none", "rarity": "common",
             "canonicalKey": "banana"}
    r = client.post("/api/v1/cards/generate-art",
                    files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                    data={"recognition": json.dumps(recog)})
    assert r.status_code == 200
    assert r.json()["spriteBase64"] == "QQ=="
```

- [ ] **Step 4: 통과 + 전체 백엔드** — `cd apps/backend && DEBUG=false .venv/bin/pytest -q`
Expected: 순수(slug·validate·normalize·parse) + 파이프라인 mock + 엔드포인트 통과(repo 통합은 DB 있으면 +, 없으면 skip).

- [ ] **Step 5: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/schemas/card.py apps/backend/app/routers/cards.py apps/backend/tests/test_cards_endpoint.py
git commit -m "feat(backend): /recognize·/generate-art 2콜 + DELETE canonical + force(양콜) + 스키마"
```

---

## Task 7 (M1): 모바일 2콜 service + 캡처 프레임 미리보기/재촬영

**Files:** Modify `apps/mobile/lib/data/card_gen_service.dart`, `apps/mobile/lib/features/capture/capture_screen.dart`. Test `apps/mobile/test/data/card_gen_service_test.dart`.

- [ ] **Step 1: 2콜 service + RecognitionResult (파싱 테스트)**

`card_gen_service_test.dart`에 추가:
```dart
  test('recognize 응답 파싱: hit/miss + card', () {
    final hit = parseRecognize(jsonDecode('''
      {"status":"hit","canonicalKey":"banana",
       "card":{"name":"바나나","element":"organic","attack":40,"health":30,
       "speed":20,"special":10,"effect":"explode","rarity":"epic",
       "spriteBase64":"aGVsbG8="}}''') as Map<String, dynamic>);
    expect(hit.status, 'hit');
    expect(hit.card.artBytes, isNotNull);
    expect(hit.canonicalKey, 'banana');
  });
```

- [ ] **Step 2: service 구현**

`card_gen_service.dart`에 추가(기존 `ownedCardFromResponse` 재사용; `generateCardFromPhoto` 제거 또는 유지):
```dart
class RecognitionResult {
  final String status; // hit | miss
  final OwnedCard card; // miss면 artBytes=null
  final String canonicalKey;
  final Map<String, dynamic> raw; // generate-art 핸드오프용
  RecognitionResult(this.status, this.card, this.canonicalKey, this.raw);
}

RecognitionResult parseRecognize(Map<String, dynamic> j) {
  final card = j['card'] as Map<String, dynamic>;
  final id = 'gen-${DateTime.now().microsecondsSinceEpoch}';
  return RecognitionResult(
    j['status'] as String,
    ownedCardFromResponse(card, id: id),
    j['canonicalKey'] as String? ?? '',
    {...card, 'canonicalKey': j['canonicalKey']},
  );
}

Future<RecognitionResult> recognizePhoto(Uint8List bytes) async {
  final req = http.MultipartRequest(
      'POST', Uri.parse('$kBackendBaseUrl/api/v1/cards/recognize'))
    ..files.add(http.MultipartFile.fromBytes('photo', bytes, filename: 'p.jpg'));
  final resp = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 30)));
  if (resp.statusCode != 200) throw Exception('인식 실패(${resp.statusCode})');
  return parseRecognize(jsonDecode(resp.body) as Map<String, dynamic>);
}

Future<OwnedCard> generateArt(Uint8List bytes, RecognitionResult r) async {
  final req = http.MultipartRequest(
      'POST', Uri.parse('$kBackendBaseUrl/api/v1/cards/generate-art'))
    ..files.add(http.MultipartFile.fromBytes('photo', bytes, filename: 'p.jpg'))
    ..fields['recognition'] = jsonEncode(r.raw);
  final resp = await http.Response.fromStream(
      await req.send().timeout(const Duration(seconds: 120)));
  if (resp.statusCode != 200) throw Exception('생성 실패(${resp.statusCode})');
  final j = jsonDecode(resp.body) as Map<String, dynamic>;
  return ownedCardFromResponse(j, id: r.card.id);
}
```

- [ ] **Step 3: 캡처 — 프레임 미리보기 + 재촬영(상태 머신)**

`capture_screen.dart`: 셔터→`_grabFrameJpeg`로 프레임 bytes 잡아 **미리보기 상태**(`Uint8List? _captured`)로 전환(즉시 백엔드 호출 X). 미리보기 화면에 찍힌 프레임 `Image.memory` + **재촬영**(→`_captured=null`) + **이걸로**(→`_recognizeAndProceed(_captured!)`). `_recognizeAndProceed`는 M2에서. 최소 이번 스텝: 프레임 잡아 미리보기 표시 + 재촬영 동작 + "이걸로"는 임시로 recognize만 호출해 콘솔/스낵바로 status 확인(M2에서 리빌 연결).

- [ ] **Step 4: 분석 + 스모크** — `cd apps/mobile && flutter test test/data/card_gen_service_test.dart && flutter analyze lib/data lib/features/capture` → PASS, capture 기존 const-info 외 No issues.

- [ ] **Step 5: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile
git add lib/data/card_gen_service.dart lib/features/capture/capture_screen.dart test/data/card_gen_service_test.dart
git commit -m "feat(mobile): 2콜 service(recognize/generateArt·RecognitionResult) + 캡처 프레임 미리보기/재촬영"
```

---

## Task 8 (M2): 인식 표시 + 처리 애니(hit/miss) + 리빌

**Files:** Modify `apps/mobile/lib/features/capture/capture_screen.dart`, `apps/mobile/lib/features/capture/card_reveal_screen.dart`

- [ ] **Step 1: 상태 머신 연결**

`_recognizeAndProceed(bytes)`:
```dart
  Future<void> _recognizeAndProceed(Uint8List bytes) async {
    setState(() => _phase = _Phase.recognizing); // "인식 중…"
    try {
      final r = await recognizePhoto(bytes);
      if (!mounted) return;
      if (r.status == 'hit') {
        _openReveal(r.card); // 즉시 리빌(캐시)
      } else {
        setState(() => _phase = _Phase.generating); // "OO 인식! 생성 중…"(스탯 표시)
        final owned = await generateArt(bytes, r);
        if (!mounted) return;
        _openReveal(owned);
      }
    } catch (e) {
      _showError('$e');
    } finally {
      if (mounted) setState(() => _phase = _Phase.preview);
    }
  }
```
`_Phase{ preview, recognizing, generating }` enum + 각 상태 오버레이(인식중 스피너 / "OO 인식! 공격..체력.." + 생성중 애니). `_openReveal(OwnedCard)`는 `CardRevealScreen(card: _revealedFromOwned(owned), generated: owned)` push.

- [ ] **Step 2: 수동 확인(실기기)** — 캡처→프레임→이걸로→인식(HIT 즉시 리빌 / MISS "OO 인식!"→생성중 애니→리빌)→수집. (백엔드 기동·키 필요.)

- [ ] **Step 3: 분석 + 스모크** — `cd apps/mobile && flutter analyze lib/features/capture && flutter test` → No issues(기존 const 외); 전체 PASS.

- [ ] **Step 4: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile
git add lib/features/capture/capture_screen.dart lib/features/capture/card_reveal_screen.dart
git commit -m "feat(mobile): 인식 표시 + 처리 애니(hit 즉시/miss 생성중) + 리빌"
```

---

## Task 9 (M3): 빌보드 렌더 floor 안전망

**Files:** Modify `apps/mobile/lib/features/battle/render/battle_game.dart`

- [ ] **Step 1: 렌더 floor**

`_drawArtImage`에 **아웃라인+섀도** 추가(아트 품질 무관 가독): 이미지 그리기 전 `_drawShadow`(이미 있음)·뒤 얇은 외곽 stroke 원/사각, 이미지 src를 **중앙 정사각 크롭**(비정사각 stretch 방지: 짧은 변 기준 src Rect). 디코드 실패/artBytes 없음은 이미 아이콘 폴백(머지됨). 스케일 클램프는 `scaleAt` 사용(기존).
```dart
  void _drawArtImage(Canvas canvas, ui.Image img, Offset center, double r) {
    final w = img.width.toDouble(), h = img.height.toDouble();
    final side = w < h ? w : h; // 중앙 정사각 크롭(stretch 방지)
    final src = Rect.fromLTWH((w - side) / 2, (h - side) / 2, side, side);
    final dst = Rect.fromCenter(center: center, width: r * 2, height: r * 2);
    canvas.drawCircle(center, r * 1.02,
        Paint()..style = PaintingStyle.stroke..strokeWidth = 1.5
          ..color = Colors.black.withValues(alpha: 0.5)); // 외곽 floor
    canvas.drawImageRect(img, src, dst, Paint());
  }
```

- [ ] **Step 2: 분석 + 스모크** — `cd apps/mobile && flutter analyze lib/features/battle && flutter test` → No issues; 전체 PASS.

- [ ] **Step 3: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile
git add lib/features/battle/render/battle_game.dart
git commit -m "feat(mobile): 빌보드 렌더 floor(중앙 정사각 크롭·외곽 라인) — 아트 품질 무관 가독"
```

---

## Task 10 (V): 검증 + 문서

- [ ] **Step 1: 전체** — `cd apps/backend && DEBUG=false .venv/bin/pytest -q`(순수+mock 그린, repo 통합은 DB 있으면 +) + `cd ../mobile && flutter test`(전체 PASS) + `flutter analyze lib`(기존 capture const 외 No issues).
- [ ] **Step 2: 수동 end-to-end(키·DB·실기기)** — docker compose up → `python -m app.scripts.reset_db`(A1 컬럼) → 백엔드 기동 → 같은 물체 2회 촬영: 1회 MISS(생성) → 2회 **HIT 즉시**(fal 안 탐) 확인. force로 재생성, DELETE로 무효화. 다른 물체 = 다른 key.
- [ ] **Step 3: CLAUDE.md** — 백엔드 진행에 A1(canonical 캐시·2콜 recognize/generate-art·슬러그 dedup·모드별 검증·force-regen·dev reset_db·핸드오프=클라payload[멀티유저 전 최소-Redis 하드닝 필수]·embedding=A2) 추가. 커밋:
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md && git commit -m "docs: A1 canonical 캐시 + 2콜 인식/생성 반영 (CLAUDE.md)"
```

---

## Self-Review 메모
- **스펙 커버리지:** §2 슬러그→T2(순수) / §3 2콜·force양콜→T5·T6 / §4 모드별 검증·fallback·degraded·**알파상한 가드 테스트**→T3·T5(가드) / §5 컬럼→T2 / §6 force·DELETE→T5·T6 / §7 reset_db→T2 / §8 모바일 UX→T7·T8·T9 / §9 파일·§10 테스트·§11 분해 일치.
- **[필수] 알파상한 버그:** T3 모드별 validate + T5 가드 테스트(rembg 불투명→pre-rembg degraded 캐시)로 못박음.
- **force 양콜:** recognize?force→HIT 스킵(T5 recognize), generate-art?force→ON CONFLICT DO UPDATE(T4 repo upsert force) — 둘 다.
- **타입 일관성:** `canonical_slug`·`validate_sprite(*,require_alpha)`·repo(`get_by_key/upsert(values,force)/delete_by_key/bump_capture/card_to_values/item_to_card`)·pipeline(`recognize/generate_art`)·schemas(`CardPayload/RecognizeResponse`)·mobile(`RecognitionResult/recognizePhoto/generateArt/parseRecognize`). 정의·사용 일치.
- **불변:** sim/전투 결정성·모바일 빌보드 무관(동일 카드). canonical_key nullable unique→임베딩-only 무충돌. 글로벌 카탈로그 변조 위험은 멀티유저 전 최소-Redis로 닫기(문서 명시).
- **플레이스홀더:** 순수/repo/파이프라인/라우터 완전 코드+테스트. 모바일 UI 상태머신 구체+수동. 빈 항목 없음.
- **범위:** A1만. CLIP/pgvector·풀 토큰·인증·Alembic·오브젝트스토리지 제외.
