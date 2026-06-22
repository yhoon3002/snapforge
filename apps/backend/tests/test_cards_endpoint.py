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
                "description": "yellow banana",
                "card": {"name": "테스트", "element": "metal", "attack": 25,
                         "health": 25, "speed": 25, "special": 25,
                         "effect": "none", "rarity": "common"}}
    async def fake_art(session, data, recog, *, force=False):
        return {"card": {**recog, "spriteBase64": None}}
    monkeypatch.setattr(cards_mod, "recognize", fake_recognize)
    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    c = TestClient(app)
    yield c
    app.dependency_overrides.clear()


def test_recognize_miss(client):
    r = client.post("/api/v1/cards/recognize",
                    files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")})
    assert r.status_code == 200
    b = r.json()
    assert b["status"] == "miss" and b["canonicalKey"] == "banana"
    assert b["description"] == "yellow banana"
    assert b["card"]["spriteBase64"] is None


def test_recognize_retake(monkeypatch):
    async def fake_recognize(session, data, mt, *, force=False):
        return {"status": "retake", "card": None, "canonicalKey": "",
                "message": "물체가 잘 안 보여요"}
    monkeypatch.setattr(cards_mod, "recognize", fake_recognize)
    app.dependency_overrides[get_session] = lambda: None
    try:
        c = TestClient(app)
        r = c.post("/api/v1/cards/recognize",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")})
        assert r.status_code == 200
        b = r.json()
        assert b["status"] == "retake"
        assert b["card"] is None and b["message"]
    finally:
        app.dependency_overrides.clear()


def test_generate_art_placeholder_null_sprite(client):
    recog = {"name": "테스트", "element": "metal", "attack": 25, "health": 25,
             "speed": 25, "special": 25, "effect": "none", "rarity": "common",
             "canonicalKey": "banana", "description": "x"}
    r = client.post("/api/v1/cards/generate-art",
                    files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                    data={"recognition": json.dumps(recog)})
    assert r.status_code == 200 and r.json()["spriteBase64"] is None
