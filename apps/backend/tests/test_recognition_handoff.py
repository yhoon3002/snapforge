"""전투 사거리 확장 v1 — MISS→generate-art 핸드오프에서 attackType 보존 회귀 테스트.

card_pipeline._recog_from_card(_RECOG_KEYS)와 schemas.card.RecognitionInput이
attackType을 누락하면, 신규 발견된 ranged 오브젝트가 melee로 캐시되는 갭이 생긴다.
"""
import pytest

from app.schemas.card import RecognitionInput
from app.services import canonical_repo as repo
from app.services import card_pipeline as cp

_CARD = {"name": "활", "element": "organic", "attack": 40, "health": 30,
         "speed": 20, "special": 10, "effect": "none", "rarity": "epic",
         "attackType": "ranged"}

_RECOG_PAYLOAD = {"name": "활", "element": "organic", "attack": 40, "health": 30,
                  "speed": 20, "special": 10, "effect": "none", "rarity": "epic",
                  "canonicalKey": "bow", "description": "a bow",
                  "attackType": "ranged"}


def test_recog_from_card_carries_attack_type():
    """recognize()가 클라이언트로 내보내는 핸드오프 dict에 attackType 포함."""
    out = cp._recog_from_card(_CARD)
    assert out["attackType"] == "ranged"


def test_recognition_input_preserves_attack_type():
    parsed = RecognitionInput(**_RECOG_PAYLOAD)
    assert parsed.attackType == "ranged"


def test_recognition_input_defaults_melee_when_omitted():
    payload = {k: v for k, v in _RECOG_PAYLOAD.items() if k != "attackType"}
    parsed = RecognitionInput(**payload)
    assert parsed.attackType == "melee"


def test_recognition_input_dict_feeds_card_to_values_ranged():
    """generate_art의 card = dict(recognition) → card_to_values 경로가 ranged를 보존."""
    recog = RecognitionInput(**_RECOG_PAYLOAD).model_dump()
    card = dict(recog)  # generate_art과 동일 지점
    vals = repo.card_to_values(card, key="bow", source_b64="s", degraded=False)
    assert vals["attack_type"] == "ranged"


@pytest.mark.asyncio
async def test_recognize_extracts_typical_shape_and_temperament(monkeypatch):
    """recognize()가 draft의 typicalShape/temperament를 핸드오프 dict로 실어 나른다."""
    from tests.test_card_pipeline_cache import _patch

    claude_draft = {**_CARD, "canonical_key": "bow", "description": "a bow",
                    "typicalShape": "a tall cylindrical bottle body",
                    "temperament": "dark"}
    _patch(monkeypatch, claude=claude_draft)

    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["typicalShape"] == "a tall cylindrical bottle body"
    assert out["temperament"] == "dark"


@pytest.mark.asyncio
async def test_recognize_temperament_defaults_when_missing(monkeypatch):
    """draft에 typicalShape/temperament가 없으면 안전 기본값(description 선례)."""
    from tests.test_card_pipeline_cache import _patch

    claude_draft = {**_CARD, "canonical_key": "bow", "description": "a bow"}
    _patch(monkeypatch, claude=claude_draft)

    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["temperament"] == "cool"
    assert out["typicalShape"] == ""


@pytest.mark.asyncio
async def test_full_miss_to_generate_art_preserves_ranged(monkeypatch):
    """recognize(MISS) → 클라 RecognitionInput 왕복 → generate_art 전체 경로."""
    from tests.test_card_pipeline_cache import _patch
    from tests.test_sprite_validate import _varied_rgba

    claude_draft = {**_CARD, "canonical_key": "bow", "description": "a bow"}
    repo_fake = _patch(monkeypatch, claude=claude_draft,
                       gen=_varied_rgba(0.5), rembg=_varied_rgba(0.4))

    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "miss"
    assert out["card"]["attackType"] == "ranged"  # 핸드오프 dict 자체

    recog_input = RecognitionInput(
        **out["card"], canonicalKey=out["canonicalKey"],
        description=out["description"]).model_dump()
    await cp.generate_art(None, b"p", recog_input)

    assert repo_fake.upserted[-1]["attack_type"] == "ranged"


def test_coerce_visual_features_list_str_and_cap():
    from app.services.card_pipeline import _coerce_visual_features
    assert _coerce_visual_features(["a", "b", "c", "d", "e"]) == "a, b, c, d"   # ≤4 절단
    assert _coerce_visual_features("red, blue") == "red, blue"                  # str 통과
    assert _coerce_visual_features(None) == ""
    assert _coerce_visual_features("") == ""


@pytest.mark.asyncio
async def test_recognize_extracts_visual_features(monkeypatch):
    from tests.test_card_pipeline_cache import _patch
    draft = {**_CARD, "canonical_key": "bow", "description": "a bow",
             "visualFeatures": "brown wood, curved limbs, taut string"}
    _patch(monkeypatch, claude=draft)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["visualFeatures"] == "brown wood, curved limbs, taut string"


@pytest.mark.asyncio
async def test_recognize_visual_features_defaults_empty(monkeypatch):
    from tests.test_card_pipeline_cache import _patch
    draft = {**_CARD, "canonical_key": "bow", "description": "a bow"}
    _patch(monkeypatch, claude=draft)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["visualFeatures"] == ""


def test_recognition_input_dict_feeds_card_to_values_visual_features():
    payload = {**_RECOG_PAYLOAD, "visualFeatures": "orange surface, black seam lines"}
    recog = RecognitionInput(**payload).model_dump()
    vals = repo.card_to_values(dict(recog), key="ball", source_b64="s", degraded=False)
    assert vals["visual_features"] == "orange surface, black seam lines"
