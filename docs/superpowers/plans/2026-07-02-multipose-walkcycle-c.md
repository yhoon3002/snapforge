# 멀티포즈 워크사이클 C (walk) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 촬영 카드가 전투 필드에서 이동 중일 때 실제 걷기 포즈(walk 스프라이트)로 보이게 한다 — Kontext로 물체당 1회 비동기 생성·캐시, 정지 시 idle, 미생성/실패 시 idle+bob/sway(렌더 B) 폴백.

**Architecture:** 서버 캐시 + 클라 폴링. 백엔드가 idle 스프라이트(canonical_item)에서 Kontext walk를 BackgroundTask로 생성해 canonical_item에 캐시. 클라는 수집/앱시작 시 요청·폴링해 walk를 로컬 저장하고, 전투 렌더가 이동중이면 walk 스프라이트로 스왑. C는 B의 순수 추가(강화)이며 B가 항상 폴백.

**Tech Stack:** 백엔드 FastAPI + SQLModel + Alembic + fal.ai(flux-kontext/dev, rembg) + Postgres. 클라 Flutter/Dart(Flame 렌더, ChangeNotifier 스토어, 로컬 파일 영속화).

설계 근거: `docs/superpowers/specs/2026-07-02-multipose-walkcycle-c-design.md`

## Global Constraints

- **스테이징은 명시적 파일만.** `git add -A`/`git add .` 금지. 각 커밋은 그 태스크가 만든/수정한 파일만 `git add <path>`로. 다음 dev 파일은 **절대 커밋 금지·건드리지 말 것**: `apps/mobile/lib/data/card_gen_service.dart`(미커밋 터널 URL), `apps/mobile/ios/Podfile.lock`, `apps/mobile/coverage/`, `docs/battle-phase1-spec.md`, `apps/backend/spike_multipose.py`, `apps/backend/spike_out/`.
- **`card_gen_service.dart`는 이 플랜에서 수정하지 않는다.** walk 네트워크 호출은 신규 `walk_pose_service.dart`에 두고 `kBackendBaseUrl`만 import한다(터널 URL 유출 구조적 차단).
- **렌더·sim 무변경 보장(C=B 순수 추가):** 전투 sim/결정성/골든은 변경 금지. walk는 렌더 전용 상태. walkArtBytes 없으면 기존 field-B 경로 그대로(회귀 0).
- **영속화 순수 추가:** 기존 idle 저장/로드/삭제 경로 무변경. walk는 추가 파일(`<id>.walk.png`)·추가 필드일 뿐. 구 JSON(walk 필드 없음)은 그대로 로드되고 walkArtBytes=null.
- **신규 DB enum 없음.** `walk_status`는 평문 str(`none|pending|ready|failed`), 컬럼 3개 모두 nullable(기존 행 안전 + drift 가드 클린, `None≡"none"`).
- **walk_status 상수는 `app/models/canonical_item.py`에** 정의(`WALK_NONE/PENDING/READY/FAILED`) — repo·pose_pipeline이 공유 import(순환 회피).
- **백엔드 테스트:** `cd apps/backend && DEBUG=false pytest`. repo/DB 통합 테스트는 `snapforge_test` DB(pgvector) 필요 — 없으면 conftest가 skip.
- **클라 테스트:** `cd apps/mobile && flutter test`.
- **불변 게임 규칙(변경 금지):** 스탯 총량(효과=100·none=108), 타입 상성, cost=스탯 파생 룰북. 이 플랜은 이들을 건드리지 않는다(walk는 순수 시각).

---

## 파일 구조 (생성/수정)

**백엔드:**
- Modify `apps/backend/app/models/canonical_item.py` — walk 3컬럼 + WALK_* 상수 (T1)
- Create `apps/backend/alembic/versions/<hash>_add_walk_pose_columns.py` — autogenerate 마이그 (T1)
- Modify `apps/backend/app/integrations/fal_gen.py` — `generate_walk` + `_walk_args` + `_upload_png` (T2)
- Create `apps/backend/app/services/pose_pipeline.py` — `decide_kick`(순수)·`request_walk`·`_do_walk_generation`·`run_walk_generation` + STALE_THRESHOLD (T3, T4)
- Modify `apps/backend/app/services/canonical_repo.py` — `set_walk_pending`·`set_walk_result` (T4)
- Modify `apps/backend/app/routers/cards.py` — `POST /generate-pose`·`GET /pose/{key}` (T4)
- Modify `apps/backend/app/schemas/card.py` — `GeneratePoseInput`·`WalkStatusResponse`·`PosePayload` (T4)
- Test: `tests/test_migrations.py`(T1), `tests/test_fal_gen.py`(T2), `tests/test_pose_pipeline.py`(T3), `tests/test_pose_generation.py`+`tests/test_pose_router.py`(T4)

**클라:**
- Modify `apps/mobile/lib/data/models/game_models.dart` — `OwnedCard.walkArtBytes` + `copyWith` + `fromJson` 파라미터 (T5)
- Modify `apps/mobile/lib/data/collection_repository.dart` — `addWalk` 인터페이스 (T6)
- Modify `apps/mobile/lib/data/local_collection_repository.dart` — walk 저장/로드/삭제 (T6)
- Create `apps/mobile/lib/data/walk_pose_service.dart` — `WalkPoseClient`·`HttpWalkPoseClient`·parse 헬퍼 (T7)
- Modify `apps/mobile/lib/data/collection_store.dart` — `ensureWalk` 오케스트레이션 (T7)
- Create `apps/mobile/lib/features/battle/render/pose_select.dart` — 순수 `poseFor` (T8)
- Modify `apps/mobile/lib/features/battle/render/battle_game.dart` — `_walkCache` + 스왑 (T8)
- Test: `test/data/owned_card_walk_test.dart`(T5), `test/data/local_collection_repository_test.dart`(T6), `test/data/walk_pose_service_test.dart`·`test/data/collection_store_walk_test.dart`(T7), `test/battle/pose_select_test.dart`(T8)

**레이어 게이트:** T1(마이그) → T2~T4(백엔드) → T5~T7(클라) → T8(렌더). 각 레이어 완료 시 그 이전 레이어의 테스트가 전부 그린이어야 다음 진입.

---

## Layer 1 — 마이그레이션

### Task 1: canonical_item walk 컬럼 + 첫 실제 Alembic autogenerate 마이그레이션 ⭐

**Files:**
- Modify: `apps/backend/app/models/canonical_item.py`
- Create: `apps/backend/alembic/versions/<hash>_add_walk_pose_columns.py` (autogenerate 산출물)
- Test: `apps/backend/tests/test_migrations.py`

**Interfaces:**
- Produces: `CanonicalItem.walk_sprite_base64: Optional[str]`, `.walk_status: Optional[str]`, `.walk_requested_at: Optional[datetime]`; 상수 `WALK_NONE="none"`, `WALK_PENDING="pending"`, `WALK_READY="ready"`, `WALK_FAILED="failed"` in `app.models.canonical_item`.

> ⭐ 이건 방금 도입한 Alembic 인프라의 **첫 실전**이다. autogenerate가 **3컬럼만** 잡는지(다른 변경 안 딸려오는지), drift 가드가 빈 diff인지, enum-label 가드가 그대로인지 실제로 확인한다. 3컬럼 모두 nullable로 두는 이유: NOT NULL + 기존 행 = server_default 필요 → autogenerate가 자주 틀리는 지점이라 회피. `None`을 코드에서 `"none"`으로 정규화한다.
>
> **전제(중요)**: `alembic revision --autogenerate`는 **살아있는 Postgres가 head 상태**여야 동작(모델↔실DB 비교). 실행 전 `docker compose up -d` + `cd apps/backend && alembic upgrade head` 확인. DB를 못 띄우면 autogenerate 대신 손으로 마이그 작성 가능하나, ⭐ 인프라 실전 검증 목적상 **DB를 띄워 autogenerate로 진행 권장**. (컨트롤러 체크포인트 지점.)

