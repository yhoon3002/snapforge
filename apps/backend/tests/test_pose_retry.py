from __future__ import annotations

from types import SimpleNamespace

import pytest
import pytest_asyncio
from fastapi.testclient import TestClient

from app.core.db import get_session
from app.main import app
from app.services import canonical_repo as repo

# 파일이 repo 레벨 async(DB) 테스트와 엔드포인트 sync(TestClient) 테스트를 섞으므로
# 모듈 전체 pytestmark 대신 async 테스트에만 개별 마킹(strict asyncio_mode 안전).

_CARD = {"name": "바나나", "element": "organic", "attack": 40, "health": 30,
         "speed": 20, "special": 10, "effect": "explode", "rarity": "epic"}


@pytest_asyncio.fixture
async def canonical_item(session):
    """conftest에 canonical_item 픽스처가 없어 test_pose_generation.py의 _seed 패턴을
    로컬 복제 — idle sprite 포함(retry 테스트 자체엔 불필요하나 실 데이터 형태 유지)."""
    vals = repo.card_to_values(_CARD, key="banana-retry", source_b64="s", degraded=False)
    vals["sprite_base64"] = "idle"
    await repo.upsert(session, values=vals, force=False)
    return await repo.get_by_key(session, "banana-retry")


# --- repo 레벨(postgres 통합) -------------------------------------------------


@pytest.mark.asyncio
async def test_failed_increments_retry(session, canonical_item):
    await repo.set_pose_result(session, canonical_item, "attack", None, "failed")
    await session.refresh(canonical_item)
    assert canonical_item.attack_retry_count == 1


@pytest.mark.asyncio
async def test_ready_resets_retry(session, canonical_item):
    await repo.set_pose_result(session, canonical_item, "attack", None, "failed")
    await repo.set_pose_result(session, canonical_item, "attack", "sprite", "ready")
    await session.refresh(canonical_item)
    assert canonical_item.attack_retry_count == 0


@pytest.mark.asyncio
async def test_reset_pose_clears(session, canonical_item):
    await repo.set_pose_result(session, canonical_item, "attack", None, "failed")
    await repo.reset_pose(session, canonical_item, "attack")
    await session.refresh(canonical_item)
    assert canonical_item.attack_retry_count == 0
    assert canonical_item.attack_status == "none"


# --- POST /pose/{key}/retry 엔드포인트(mocked repo/pose_pipeline, test_pose_router 패턴) ---


@pytest.fixture
def client():
    app.dependency_overrides[get_session] = lambda: None
    c = TestClient(app)
    yield c
    app.dependency_overrides.clear()


def test_retry_endpoint_resets_then_kicks(client, monkeypatch):
    import app.routers.cards as cards_mod

    calls = {"reset": False}

    async def fake_get(session, key):
        return SimpleNamespace(canonical_key=key, attack_status="failed",
                               attack_retry_count=3)

    async def fake_reset(session, item, kind):
        calls["reset"] = True
        item.attack_status = "none"
        item.attack_retry_count = 0

    async def fake_request(session, item, kind, bg, now):
        assert kind == "attack"
        assert calls["reset"] is True  # reset이 request_pose보다 먼저 호출됐는지
        return "pending"

    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    monkeypatch.setattr(cards_mod.repo, "reset_pose", fake_reset)
    monkeypatch.setattr(cards_mod.pose_pipeline, "request_pose", fake_request)

    r = client.post("/api/v1/cards/pose/banana/retry", params={"kind": "attack"})
    assert r.status_code == 200
    assert r.json()["attackStatus"] == "pending"
    assert calls["reset"] is True


def test_retry_endpoint_walk_default_kind(client, monkeypatch):
    import app.routers.cards as cards_mod

    async def fake_get(session, key):
        return SimpleNamespace(canonical_key=key, walk_status="failed", walk_retry_count=3)

    async def fake_reset(session, item, kind):
        assert kind == "walk"

    async def fake_request(session, item, kind, bg, now):
        assert kind == "walk"
        return "pending"

    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    monkeypatch.setattr(cards_mod.repo, "reset_pose", fake_reset)
    monkeypatch.setattr(cards_mod.pose_pipeline, "request_pose", fake_request)

    r = client.post("/api/v1/cards/pose/banana/retry")
    assert r.status_code == 200
    assert r.json()["walkStatus"] == "pending"


def test_retry_endpoint_404_when_missing(client, monkeypatch):
    import app.routers.cards as cards_mod

    async def fake_get(session, key):
        return None

    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.post("/api/v1/cards/pose/nope/retry")
    assert r.status_code == 404
