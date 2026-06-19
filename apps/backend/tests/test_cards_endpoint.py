import pytest
from fastapi.testclient import TestClient

import app.routers.cards as cards_mod
from app.main import app


@pytest.fixture
def client(monkeypatch):
    async def fake_generate(photo_bytes, media_type):
        return {"name": "테스트", "element": "metal",
                "attack": 25, "health": 25, "speed": 25, "special": 25,
                "effect": "none", "rarity": "common", "spriteBase64": "QQ=="}
    monkeypatch.setattr(cards_mod, "generate_card", fake_generate)
    return TestClient(app)


def test_generate_endpoint_returns_card(client):
    resp = client.post("/api/v1/cards/generate-from-photo",
                       files={"photo": ("p.jpg", b"\xff\xd8fakejpeg", "image/jpeg")})
    assert resp.status_code == 200
    body = resp.json()
    assert body["attack"] + body["health"] + body["speed"] + body["special"] == 100
    assert body["spriteBase64"]


def test_empty_photo_400(client):
    resp = client.post("/api/v1/cards/generate-from-photo",
                       files={"photo": ("p.jpg", b"", "image/jpeg")})
    assert resp.status_code == 400


def test_upstream_failure_502_with_cause(monkeypatch):
    async def boom(photo_bytes, media_type):
        raise RuntimeError("claude down")
    monkeypatch.setattr(cards_mod, "generate_card", boom)
    resp = TestClient(app).post(
        "/api/v1/cards/generate-from-photo",
        files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")})
    assert resp.status_code == 502
    assert "claude down" in resp.json()["detail"]  # 원인이 본문에 보임