- [ ] **Step 1: 실패 테스트 작성** — `tests/test_migrations.py` 끝에 walk 컬럼 존재 검증 추가.

```python
async def test_walk_columns_present(session):
    """C 마이그레이션: canonical_item에 walk 3컬럼이 생성됐는지(전부 nullable)."""
    conn = await session.connection()
    rows = await conn.execute(text(
        "SELECT column_name, is_nullable FROM information_schema.columns "
        "WHERE table_name='canonical_item' AND column_name LIKE 'walk_%'"))
    cols = {r[0]: r[1] for r in rows}
    assert cols == {
        "walk_sprite_base64": "YES",
        "walk_status": "YES",
        "walk_requested_at": "YES",
    }
```

- [ ] **Step 2: 실패 확인** — `DEBUG=false pytest tests/test_migrations.py::test_walk_columns_present -v` → FAIL(컬럼 없음). DB 없으면 skip(그럼 Step 6에서 통합 확인).

- [ ] **Step 3: 모델에 컬럼 + 상수 추가** — `app/models/canonical_item.py`. 기존 A1 캐시 블록(`category` 필드) 바로 아래에 추가:

```python
    # 멀티포즈 C(walk): 물체당 1회 Kontext 생성·캐시. 렌더가 이동중 walk로 스왑.
    # 전부 nullable(기존 행 안전·drift 클린). walk_status None ≡ WALK_NONE.
    walk_sprite_base64: Optional[str] = Field(default=None)   # rembg 후 walk PNG base64
    walk_status: Optional[str] = Field(default=None)          # None|pending|ready|failed
    walk_requested_at: Optional[datetime] = Field(default=None)  # pending 진입 시각(stale 복구)
```

그리고 파일 하단(클래스 밖, `utcnow` 근처 상수 영역)에 walk_status 값 상수 추가:

```python
# walk_status 값(평문 str; None ≡ WALK_NONE). repo·pose_pipeline 공유(순환 회피).
WALK_NONE = "none"
WALK_PENDING = "pending"
WALK_READY = "ready"
WALK_FAILED = "failed"
```

- [ ] **Step 4: autogenerate 마이그레이션 생성** — 로컬 dev DB가 head 상태여야 함.

```bash
cd apps/backend
alembic revision --autogenerate -m "add walk pose columns to canonical_item"
```

- [ ] **Step 5: 생성물 수동 리뷰 ⭐** — 생성된 `alembic/versions/<hash>_add_walk_pose_columns.py`를 열어 확인:
  - `upgrade()`가 **정확히 3개** `op.add_column('canonical_item', sa.Column('walk_sprite_base64', sa.String()/sa.Text(), nullable=True))` 등 (전부 `nullable=True`).
  - **다른 변경이 딸려오지 않았는지**(Vector 재정의·enum drop/create·다른 테이블 변경 없음). 있으면 삭제(autogenerate 오검출).
  - `down_revision`이 baseline `4c74053d3ced`인지.
  - `downgrade()`가 3컬럼 `op.drop_column`인지.
  - 딸려온 노이즈가 있으면 손으로 제거해 3컬럼 add/drop만 남긴다.

- [ ] **Step 6: 마이그레이션 적용 + 전체 마이그 테스트** —

```bash
cd apps/backend
DEBUG=true python -m app.scripts.reset_db   # drop + upgrade head (walk 컬럼 반영)
DEBUG=false pytest tests/test_migrations.py -v
```
Expected: `test_walk_columns_present` PASS, `test_no_drift_baseline_matches_models` PASS(빈 diff — 모델↔마이그 일치), `test_enum_labels_match_models` PASS(enum 무변경), `test_baseline_builds_all_tables` PASS. DB 없으면 전부 skip — 그 경우 최소한 리뷰(Step 5)로 검증.

- [ ] **Step 7: 커밋**

```bash
git add apps/backend/app/models/canonical_item.py \
        apps/backend/alembic/versions/*_add_walk_pose_columns.py \
        apps/backend/tests/test_migrations.py
git commit -m "feat(walk): canonical_item walk 3컬럼 + 첫 실제 Alembic 마이그(전부 nullable·평문 status)"
```

---

## Layer 2 — 백엔드

### Task 2: fal_gen.generate_walk (Kontext)

**Files:**
- Modify: `apps/backend/app/integrations/fal_gen.py`
- Test: `apps/backend/tests/test_fal_gen.py`

**Interfaces:**
- Consumes: 없음(순수 신규).
- Produces: `async generate_walk(idle_png: bytes, *, seed: int = 1) -> bytes`(Kontext raw PNG), `_walk_args(image_url: str, *, seed: int) -> dict`(순수 arg 빌더), `WALK_INSTR: str`, `KONTEXT_MODEL: str`.

> 코드베이스 관례: fal 네트워크 호출은 테스트 안 함, **arg 빌더(순수)만** 테스트(`_build_args` 선례). generate_walk는 spike 검증 파라미터(steps 28·guidance 2.5) 그대로.

- [ ] **Step 1: 실패 테스트 작성** — `tests/test_fal_gen.py`에 추가:

```python
from app.integrations.fal_gen import _walk_args, WALK_INSTR


def test_walk_args_kontext_params():
    a = _walk_args("https://x/idle.png", seed=3)
    assert a["image_url"] == "https://x/idle.png"
    assert a["prompt"] == WALK_INSTR
    assert a["num_inference_steps"] == 28
    assert a["guidance_scale"] == 2.5
    assert a["seed"] == 3


def test_walk_instr_mentions_identity_and_walking():
    # 정체성 보존 + 걷기 포즈 지시(spike 검증 프롬프트).
    assert "identical" in WALK_INSTR
    assert "walking" in WALK_INSTR
```

- [ ] **Step 2: 실패 확인** — `DEBUG=false pytest tests/test_fal_gen.py::test_walk_args_kontext_params -v` → FAIL(import 에러).

- [ ] **Step 3: 구현** — `fal_gen.py` 상단 import에 `import base64` 추가(현재 없음). 파일 하단(`generate` 함수 뒤)에:

```python
KONTEXT_MODEL = "fal-ai/flux-kontext/dev"
# spike 검증(2026-07-02): 3형태×3seed 정체성 보존 + 걷기 성공.
WALK_INSTR = (
    "Keep this creature identical — same body shape, colors, face, and style. "
    "Change only the pose to a clear walking pose, mid-stride, legs apart. "
    "Plain background."
)


def _walk_args(image_url: str, *, seed: int) -> dict:
    """Kontext walk arg 빌더(순수·테스트 대상)."""
    return {
        "image_url": image_url,
        "prompt": WALK_INSTR,
        "num_inference_steps": 28,
        "guidance_scale": 2.5,
        "seed": seed,
    }


async def _upload_png(png: bytes) -> str:
    """로컬 PNG → fal image_url. upload_async 우선, 실패 시 data_uri 폴백."""
    import fal_client
    try:
        return await fal_client.upload_async(png, "image/png")
    except Exception:  # noqa: BLE001
        return "data:image/png;base64," + base64.standard_b64encode(png).decode()


async def generate_walk(idle_png: bytes, *, seed: int = 1) -> bytes:
    """idle 스프라이트(PNG) → Kontext walk 포즈 raw PNG. rembg는 호출측."""
    import fal_client
    image_url = await _upload_png(idle_png)
    handler = await fal_client.submit_async(
        KONTEXT_MODEL, arguments=_walk_args(image_url, seed=seed))
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content
```

