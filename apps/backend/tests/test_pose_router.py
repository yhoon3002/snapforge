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
        return SimpleNamespace(walk_status="ready", walk_sprite_base64="B64",
                               walk_retry_count=None)
    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.get("/api/v1/cards/pose/banana")
    assert r.status_code == 200
    b = r.json()
    assert b["walkStatus"] == "ready" and b["walkSpriteBase64"] == "B64"
    assert b["walkRetryCount"] == 0


def test_get_pose_pending_no_sprite(client, monkeypatch):
    async def fake_get(session, key):
        return SimpleNamespace(walk_status="pending", walk_sprite_base64="X",
                               walk_retry_count=2)
    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.get("/api/v1/cards/pose/banana")
    assert r.json()["walkStatus"] == "pending"
    assert r.json()["walkSpriteBase64"] is None  # ready 아닐 땐 안 내려줌
    assert r.json()["walkRetryCount"] == 2


# --- attack 포즈(fast-follow, T3) --------------------------------------------


def test_generate_pose_attack_kicks(client, monkeypatch):
    async def fake_get(session, key):
        return SimpleNamespace(canonical_key=key)

    async def fake_request(session, item, kind, bg, now):
        assert kind == "attack"
        return "pending"

    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    monkeypatch.setattr(cards_mod.pose_pipeline, "request_pose", fake_request)
    r = client.post("/api/v1/cards/generate-pose",
                    json={"canonicalKey": "banana", "kind": "attack"})
    assert r.status_code == 200 and r.json()["attackStatus"] == "pending"


def test_get_pose_attack_ready_returns_sprite(client, monkeypatch):
    async def fake_get(session, key):
        return SimpleNamespace(attack_status="ready", attack_sprite_base64="B64",
                               attack_retry_count=None)
    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.get("/api/v1/cards/pose/banana", params={"kind": "attack"})
    assert r.status_code == 200
    b = r.json()
    assert b["attackStatus"] == "ready" and b["attackSpriteBase64"] == "B64"
    assert b["attackRetryCount"] == 0


def test_get_pose_attack_pending_no_sprite(client, monkeypatch):
    async def fake_get(session, key):
        return SimpleNamespace(attack_status="pending", attack_sprite_base64="X",
                               attack_retry_count=1)
    monkeypatch.setattr(cards_mod.repo, "get_by_key", fake_get)
    r = client.get("/api/v1/cards/pose/banana", params={"kind": "attack"})
    assert r.status_code == 200
    b = r.json()
    assert b["attackStatus"] == "pending"
    assert b["attackSpriteBase64"] is None  # ready 아닐 땐 안 내려줌
    assert b["attackRetryCount"] == 1
