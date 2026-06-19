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