- [ ] **Step 4: 통과 확인** — `DEBUG=false pytest tests/test_fal_gen.py -v` → 전부 PASS(신규 2개 + 기존 전부).

- [ ] **Step 5: 커밋**

```bash
git add apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_fal_gen.py
git commit -m "feat(walk): fal_gen.generate_walk(Kontext·steps28·guidance2.5) + 순수 _walk_args"
```

---

### Task 3: pose_pipeline.decide_kick (순수 결정 로직) ⭐

**Files:**
- Create: `apps/backend/app/services/pose_pipeline.py`
- Test: `apps/backend/tests/test_pose_pipeline.py`

**Interfaces:**
- Consumes: `WALK_READY/PENDING` from `app.models.canonical_item`.
- Produces: `decide_kick(status: Optional[str], requested_at: Optional[datetime], now: datetime) -> bool`; `STALE_THRESHOLD: timedelta`.

> ⭐ walk 생성을 (재)시작할지의 **핵심 결정 매트릭스**. idle 존재 가드는 호출측(request_walk). 순수 함수라 DB 없이 전수 테스트.

- [ ] **Step 1: 실패 테스트 작성** — `tests/test_pose_pipeline.py`:

```python
from datetime import datetime, timedelta, timezone

from app.services.pose_pipeline import decide_kick, STALE_THRESHOLD

_NOW = datetime(2026, 7, 2, 12, 0, 0, tzinfo=timezone.utc)


def test_none_status_kicks():
    assert decide_kick(None, None, _NOW) is True
    assert decide_kick("none", None, _NOW) is True


def test_ready_does_not_kick():
    assert decide_kick("ready", _NOW, _NOW) is False


def test_failed_kicks():
    assert decide_kick("failed", _NOW - timedelta(minutes=1), _NOW) is True


def test_fresh_pending_does_not_kick():
    assert decide_kick("pending", _NOW - timedelta(minutes=1), _NOW) is False


def test_stale_pending_kicks():
    assert decide_kick("pending", _NOW - (STALE_THRESHOLD + timedelta(minutes=1)),
                       _NOW) is True


def test_pending_without_timestamp_kicks():
    # 비정상(pending인데 시각 없음) → 재킥 허용.
    assert decide_kick("pending", None, _NOW) is True


def test_stale_threshold_is_20_minutes():
    assert STALE_THRESHOLD == timedelta(minutes=20)
```

- [ ] **Step 2: 실패 확인** — `DEBUG=false pytest tests/test_pose_pipeline.py -v` → FAIL(모듈 없음).

- [ ] **Step 3: 구현** — `app/services/pose_pipeline.py` 생성(이 태스크는 decide_kick + 상수만; 나머지 함수는 T4에서 추가):

```python
"""멀티포즈 C(walk) 서버 파이프라인. decide_kick(순수 결정) + 생성/요청(T4)."""
from __future__ import annotations

from datetime import datetime, timedelta
from typing import Optional

from app.models.canonical_item import WALK_PENDING, WALK_READY

# Kontext dev 최대 지연(~16분) + 여유. pending이 이보다 오래면 서버死 추정 → 재킥.
STALE_THRESHOLD = timedelta(minutes=20)


def decide_kick(status: Optional[str], requested_at: Optional[datetime],
                now: datetime) -> bool:
    """walk 생성을 (재)시작할지. idle 존재 가드는 호출측(request_walk).
    ready=진행 불필요, fresh pending=진행중, stale pending=서버死 추정 재킥,
    none/failed/미지=킥."""
    if status == WALK_READY:
        return False
    if status == WALK_PENDING:
        if requested_at is None:
            return True  # 비정상 pending → 재킥
        return (now - requested_at) >= STALE_THRESHOLD
    return True  # none | failed | None | 미지값
```

- [ ] **Step 4: 통과 확인** — `DEBUG=false pytest tests/test_pose_pipeline.py -v` → 7개 PASS.

- [ ] **Step 5: 커밋**

```bash
git add apps/backend/app/services/pose_pipeline.py apps/backend/tests/test_pose_pipeline.py
git commit -m "feat(walk): pose_pipeline.decide_kick 순수 결정(idle가드 호출측·stale 20분)"
```

---

### Task 4: 생성 코어 + repo 헬퍼 + generate-pose/pose 엔드포인트 ⭐

**Files:**
- Modify: `apps/backend/app/services/pose_pipeline.py` (`_do_walk_generation`·`run_walk_generation`·`request_walk`)
- Modify: `apps/backend/app/services/canonical_repo.py` (`set_walk_pending`·`set_walk_result`)
- Modify: `apps/backend/app/schemas/card.py` (3 스키마)
- Modify: `apps/backend/app/routers/cards.py` (2 엔드포인트)
- Test: `apps/backend/tests/test_pose_generation.py`(async·DB), `apps/backend/tests/test_pose_router.py`(sync·TestClient)

> ⚠️ **테스트 파일 2개로 분리**: async DB 테스트(repo/생성코어/request_walk)는 `test_pose_generation.py`(`pytestmark=asyncio`, conftest `session` 픽스처), sync 라우터 테스트(TestClient)는 `test_pose_router.py`(마커 없음, `test_cards_endpoint.py` 선례). 한 파일에 섞으면 pytest-asyncio strict 모드가 깨진다.

**Interfaces:**
- Consumes: `decide_kick`·`STALE_THRESHOLD`(T3); `fal_gen.generate_walk`(T2); `fal_bg.remove_background`; `keep_largest_in_sprite`; `canonical_repo.get_by_key`·`upsert`; `async_session_maker`; `WALK_*` 상수; `utcnow`.
- Produces: `set_walk_pending(session, item, now)`·`set_walk_result(session, item, sprite_b64, status)`; `_do_walk_generation(session, item)`·`run_walk_generation(key)`·`request_walk(session, item, background, now) -> str`; `POST /api/v1/cards/generate-pose`(body `{canonicalKey}` → `{walkStatus}`); `GET /api/v1/cards/pose/{key}` → `{walkStatus, walkSpriteBase64?}`.

> ⭐ 검증 포인트: idle 없으면 킥 안 하고 상태 반환(에러 아님), pending 중복 안 킥, stale 재킥, failed 처리. TestClient는 BackgroundTask를 응답 후 동기 실행하므로 no-op 몽키패치로 실제 Kontext 호출 차단.

- [ ] **Step 1: repo 헬퍼 실패 테스트** — `tests/test_pose_generation.py`(신규·async) 상단 + repo 헬퍼 테스트:

```python
import base64

import pytest
from fastapi import BackgroundTasks

from app.models.canonical_item import utcnow
from app.services import canonical_repo as repo
from app.services import pose_pipeline

pytestmark = pytest.mark.asyncio

_CARD = {"name": "바나나", "element": "organic", "attack": 40, "health": 30,
         "speed": 20, "special": 10, "effect": "explode", "rarity": "epic"}


async def _seed(session, *, idle: str | None, status=None):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    vals["sprite_base64"] = idle
    item = await repo.upsert(session, values=vals, force=False)
    if status is not None:
        await repo.set_walk_result(session, item, None, status)
    return await repo.get_by_key(session, "banana")


async def test_set_walk_pending_and_result(session):
    item = await _seed(session, idle="idle")
    now = utcnow()
    await repo.set_walk_pending(session, item, now)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "pending" and got.walk_requested_at is not None
    await repo.set_walk_result(session, got, "SPR", "ready")
    got2 = await repo.get_by_key(session, "banana")
    assert got2.walk_status == "ready" and got2.walk_sprite_base64 == "SPR"
```

