import json

import pytest
from fastapi.testclient import TestClient

import app.routers.cards as cards_mod
from app.core.db import get_session
from app.main import app

_RECOG = {"name": "t", "element": "metal", "attack": 25, "health": 25, "speed": 25,
          "special": 25, "effect": "none", "rarity": "common",
          "canonicalKey": "banana", "description": "x"}


@pytest.fixture
def client(monkeypatch):
    async def fake_recognize(session, data, mt, *, force=False):
        return {"status": "miss", "canonicalKey": "banana",
                "description": "yellow banana",
                "card": {"name": "테스트", "element": "metal", "attack": 25,
                         "health": 25, "speed": 25, "special": 25,
                         "effect": "none", "rarity": "common"}}
    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}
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


def test_generate_art_forwards_query_params(monkeypatch):
    captured = {}

    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        captured.update(force=force, model=model, tmpl=tmpl, guidance=guidance)
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}

    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    recog = {**_RECOG}
    try:
        c = TestClient(app)
        r = c.post("/api/v1/cards/generate-art?model=flux&tmpl=themed&guidance=5&force=true",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                   data={"recognition": json.dumps(recog)})
        assert r.status_code == 200
        assert captured == {"force": True, "model": "flux", "tmpl": "themed",
                            "guidance": 5.0}
        # T4: X-Gen-Config가 temperament/geometry-유무 echo(디버깅)도 부착.
        assert r.headers["X-Gen-Config"] == (
            "model=flux;tmpl=themed;guidance=5.0;seed=0;temperament=cool;geometry=n"
            ";geometryStyle=n")
    finally:
        app.dependency_overrides.clear()


def test_generate_art_default_header(monkeypatch):
    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}

    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    recog = {**_RECOG}
    try:
        c = TestClient(app)
        r = c.post("/api/v1/cards/generate-art",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                   data={"recognition": json.dumps(recog)})
        assert r.status_code == 200
        # 기기 A/B 승자: 쿼리 없는 기본 호출은 flux/themed/3.5(monster 플립은 후속 단계).
        # T4: X-Gen-Config가 temperament/geometry-유무 echo(디버깅)도 부착.
        assert r.headers["X-Gen-Config"] == (
            "model=flux;tmpl=themed;guidance=3.5;seed=0;temperament=cool;geometry=n"
            ";geometryStyle=n")
    finally:
        app.dependency_overrides.clear()


@pytest.mark.parametrize("qs", ["model=foo", "tmpl=bar", "guidance=99", "guidance=0.5"])
def test_generate_art_invalid_params_400(monkeypatch, qs):
    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}

    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    recog = {**_RECOG}
    try:
        c = TestClient(app)
        r = c.post(f"/api/v1/cards/generate-art?{qs}",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                   data={"recognition": json.dumps(recog)})
        assert r.status_code == 400
    finally:
        app.dependency_overrides.clear()


@pytest.mark.parametrize("qs", ["guidance=1.0", "guidance=20.0"])
def test_generate_art_guidance_boundary_ok(monkeypatch, qs):
    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}

    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    try:
        c = TestClient(app)
        r = c.post(f"/api/v1/cards/generate-art?{qs}",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                   data={"recognition": json.dumps(_RECOG)})
        assert r.status_code == 200
    finally:
        app.dependency_overrides.clear()
