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


def _patch(monkeypatch, *, hit_key=None, claude=None, gen=b"", rembg=b""):
    repo = _FakeRepo(existing=hit_key)
    monkeypatch.setattr(cp, "repo", _RepoFacade(repo))
    monkeypatch.setattr(cp, "draft_card_from_photo",
                        _afn(claude or {**_RECOG, "canonical_key": "banana",
                                        "description": "yellow banana"}))
    monkeypatch.setattr(cp, "normalize_to_jpeg", lambda b: b"jpeg")
    monkeypatch.setattr(cp, "generate", _afn(gen))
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
        v = item.v
        if not isinstance(v, dict) or "canonical_name" not in v:
            return _RECOG
        return {"name": v["canonical_name"], "element": v["element_type"].value,
                "attack": v["base_attack"], "health": v["base_health"],
                "speed": v["base_speed"], "special": v["base_special"],
                "effect": v["effect_key"], "rarity": v["rarity"].value,
                "spriteBase64": v["sprite_base64"]}


async def test_recognize_miss_no_insert(monkeypatch):
    repo = _patch(monkeypatch)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "miss"
    assert out["canonicalKey"] == "banana"
    assert repo.upserted == []


async def test_recognize_hit_returns_cached(monkeypatch):
    repo = _patch(monkeypatch, hit_key="banana")
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "hit"
    assert out["canonicalKey"] == "banana"


async def test_recognize_force_skips_hit(monkeypatch):
    _patch(monkeypatch, hit_key="banana")
    out = await cp.recognize(None, b"p", "image/jpeg", force=True)
    assert out["status"] == "miss"  # force → HIT 스킵(캐시 무시)


async def test_recognize_retake_when_no_main_object(monkeypatch):
    import io
    from PIL import Image
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    im.load()[1, 1] = (10, 10, 10, 255)  # 1px 블롭 → cover ≈ 0.001 < 0.03
    b = io.BytesIO(); im.save(b, "PNG")

    called = {"claude": False}

    async def claude_spy(*a, **k):
        called["claude"] = True
        return {**_RECOG, "canonical_key": "banana"}

    repo = _patch(monkeypatch, rembg=b.getvalue())
    monkeypatch.setattr(cp, "draft_card_from_photo", claude_spy)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "retake"
    assert out["card"] is None and out["message"]
    assert called["claude"] is False   # Claude 호출 안 함(비용 절감)
    assert repo.upserted == []


async def test_generate_art_valid_caches_not_degraded(monkeypatch):
    from tests.test_sprite_validate import _varied_rgba
    repo = _patch(monkeypatch, gen=_varied_rgba(0.5), rembg=_varied_rgba(0.4))
    out = await cp.generate_art(None, b"p", {**_RECOG, "canonicalKey": "banana"})
    assert repo.upserted and repo.upserted[-1]["degraded"] is False
    assert out["card"]["spriteBase64"]


async def test_generate_art_rembg_not_removed_falls_to_degraded(monkeypatch):
    from PIL import Image
    import io
    def opaque(seed):
        im = Image.new("RGBA", (32, 32))
        px = im.load()
        for x in range(32):
            for y in range(32):
                px[x, y] = ((x*7+seed) % 256, (y*11) % 256, (x+y) % 256, 255)
        b = io.BytesIO(); im.save(b, "PNG"); return b.getvalue()
    repo = _patch(monkeypatch, gen=opaque(1), rembg=opaque(2))
    out = await cp.generate_art(None, b"p", {**_RECOG, "canonicalKey": "banana"})
    assert repo.upserted and repo.upserted[-1]["degraded"] is True
    assert out["card"]["spriteBase64"]


async def test_generate_rembg_failure_degrades_not_502(monkeypatch):
    # 생성 후 rembg가 raise해도 502 금지 → degraded(gen 불투명)로 폴백.
    from PIL import Image
    import io
    im = Image.new("RGBA", (32, 32))
    px = im.load()
    for x in range(32):
        for y in range(32):
            px[x, y] = ((x * 7) % 256, (y * 11) % 256, (x + y) % 256, 255)
    b = io.BytesIO(); im.save(b, "PNG")
    repo = _patch(monkeypatch, gen=b.getvalue())

    async def boom(*a, **k):
        raise RuntimeError("rembg down")
    monkeypatch.setattr(cp, "remove_background", boom)

    out = await cp.generate_art(None, b"p",
                                {**_RECOG, "canonicalKey": "banana", "description": "x"})
    assert out["card"]["spriteBase64"]                       # 502 아님, 카드 나옴
    assert repo.upserted and repo.upserted[-1]["degraded"] is True


async def test_recognize_empty_key_retakes(monkeypatch):
    # Claude가 canonical_key 못 줌 → retake (생성 안 감)
    repo = _patch(monkeypatch, claude={**_RECOG, "canonical_key": "", "description": "x"})
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "retake"
    assert out["card"] is None and out["canonicalKey"] == ""