- [ ] **Step 2: 실패 확인** — `DEBUG=false pytest tests/test_pose_generation.py::test_set_walk_pending_and_result -v` → FAIL(속성 없음). DB 없으면 skip.

- [ ] **Step 3: repo 헬퍼 구현** — `canonical_repo.py`에 추가(`bump_capture` 뒤, `from datetime import datetime` import 필요 시 추가):

```python
async def set_walk_pending(session: AsyncSession, item: CanonicalItem, now) -> None:
    item.walk_status = "pending"
    item.walk_requested_at = now
    session.add(item)
    await session.commit()


async def set_walk_result(session: AsyncSession, item: CanonicalItem,
                          sprite_b64, status: str) -> None:
    item.walk_sprite_base64 = sprite_b64
    item.walk_status = status
    session.add(item)
    await session.commit()
```

- [ ] **Step 4: 통과 확인** — `DEBUG=false pytest tests/test_pose_generation.py::test_set_walk_pending_and_result -v` → PASS(또는 DB 없으면 skip).

- [ ] **Step 5: 생성 코어 + request_walk 실패 테스트** — `tests/test_pose_generation.py`에 추가:

```python
async def test_do_walk_generation_ready(session, monkeypatch):
    item = await _seed(session, idle=base64.standard_b64encode(b"idle").decode())

    async def fake_gen(idle_png, *, seed=1):
        return b"walkraw"

    async def fake_rembg(b):
        return b"walkclean"

    monkeypatch.setattr(pose_pipeline.fal_gen, "generate_walk", fake_gen)
    monkeypatch.setattr(pose_pipeline.fal_bg, "remove_background", fake_rembg)
    monkeypatch.setattr(pose_pipeline, "keep_largest_in_sprite", lambda b: b)

    await pose_pipeline._do_walk_generation(session, item)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "ready"
    assert base64.standard_b64decode(got.walk_sprite_base64) == b"walkclean"


async def test_do_walk_generation_failed_on_exception(session, monkeypatch):
    item = await _seed(session, idle=base64.standard_b64encode(b"idle").decode())

    async def boom(idle_png, *, seed=1):
        raise RuntimeError("fal down")

    monkeypatch.setattr(pose_pipeline.fal_gen, "generate_walk", boom)
    await pose_pipeline._do_walk_generation(session, item)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "failed" and got.walk_sprite_base64 is None


async def test_do_walk_generation_skips_without_idle(session):
    item = await _seed(session, idle=None)
    await pose_pipeline._do_walk_generation(session, item)
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status is None  # 킥 안 함(idle 없음)


async def test_request_walk_none_kicks(session, monkeypatch):
    item = await _seed(session, idle="idle")
    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "pending"
    assert len(bg.tasks) == 1
    got = await repo.get_by_key(session, "banana")
    assert got.walk_status == "pending" and got.walk_requested_at is not None


async def test_request_walk_ready_no_kick(session, monkeypatch):
    item = await _seed(session, idle="idle", status="ready")
    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "ready" and len(bg.tasks) == 0


async def test_request_walk_no_idle_no_kick(session, monkeypatch):
    item = await _seed(session, idle=None)
    monkeypatch.setattr(pose_pipeline, "run_walk_generation", lambda k: None)
    bg = BackgroundTasks()
    status = await pose_pipeline.request_walk(session, item, bg, utcnow())
    assert status == "none" and len(bg.tasks) == 0  # None→"none" 정규화
```

- [ ] **Step 6: 실패 확인** — `DEBUG=false pytest tests/test_pose_generation.py -v -k "walk_generation or request_walk"` → FAIL(함수 없음). DB 없으면 skip.

- [ ] **Step 7: 생성 코어 + request_walk 구현** — `pose_pipeline.py`에 import + 함수 추가. **기존 T3의 `from app.models.canonical_item import WALK_PENDING, WALK_READY` 줄을 아래처럼 확장**(중복 import 금지 — WALK_FAILED·WALK_NONE 추가)하고, 나머지 import를 상단에 추가:

```python
import base64
import logging

from fastapi import BackgroundTasks

from app.core.db import async_session_maker
from app.integrations import fal_bg, fal_gen
# (T3에서 추가한 줄을 확장) ↓
from app.models.canonical_item import (WALK_FAILED, WALK_NONE, WALK_PENDING,
                                       WALK_READY)
from app.services import canonical_repo as repo
from app.services.object_isolate import keep_largest_in_sprite

logger = logging.getLogger(__name__)


async def _do_walk_generation(session, item) -> None:
    """item.sprite_base64 → Kontext walk → rembg → item 캐시·커밋.
    (세션·item 주입 = 테스트 용이). idle 없으면 no-op."""
    if not item.sprite_base64:
        return
    try:
        idle = base64.standard_b64decode(item.sprite_base64)
        raw = await fal_gen.generate_walk(idle)
        clean = keep_largest_in_sprite(await fal_bg.remove_background(raw))
        await repo.set_walk_result(
            session, item, base64.standard_b64encode(clean).decode(), WALK_READY)
    except Exception:
        logger.exception("walk generation failed key=%s", item.canonical_key)
        await repo.set_walk_result(session, item, None, WALK_FAILED)


async def run_walk_generation(key: str) -> None:
    """BackgroundTask 진입점 — 자체 세션 획득 후 위임."""
    async with async_session_maker() as session:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await _do_walk_generation(session, item)


async def request_walk(session, item, background: BackgroundTasks, now) -> str:
    """item(존재 보장) → walk 상태 반환. idle 있으면 필요 시 킥(BackgroundTask)."""
    status = item.walk_status or WALK_NONE
    if not item.sprite_base64:
        return status  # idle sprite 없음 → 킥 안 함
    if not decide_kick(item.walk_status, item.walk_requested_at, now):
        return status
    await repo.set_walk_pending(session, item, now)
    background.add_task(run_walk_generation, item.canonical_key)
    return WALK_PENDING
```

- [ ] **Step 8: 통과 확인** — `DEBUG=false pytest tests/test_pose_generation.py -v -k "walk_generation or request_walk"` → PASS(또는 skip).

- [ ] **Step 9: 스키마 + 엔드포인트 실패 테스트** — `tests/test_pose_router.py`(신규·sync, `test_cards_endpoint.py` 선례) 생성. 마커 없음:

```python
from types import SimpleNamespace

import pytest
from fastapi.testclient import TestClient

import app.routers.cards as cards_mod
from app.core.db import get_session
from app.main import app


@pytest.fixture
def client(monkeypatch):
    app.dependency_overrides[get_session] = lambda: None
    c = TestClient(app)
    yield c
    app.dependency_overrides.clear()


def test_generate_pose_kicks(client, monkeypatch):
    async def fake_get(session, key):
        return SimpleNamespace(canonical_key=key)

    async def fake_request(session, item, bg, now):
        return "pending"

    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    monkeypatch.setattr(cards_mod.pose_pipeline, "request_walk", fake_request)
    r = client.post("/api/v1/cards/generate-pose", json={"canonicalKey": "banana"})
    assert r.status_code == 200 and r.json()["walkStatus"] == "pending"


def test_generate_pose_404_when_missing(client, monkeypatch):
    async def fake_get(session, key):
        return None
    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.post("/api/v1/cards/generate-pose", json={"canonicalKey": "nope"})
    assert r.status_code == 404


def test_get_pose_ready_returns_sprite(client, monkeypatch):
    async def fake_get(session, key):
        return SimpleNamespace(walk_status="ready", walk_sprite_base64="B64")
    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.get("/api/v1/cards/pose/banana")
    assert r.status_code == 200
    b = r.json()
    assert b["walkStatus"] == "ready" and b["walkSpriteBase64"] == "B64"


def test_get_pose_pending_no_sprite(client, monkeypatch):
    async def fake_get(session, key):
        return SimpleNamespace(walk_status="pending", walk_sprite_base64="X")
    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.get("/api/v1/cards/pose/banana")
    assert r.json()["walkStatus"] == "pending"
    assert r.json()["walkSpriteBase64"] is None  # ready 아닐 땐 안 내려줌
```

