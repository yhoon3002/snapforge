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
    item = await repo.upsert(session, values=vals2, force=False)
    assert item.sprite_base64 == "first"


async def test_force_overwrites(session):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    vals["sprite_base64"] = "old"
    await repo.upsert(session, values=vals, force=False)
    vals2 = dict(vals)
    vals2["sprite_base64"] = "new"
    item = await repo.upsert(session, values=vals2, force=True)
    assert item.sprite_base64 == "new"


async def test_delete_and_bump(session):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    item = await repo.upsert(session, values=vals, force=False)
    await repo.bump_capture(session, item)
    assert (await repo.get_by_key(session, "banana")).capture_count == 2
    assert await repo.delete_by_key(session, "banana") is True
    assert await repo.get_by_key(session, "banana") is None


async def test_attack_type_roundtrip_and_null_default(session):
    vals = repo.card_to_values({**_CARD, "attackType": "ranged"}, key="k",
                               source_b64="s", degraded=False)
    item = await repo.upsert(session, values=vals, force=False)
    assert item.attack_type == "ranged"
    assert repo.item_to_card(item)["attackType"] == "ranged"
    # 구 캐시 시뮬: attack_type NULL → item_to_card가 melee로 정규화
    item.attack_type = None
    assert repo.item_to_card(item)["attackType"] == "melee"


async def test_force_preserves_capture_and_created_at(session):
    vals = repo.card_to_values(_CARD, key="banana", source_b64="s", degraded=False)
    item = await repo.upsert(session, values=vals, force=False)
    await repo.bump_capture(session, item)
    created = (await repo.get_by_key(session, "banana")).created_at
    vals2 = repo.card_to_values(_CARD, key="banana", source_b64="s2", degraded=True)
    await repo.upsert(session, values=vals2, force=True)
    got = await repo.get_by_key(session, "banana")
    assert got.capture_count == 2      # 보존
    assert got.created_at == created    # 보존
    assert got.degraded is True         # 갱신


async def test_typical_shape_temperament_roundtrip(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common",
            "typicalShape": "a tall cylindrical bottle body, a screw cap",
            "temperament": "dark"}
    vals = repo.card_to_values(card, key="k1", source_b64="s", degraded=False)
    assert vals["typical_shape"] == "a tall cylindrical bottle body, a screw cap"
    assert vals["temperament"] == "dark"
    assert "typical_shape" in repo._UPSERT_COLS and "temperament" in repo._UPSERT_COLS
    item = await repo.upsert(session, values=vals, force=False)
    back = repo.item_to_card(item)
    assert back["typicalShape"] == "a tall cylindrical bottle body, a screw cap"
    assert back["temperament"] == "dark"


async def test_temperament_coerce_default_when_missing(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common"}
    vals = repo.card_to_values(card, key="k2", source_b64="s", degraded=False)
    assert vals["temperament"] == "cool"   # DEFAULT_TEMPERAMENT
    assert vals["typical_shape"] is None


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


async def test_visual_features_roundtrip(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common",
            "visualFeatures": "yellow skin, brown speckles"}
    vals = repo.card_to_values(card, key="vf", source_b64="s", degraded=False)
    assert vals["visual_features"] == "yellow skin, brown speckles"
    assert "visual_features" in repo._UPSERT_COLS          # ⭐ _UPSERT_COLS 전수
    item = await repo.upsert(session, values=vals, force=False)
    assert repo.item_to_card(item)["visualFeatures"] == "yellow skin, brown speckles"


async def test_visual_features_empty_becomes_null(session):
    card = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common"}
    vals = repo.card_to_values(card, key="vf2", source_b64="s", degraded=False)
    assert vals["visual_features"] is None                 # 빈값 → NULL
    item = await repo.upsert(session, values=vals, force=False)
    assert repo.item_to_card(item)["visualFeatures"] == "" # NULL → ""