async def test_recognize_miss_carries_description(monkeypatch):
    _patch(monkeypatch)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "miss"
    assert out["description"] == "yellow banana"


async def test_generate_placeholder_when_all_attempts_fail(monkeypatch):
    # generate가 매번 raise → placeholder(null, uncacheable)
    repo = _patch(monkeypatch)
    async def boom(*a, **k): raise RuntimeError("fal down")
    monkeypatch.setattr(cp, "generate", boom)
    out = await cp.generate_art(None, b"p", {**_RECOG, "canonicalKey": "banana",
                                             "description": "x"})
    assert out["card"]["spriteBase64"] is None
    assert repo.upserted == []   # uncacheable → 캐시 안 함


async def test_generate_art_forwards_model_tmpl_guidance(monkeypatch):
    _patch(monkeypatch)
    captured = {}

    async def fake_generate(key, desc, *, seed=0, model="sdxl", tmpl="body",
                            guidance=None, geometry=None, temperament=None):
        captured.update(model=model, tmpl=tmpl, guidance=guidance)
        return b"x"  # 무효 바이트(재시도해도 kwargs는 캡처됨)

    # _patch가 설정한 generate를 kwargs 캡처용으로 덮어씀.
    monkeypatch.setattr(cp, "generate", fake_generate)
    out = await cp.generate_art(None, b"p",
                                {**_RECOG, "canonicalKey": "banana", "description": "x"},
                                model="flux", tmpl="themed", guidance=5.0)
    assert captured == {"model": "flux", "tmpl": "themed", "guidance": 5.0}
    assert "seed" in out


async def test_generate_art_defaults_flux_monster(monkeypatch):
    # 기기 A/B 승자(1차) → R4 검증(2차): 쿼리 없는 기본 호출은 flux/monster/3.5로 가야 함.
    _patch(monkeypatch)
    captured = {}

    async def fake_generate(key, desc, *, seed=0, model="sdxl", tmpl="body",
                            guidance=None, geometry=None, temperament=None):
        captured.update(model=model, tmpl=tmpl, guidance=guidance)
        return b"x"

    # _patch가 설정한 generate를 kwargs 캡처용으로 덮어씀.
    monkeypatch.setattr(cp, "generate", fake_generate)
    out = await cp.generate_art(None, b"p",
                                {**_RECOG, "canonicalKey": "banana", "description": "x"})
    assert captured == {"model": "flux", "tmpl": "monster", "guidance": 3.5}
    assert "seed" in out   # 헤더용 seed 반환


async def test_generate_art_threads_geometry_temperament_to_generate(monkeypatch):
    # T4: recognition의 typicalShape/temperament가 generate()의 geometry/temperament로 전달.
    _patch(monkeypatch)
    captured = {}

    async def fake_generate(key, desc, *, seed=0, model="sdxl", tmpl="body",
                            guidance=None, geometry=None, temperament=None):
        captured.update(geometry=geometry, temperament=temperament)
        return b"x"

    monkeypatch.setattr(cp, "generate", fake_generate)
    recog = {**_RECOG, "canonicalKey": "banana", "description": "x",
             "typicalShape": "a tall cylindrical bottle with a screw cap",
             "temperament": "dark"}
    await cp.generate_art(None, b"p", recog)
    assert captured == {"geometry": "a tall cylindrical bottle with a screw cap",
                        "temperament": "dark"}


async def test_generate_art_no_typical_shape_forwards_none_geometry(monkeypatch):
    # typicalShape 없음(빈 문자열/누락) → geometry=None(빈 괄호 방어는 fal_gen 책임).
    _patch(monkeypatch)
    captured = {}

    async def fake_generate(key, desc, *, seed=0, model="sdxl", tmpl="body",
                            guidance=None, geometry=None, temperament=None):
        captured.update(geometry=geometry)
        return b"x"

    monkeypatch.setattr(cp, "generate", fake_generate)
    await cp.generate_art(None, b"p",
                          {**_RECOG, "canonicalKey": "banana", "description": "x"})
    assert captured == {"geometry": None}


async def test_generate_art_stores_typical_shape_temperament_roundtrip(monkeypatch):
    # 캐시 저장 왕복: generate_art가 만든 card가 그대로 repo.upsert에 실려야 함(T2 소비).
    from tests.test_sprite_validate import _varied_rgba
    repo = _patch(monkeypatch, gen=_varied_rgba(0.5), rembg=_varied_rgba(0.4))
    recog = {**_RECOG, "canonicalKey": "banana",
             "typicalShape": "a tall cylindrical bottle with a screw cap",
             "temperament": "dark"}
    await cp.generate_art(None, b"p", recog)
    vals = repo.upserted[-1]
    assert vals["typical_shape"] == "a tall cylindrical bottle with a screw cap"
    assert vals["temperament"] == "dark"