- [ ] **Step 10: 실패 확인** — `DEBUG=false pytest tests/test_pose_router.py -v` → FAIL(엔드포인트 없음).

- [ ] **Step 11: 스키마 구현** — `app/schemas/card.py`에 추가:

```python
class GeneratePoseInput(BaseModel):
    canonicalKey: str


class WalkStatusResponse(BaseModel):
    walkStatus: str


class PosePayload(BaseModel):
    walkStatus: str
    walkSpriteBase64: Optional[str] = None
```

- [ ] **Step 12: 엔드포인트 구현** — `app/routers/cards.py`. import 추가:

```python
from fastapi import BackgroundTasks
from app.models.canonical_item import utcnow
from app.schemas.card import GeneratePoseInput, PosePayload, WalkStatusResponse
from app.services import pose_pipeline
```

기존 `delete_canonical` 앞(또는 파일 끝)에 엔드포인트 추가:

```python
@router.post("/generate-pose", response_model=WalkStatusResponse)
async def generate_pose(body: GeneratePoseInput, background: BackgroundTasks,
                        session: AsyncSession = Depends(get_session)):
    item = await repo.get_by_key(session, body.canonicalKey)
    if item is None:
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    status = await pose_pipeline.request_walk(session, item, background, utcnow())
    return WalkStatusResponse(walkStatus=status)


@router.get("/pose/{key}", response_model=PosePayload)
async def get_pose(key: str, session: AsyncSession = Depends(get_session)):
    item = await repo.get_by_key(session, key)
    if item is None:
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    status = item.walk_status or "none"
    sprite = item.walk_sprite_base64 if status == "ready" else None
    return PosePayload(walkStatus=status, walkSpriteBase64=sprite)
```

- [ ] **Step 13: 전체 백엔드 테스트** — `DEBUG=false pytest -v` → 신규 전부 PASS + 기존 전부 PASS(레이어 게이트: 백엔드 그린).

- [ ] **Step 14: 커밋**

```bash
git add apps/backend/app/services/pose_pipeline.py \
        apps/backend/app/services/canonical_repo.py \
        apps/backend/app/schemas/card.py \
        apps/backend/app/routers/cards.py \
        apps/backend/tests/test_pose_generation.py \
        apps/backend/tests/test_pose_router.py
git commit -m "feat(walk): generate-pose/pose 엔드포인트 + BackgroundTask 생성코어 + repo 헬퍼(idle가드·dedup·stale·failed)"
```

---

## Layer 3 — 클라이언트

### Task 5: OwnedCard.walkArtBytes + copyWith + fromJson

**Files:**
- Modify: `apps/mobile/lib/data/models/game_models.dart`
- Test: `apps/mobile/test/data/owned_card_walk_test.dart`

**Interfaces:**
- Produces: `OwnedCard.walkArtBytes: Uint8List?`(생성자 `this.walkArtBytes`), `OwnedCard copyWith({Uint8List? walkArtBytes})`(set-only), `OwnedCard.fromJson(j, {Uint8List? artBytes, Uint8List? walkArtBytes})`. `toJson`은 **무변경**(walk 존재=파일 존재로 관리, idle과 동형).

- [ ] **Step 1: 실패 테스트 작성** — `test/data/owned_card_walk_test.dart`:

```dart
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _card() => const OwnedCard(
      id: 'gen-1', name: 'n', element: CardElement.metal,
      rarity: CardRarity.common, icon: Icons.auto_awesome, level: 1,
      attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: 'k');

void main() {
  test('walkArtBytes 기본 null', () {
    expect(_card().walkArtBytes, isNull);
  });

  test('copyWith(walkArtBytes) 설정 + 나머지 보존', () {
    final w = Uint8List.fromList([1, 2, 3]);
    final c = _card().copyWith(walkArtBytes: w);
    expect(c.walkArtBytes, w);
    expect(c.id, 'gen-1');
    expect(c.canonicalKey, 'k');
    expect(c.attack, 25);
  });

  test('copyWith() 인자 없으면 기존 walk 유지', () {
    final w = Uint8List.fromList([9]);
    final c = _card().copyWith(walkArtBytes: w).copyWith();
    expect(c.walkArtBytes, w);
  });

  test('fromJson walkArtBytes 파라미터 하이드레이트', () {
    final w = Uint8List.fromList([7]);
    final j = _card().toJson();
    final c = OwnedCard.fromJson(j, walkArtBytes: w);
    expect(c.walkArtBytes, w);
  });

  test('fromJson walk 없으면 null (구 JSON 후방호환)', () {
    final c = OwnedCard.fromJson(_card().toJson());
    expect(c.walkArtBytes, isNull);
  });

  test('toJson에 walk 키 없음(파일 존재로 관리)', () {
    expect(_card().toJson().containsKey('walkArtBytes'), isFalse);
  });
}
```

- [ ] **Step 2: 실패 확인** — `flutter test test/data/owned_card_walk_test.dart` → FAIL(walkArtBytes/copyWith 없음).

- [ ] **Step 3: 구현** — `game_models.dart` `OwnedCard`:
  - `final Uint8List? artBytes;` 아래에 `final Uint8List? walkArtBytes; // 걷기 포즈(C, null→idle+bob/sway 폴백)` 추가.
  - 생성자 `this.artBytes,` 아래에 `this.walkArtBytes,` 추가.
  - `deckCost` getter 아래에 copyWith 추가:

```dart
  /// walk 포즈 세팅용(set-only; walk는 지우지 않음). 나머지 필드 보존.
  OwnedCard copyWith({Uint8List? walkArtBytes}) => OwnedCard(
        id: id, name: name, element: element, rarity: rarity, icon: icon,
        level: level, attack: attack, health: health, speed: speed,
        special: special, effectName: effectName, effectDesc: effectDesc,
        effect: effect, artBytes: artBytes, canonicalKey: canonicalKey,
        walkArtBytes: walkArtBytes ?? this.walkArtBytes,
      );
```

  - `fromJson` 시그니처를 `factory OwnedCard.fromJson(Map<String, dynamic> j, {Uint8List? artBytes, Uint8List? walkArtBytes})`로 변경하고, 생성자 호출 끝의 `artBytes: artBytes,` 아래에 `walkArtBytes: walkArtBytes,` 추가.

- [ ] **Step 4: 통과 확인** — `flutter test test/data/owned_card_walk_test.dart` → PASS.

- [ ] **Step 5: 회귀 확인 + 커밋** — `flutter test test/data/` → 기존 모델/스토어/repo 테스트 전부 PASS.

```bash
git add apps/mobile/lib/data/models/game_models.dart apps/mobile/test/data/owned_card_walk_test.dart
git commit -m "feat(walk): OwnedCard.walkArtBytes + copyWith(set-only) + fromJson 파라미터(toJson 무변경)"
```

