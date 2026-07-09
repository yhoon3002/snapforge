from app.integrations.claude_card import parse_draft, FALLBACK_DRAFT


def test_plain_json():
    d = parse_draft('{"name":"머그","element":"mineral","attack":40,'
                    '"health":30,"speed":20,"special":10,"effect":"shield"}')
    assert d["name"] == "머그" and d["effect"] == "shield"


def test_code_fence_stripped():
    d = parse_draft('```json\n{"name":"펜스","element":"metal","attack":25,'
                    '"health":25,"speed":25,"special":25,"effect":"none"}\n```')
    assert d["name"] == "펜스"


def test_garbage_falls_back():
    assert parse_draft("죄송하지만 JSON이 아닙니다") == FALLBACK_DRAFT


def test_empty_falls_back():
    assert parse_draft("") == FALLBACK_DRAFT


def test_parse_draft_passes_through_new_fields():
    d = parse_draft('{"typicalShape":"x","temperament":"good","name":"n"}')
    assert d["typicalShape"] == "x" and d["temperament"] == "good"


def test_fallback_has_geometry_style():
    from app.integrations.claude_card import FALLBACK_DRAFT
    assert FALLBACK_DRAFT["geometryStyle"] == ""