---

### Task 6: LocalCollectionRepository walk 저장/로드/삭제 ⭐ (검증된 영속화 순수 확장)

**Files:**
- Modify: `apps/mobile/lib/data/collection_repository.dart`
- Modify: `apps/mobile/lib/data/local_collection_repository.dart`
- Test: `apps/mobile/test/data/local_collection_repository_test.dart`

**Interfaces:**
- Consumes: `OwnedCard.walkArtBytes`·`fromJson(..., walkArtBytes:)`·`copyWith`(T5).
- Produces: `CollectionRepository.addWalk(String id, Uint8List walkBytes)`; Local 구현에서 `<id>.walk.png` 저장/로드/삭제.

> ⭐ **검증된 영속화(2e6f44f)를 건드리므로 회귀 최우선.** walk는 순수 추가: 기존 idle 저장/로드/삭제 경로 무변경. 파일명 `<id>.walk.png`는 `_safeId`가 점을 금지하므로 다른 카드의 `<id>.png`와 충돌 불가.

- [ ] **Step 1: 실패 테스트 작성** — `test/data/local_collection_repository_test.dart`에 추가(기존 `_card` 헬퍼 재사용). `import 'dart:typed_data';`가 이미 있음:

```dart
  test('walk round-trip: addWalk 후 load가 walkArtBytes 하이드레이트', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-1', art: Uint8List.fromList([1])));
    final walk = Uint8List.fromList([5, 6, 7]);
    await repo.addWalk('gen-1', walk);
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.walkArtBytes, walk);
    expect(loaded.single.artBytes, Uint8List.fromList([1])); // idle 무변경
  });

  test('회귀: walk 없는 카드는 walkArtBytes null (idle 경로 무변경)', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-2', art: Uint8List.fromList([2])));
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.walkArtBytes, isNull);
    expect(loaded.single.artBytes, Uint8List.fromList([2]));
  });

  test('removeCaptured가 walk 파일도 삭제', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-3', art: Uint8List.fromList([3])));
    await repo.addWalk('gen-3', Uint8List.fromList([8]));
    expect(File('${dir.path}/collection_images/gen-3.walk.png').existsSync(), isTrue);
    await repo.removeCaptured('gen-3');
    expect(File('${dir.path}/collection_images/gen-3.walk.png').existsSync(), isFalse);
    expect(File('${dir.path}/collection_images/gen-3.png').existsSync(), isFalse);
  });

  test('addWalk: 불량 id는 저장 스킵(경로우회 방어)', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addWalk('../evil', Uint8List.fromList([1]));
    expect(Directory('${dir.path}/collection_images').existsSync(), isFalse);
  });
```

- [ ] **Step 2: 실패 확인** — `flutter test test/data/local_collection_repository_test.dart` → FAIL(addWalk 없음).

- [ ] **Step 3: 인터페이스 확장** — `collection_repository.dart`에 메서드 추가:

```dart
  /// 카드 1장의 walk 포즈 이미지 저장(<id>.walk.png). idle과 독립·추가.
  Future<void> addWalk(String id, Uint8List walkBytes);
```
그리고 파일 상단 import에 `import 'dart:typed_data';` 추가(현재 없음).

- [ ] **Step 4: Local 구현** — `local_collection_repository.dart`:
  - walk 파일 경로 헬퍼 추가(`_imageFile` 아래):

```dart
  // <id>.walk.png — _safeId가 점(.)을 금지하므로 다른 카드 <id>.png와 충돌 불가.
  File _walkFile(String id) => File('${_imagesDir.path}/$id.walk.png');
```

  - `_readFromDisk`의 항목 로드 루프에서 idle 읽은 뒤 walk도 읽어 넘김:

```dart
          Uint8List? art;
          final imgf = _imageFile(id);
          if (imgf.existsSync()) art = await imgf.readAsBytes();
          Uint8List? walk;
          final wf = _walkFile(id);
          if (wf.existsSync()) walk = await wf.readAsBytes();
          out.add(OwnedCard.fromJson(map, artBytes: art, walkArtBytes: walk));
```

  - `removeCaptured`에서 walk 파일도 삭제(`imgf.delete()` 뒤):

```dart
      final wf = _walkFile(id);
      if (wf.existsSync()) await wf.delete();
```

  - `addWalk` 구현 추가(`removeCaptured` 뒤):

```dart
  @override
  Future<void> addWalk(String id, Uint8List walkBytes) {
    return _enqueue(() async {
      if (!_safeId.hasMatch(id)) return; // 경로우회 방어
      _cache ??= await _readFromDisk();
      await _imagesDir.create(recursive: true);
      await _walkFile(id).writeAsBytes(walkBytes, flush: true);
      final i = _cache!.indexWhere((c) => c.id == id);
      if (i >= 0) _cache![i] = _cache![i].copyWith(walkArtBytes: walkBytes);
    });
  }
```

- [ ] **Step 5: 통과 확인** — `flutter test test/data/local_collection_repository_test.dart` → 신규 4개 + 기존 전부 PASS(idle round-trip·버전리셋·이미지누락 회귀 그린).

- [ ] **Step 6: 커밋**

```bash
git add apps/mobile/lib/data/collection_repository.dart \
        apps/mobile/lib/data/local_collection_repository.dart \
        apps/mobile/test/data/local_collection_repository_test.dart
git commit -m "feat(walk): CollectionRepository.addWalk + <id>.walk.png 저장/로드/삭제(idle 경로 무변경·회귀)"
```

---

### Task 7: walk_pose_service + CollectionStore.ensureWalk 오케스트레이션

**Files:**
- Create: `apps/mobile/lib/data/walk_pose_service.dart`
- Modify: `apps/mobile/lib/data/collection_store.dart`
- Test: `apps/mobile/test/data/walk_pose_service_test.dart`, `apps/mobile/test/data/collection_store_walk_test.dart`

**Interfaces:**
- Consumes: `OwnedCard`·`copyWith`(T5); `CollectionRepository.addWalk`(T6); `kBackendBaseUrl`(from `card_gen_service.dart`, import만).
- Produces: `abstract WalkPoseClient { Future<String> requestWalk(String key); Future<Uint8List?> pollWalk(String key); }`; `HttpWalkPoseClient`; 순수 `parseWalkStatus(Map)->String`·`parseWalkSprite(Map)->Uint8List?`; `CollectionStore.ensureWalk(OwnedCard)`, 생성자 `CollectionStore({repository, walkClient, pollSchedule})`.

> `card_gen_service.dart`는 **수정하지 않는다**(터널 URL 보호) — `kBackendBaseUrl`만 import. 네트워크는 테스트 안 함(관례), parse 헬퍼만 순수 테스트. 스토어는 fake client/repo + zero-delay 스케줄로 결정적 테스트.

- [ ] **Step 1: parse 헬퍼 실패 테스트** — `test/data/walk_pose_service_test.dart`:

```dart
import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/walk_pose_service.dart';

void main() {
  test('parseWalkStatus 읽기 + 기본 none', () {
    expect(parseWalkStatus({'walkStatus': 'ready'}), 'ready');
    expect(parseWalkStatus({}), 'none');
  });

  test('parseWalkSprite: base64 → bytes, 없으면 null', () {
    final b = Uint8List.fromList([1, 2, 3]);
    expect(parseWalkSprite({'walkSpriteBase64': base64Encode(b)}), b);
    expect(parseWalkSprite({'walkSpriteBase64': null}), isNull);
    expect(parseWalkSprite({}), isNull);
  });
}
```

- [ ] **Step 2: 실패 확인** — `flutter test test/data/walk_pose_service_test.dart` → FAIL(모듈 없음).

- [ ] **Step 3: walk_pose_service 구현** — `walk_pose_service.dart` 생성:

```dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'card_gen_service.dart' show kBackendBaseUrl;

/// 순수: 응답 → walk 상태/스프라이트 (테스트 대상, 네트워크 무관).
String parseWalkStatus(Map<String, dynamic> j) =>
    j['walkStatus'] as String? ?? 'none';

Uint8List? parseWalkSprite(Map<String, dynamic> j) {
  final s = j['walkSpriteBase64'];
  return s is String ? base64Decode(s) : null;
}

/// walk 포즈 생성 요청/폴링. 테스트는 fake 주입.
abstract class WalkPoseClient {
  Future<String> requestWalk(String canonicalKey); // POST generate-pose → status
  Future<Uint8List?> pollWalk(String canonicalKey); // GET pose → ready면 bytes
}

class HttpWalkPoseClient implements WalkPoseClient {
  @override
  Future<String> requestWalk(String canonicalKey) async {
    try {
      final r = await http
          .post(Uri.parse('$kBackendBaseUrl/api/v1/cards/generate-pose'),
              headers: {'Content-Type': 'application/json'},
              body: jsonEncode({'canonicalKey': canonicalKey}))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return 'none';
      return parseWalkStatus(jsonDecode(r.body) as Map<String, dynamic>);
    } catch (_) {
      return 'none'; // no-throw: 촬영/전투 안 막음
    }
  }

  @override
  Future<Uint8List?> pollWalk(String canonicalKey) async {
    try {
      final r = await http
          .get(Uri.parse('$kBackendBaseUrl/api/v1/cards/pose/$canonicalKey'))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null;
      return parseWalkSprite(jsonDecode(r.body) as Map<String, dynamic>);
    } catch (_) {
      return null;
    }
  }
}
```

- [ ] **Step 4: parse 통과 확인** — `flutter test test/data/walk_pose_service_test.dart` → PASS.

- [ ] **Step 5: 스토어 오케스트레이션 실패 테스트** — `test/data/collection_store_walk_test.dart`:

```dart
import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_repository.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/data/walk_pose_service.dart';

OwnedCard _card(String id, {String key = 'k'}) => OwnedCard(
      id: id, name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.auto_awesome, level: 1, attack: 25, health: 25, speed: 25,
      special: 25, effectName: '', effectDesc: '', canonicalKey: key);

class _FakeRepo implements CollectionRepository {
  final walks = <String, Uint8List>{};
  @override
  Future<void> addWalk(String id, Uint8List b) async => walks[id] = b;
  @override
  Future<void> addCaptured(OwnedCard c) async {}
  @override
  Future<List<OwnedCard>> loadCaptured() async => [];
  @override
  Future<void> removeCaptured(String id) async {}
}

class _FakeClient implements WalkPoseClient {
  _FakeClient(this._bytes);
  final Uint8List? _bytes;
  int requestCount = 0;
  @override
  Future<String> requestWalk(String key) async {
    requestCount++;
    return 'pending';
  }
  @override
  Future<Uint8List?> pollWalk(String key) async => _bytes;
}

void main() {
  test('ensureWalk: ready면 walkArtBytes 세팅 + repo 저장 + notify', () async {
    final walk = Uint8List.fromList([1, 2]);
    final repo = _FakeRepo();
    final store = CollectionStore(
        repository: repo,
        walkClient: _FakeClient(walk),
        pollSchedule: const [Duration.zero]);
    final card = _card('gen-1');
    store.add(card); // ensureWalk 트리거
    var notified = false;
    store.addListener(() => notified = true);
    await store.ensureWalk(card);
    final got = store.cards.firstWhere((c) => c.id == 'gen-1');
    expect(got.walkArtBytes, walk);
    expect(repo.walks['gen-1'], walk);
    expect(notified, isTrue);
  });

  test('ensureWalk: 미완료(null)면 walkArtBytes 그대로 null, 크래시 없음', () async {
    final store = CollectionStore(
        repository: _FakeRepo(),
        walkClient: _FakeClient(null),
        pollSchedule: const [Duration.zero, Duration.zero]);
    final card = _card('gen-2');
    store.add(card);
    await store.ensureWalk(card);
    expect(store.cards.firstWhere((c) => c.id == 'gen-2').walkArtBytes, isNull);
  });

  test('ensureWalk: canonicalKey 비면 요청 안 함', () async {
    final client = _FakeClient(Uint8List.fromList([1]));
    final store = CollectionStore(
        repository: _FakeRepo(), walkClient: client,
        pollSchedule: const [Duration.zero]);
    await store.ensureWalk(_card('gen-3', key: ''));
    expect(client.requestCount, 0);
  });

  test('ensureWalk: 동시 호출 dedup(요청 1회)', () async {
    final client = _FakeClient(null);
    final store = CollectionStore(
        repository: _FakeRepo(), walkClient: client,
        pollSchedule: const [Duration.zero]);
    final card = _card('gen-4');
    final a = store.ensureWalk(card);
    final b = store.ensureWalk(card); // 첫 호출 in-flight 중
    await Future.wait([a, b]);
    expect(client.requestCount, 1);
  });
}
```

- [ ] **Step 6: 실패 확인** — `flutter test test/data/collection_store_walk_test.dart` → FAIL(ensureWalk/생성자 인자 없음).

- [ ] **Step 7: 스토어 구현** — `collection_store.dart`:
  - import 추가: `import 'dart:typed_data';`, `import 'walk_pose_service.dart';`
  - 생성자·필드 변경:

```dart
  CollectionStore({
    CollectionRepository? repository,
    WalkPoseClient? walkClient,
    List<Duration>? pollSchedule,
  })  : _repo = repository,
        _walkClient = walkClient,
        _pollSchedule = pollSchedule ??
            const [Duration(seconds: 2), Duration(seconds: 6), Duration(seconds: 15)];

  CollectionRepository? _repo;
  WalkPoseClient? _walkClient;
  final List<Duration> _pollSchedule; // 수집 세션 내 몇 회 폴(미완료→다음 세션 init 재개)
  final Set<String> _walkInFlight = {};
```

  - `init()`의 `notifyListeners();` 뒤(로드 카드 walk 재개):

```dart
      for (final c in captured) {
        if (c.walkArtBytes == null) ensureWalk(c); // fire-and-forget 재개
      }
```

  - `add()`에 walk 트리거 추가:

```dart
  void add(OwnedCard card) {
    _cards.insert(0, card); // 즉시 UI
    notifyListeners();
    _repo?.addCaptured(card).ignore(); // best-effort 영속
    ensureWalk(card); // walk 백그라운드 생성 발사(비블로킹)
  }
```

  - `add()` 뒤에 오케스트레이션 메서드 추가:

```dart
  /// walk 포즈 요청 → 상한 폴링 → ready면 로컬 저장·카드 갱신·notify.
  /// no-throw(촬영/전투 안 막음). 미완료면 조용히 종료(다음 세션 init 재개).
  Future<void> ensureWalk(OwnedCard card) async {
    if (card.canonicalKey.isEmpty || card.walkArtBytes != null) return;
    if (!_walkInFlight.add(card.id)) return; // 동시 호출 dedup
    try {
      _walkClient ??= HttpWalkPoseClient();
      await _walkClient!.requestWalk(card.canonicalKey);
      for (final delay in _pollSchedule) {
        await Future<void>.delayed(delay);
        final bytes = await _walkClient!.pollWalk(card.canonicalKey);
        if (bytes != null) {
          _applyWalk(card.id, bytes);
          return;
        }
      }
    } catch (_) {
      // no-throw: 다음 세션 init에서 재개
    } finally {
      _walkInFlight.remove(card.id);
    }
  }

  void _applyWalk(String id, Uint8List bytes) {
    final i = _cards.indexWhere((c) => c.id == id);
    if (i < 0) return;
    _cards[i] = _cards[i].copyWith(walkArtBytes: bytes);
    _repo?.addWalk(id, bytes).ignore();
    notifyListeners();
  }
```

- [ ] **Step 8: 통과 확인** — `flutter test test/data/collection_store_walk_test.dart` → 4개 PASS.

- [ ] **Step 9: 회귀 확인 + 커밋** — `flutter test test/data/` → 기존 collection_store·persist·repo 테스트 전부 PASS.

```bash
git add apps/mobile/lib/data/walk_pose_service.dart \
        apps/mobile/lib/data/collection_store.dart \
        apps/mobile/test/data/walk_pose_service_test.dart \
        apps/mobile/test/data/collection_store_walk_test.dart
git commit -m "feat(walk): walk_pose_service(client/parse) + CollectionStore.ensureWalk(요청·폴링·로컬저장·dedup)"
```

---

## Layer 4 — 렌더

### Task 8: battle_game walk 스프라이트 스왑 (field-B 재사용)

**Files:**
- Create: `apps/mobile/lib/features/battle/render/pose_select.dart`
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart`
- Test: `apps/mobile/test/battle/pose_select_test.dart`

**Interfaces:**
- Consumes: `OwnedCard.walkArtBytes`(T5); 기존 field-B `moving` 판정·`_artCache`·`_drawSpriteFullBody`·`FieldSpriteGeometry`.
- Produces: 순수 `poseFor<T>({required bool moving, T? idle, T? walk}) -> T?`.

> **렌더 전용·sim 무변경.** `moving`은 field-B가 이미 계산(prev/current 변위). walk 있고 이동중이면 walk 스프라이트, 아니면 기존 idle+bob/sway. 순수 `poseFor`만 단위 테스트(ui.Image 불필요, 제네릭).

- [ ] **Step 1: 실패 테스트 작성** — `test/battle/pose_select_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/pose_select.dart';

void main() {
  test('이동중 + walk 있으면 walk', () {
    expect(poseFor<String>(moving: true, idle: 'i', walk: 'w'), 'w');
  });

  test('정지면 idle', () {
    expect(poseFor<String>(moving: false, idle: 'i', walk: 'w'), 'i');
  });

  test('walk 없으면 이동중이라도 idle', () {
    expect(poseFor<String>(moving: true, idle: 'i', walk: null), 'i');
  });

  test('idle·walk 모두 없으면 null', () {
    expect(poseFor<String>(moving: true, idle: null, walk: null), isNull);
  });
}
```

- [ ] **Step 2: 실패 확인** — `flutter test test/battle/pose_select_test.dart` → FAIL(모듈 없음).

- [ ] **Step 3: poseFor 구현** — `pose_select.dart` 생성:

```dart
/// 이동 상태 → 그릴 포즈 선택(순수). walk는 이동중 + 존재할 때만, 아니면 idle.
/// 렌더 전용(ui.Image 무관·제네릭). sim/결정성과 무관.
T? poseFor<T>({required bool moving, T? idle, T? walk}) =>
    (moving && walk != null) ? walk : idle;
```

- [ ] **Step 4: poseFor 통과 확인** — `flutter test test/battle/pose_select_test.dart` → PASS.

- [ ] **Step 5: battle_game 스왑 배선** — `battle_game.dart`:
  - 상단 import 추가: `import 'pose_select.dart';`
  - `_artCache` 아래에 walk 캐시 필드 추가:

```dart
  final Map<String, ui.Image> _walkCache = {}; // cardId→walk 스프라이트 1회 디코드
```

  - `onLoad`의 idle 디코드 루프 안(`_artCache[c.id] = frame.image;` 블록 뒤, 같은 `for` 루프 내)에 walk 디코드 추가:

```dart
      final wbytes = c.walkArtBytes;
      if (wbytes != null) {
        try {
          final wcodec = await ui.instantiateImageCodec(wbytes);
          final wframe = await wcodec.getNextFrame();
          _walkCache[c.id] = wframe.image;
        } catch (_) {
          // 손상 walk 1장이 전투 진입 막지 않게 — idle/아이콘 폴백
        }
      }
```

  - `onRemove`에서 walk 캐시도 dispose(`_artCache` dispose 뒤):

```dart
    for (final img in _walkCache.values) {
      img.dispose();
    }
    _walkCache.clear();
```

  - 유닛 렌더 분기(`else { // 유닛` 블록)에서 `moving`/`bob`/`sway` 계산 이후, 기존 `if (art != null) { ... _drawSpriteFullBody(canvas, art, rect); }` 블록을 walk 스왑으로 교체:

```dart
        final walkArt = card != null ? _walkCache[card.id] : null;
        final poseImg = poseFor<ui.Image>(moving: moving, idle: art, walk: walkArt);
        final showingWalk = poseImg != null && identical(poseImg, walkArt);
        if (poseImg != null) {
          final rect = FieldSpriteGeometry.spriteRect(ground, r,
              imgW: poseImg.width.toDouble(),
              imgH: poseImg.height.toDouble(),
              bob: bob,
              sway: showingWalk ? 0.0 : sway); // walk 포즈=이미 걷는 자세→sway 생략
          _drawSpriteFullBody(canvas, poseImg, rect);
        } else {
          // 폴백 아이콘(기존 그대로)
          final icon = card?.icon ?? Icons.shield;
          _drawIcon(
              canvas,
              icon,
              Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, r) - bob),
              r,
              Colors.white);
        }
```

- [ ] **Step 6: 렌더 회귀 확인** — `flutter test test/battle/` → 기존 battle 렌더/시뮬/골든/순수성 테스트 전부 PASS(walk 없으면 poseFor→idle이라 field-B 경로 불변). `flutter analyze` 경고 없음.

- [ ] **Step 7: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/pose_select.dart \
        apps/mobile/lib/features/battle/render/battle_game.dart \
        apps/mobile/test/battle/pose_select_test.dart
git commit -m "feat(walk): 전투 렌더 walk 스프라이트 스왑(순수 poseFor·_walkCache·이동중만·B 폴백)"
```

---

## 최종 검증 (전체 브랜치)

- [ ] 백엔드 전체: `cd apps/backend && DEBUG=false pytest -v` → 전부 PASS(DB 없으면 통합만 skip).
- [ ] 클라 전체: `cd apps/mobile && flutter test` → 전부 PASS. `flutter analyze` 클린.
- [ ] 레이어 게이트 회고: 각 레이어 커밋 시점에 이전 레이어 그린이었는지 커밋 로그로 확인.
- [ ] `git status`로 dev 파일(card_gen_service.dart·Podfile.lock·coverage·battle-phase1-spec.md·spike_multipose.py·spike_out)이 **여전히 미커밋**인지 확인(유출 없음).

---

## 구현 후 기기 검증(별도, 플랜 밖)

실기기 2콜 + walk end-to-end: 같은 물체 촬영 → idle 카드 즉시 → (백엔드 FAL_KEY 로드된 상태) 잠시 후 GET pose ready → 다음 전투에서 이동 시 walk 스프라이트. Kontext 지연 극변동이라 **첫 전투는 idle**, walk는 주로 다음 세션부터(설계 §7 기대관리). reset_db로 walk 컬럼 반영 필수.
