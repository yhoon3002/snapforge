from app.integrations.fal_gen import build_creature_prompt, _safe


def test_creature_prompt_injects_object_and_description():
    p = build_creature_prompt("coffee_mug", "white ceramic mug")
    assert "coffee mug" in p          # 언더스코어→공백
    assert "white ceramic mug" in p   # description 주입
    assert "creature" in p            # creature-ness 앵커


def test_creature_prompt_no_description_has_no_empty_parens():
    p = build_creature_prompt("banana", "")
    assert "banana" in p
    assert "()" not in p              # 빈 괄호 금지(NO_DESC 템플릿)


def test_creature_prompt_generic_when_no_key():
    assert "object" in build_creature_prompt("", "shiny thing")


def test_safe_strips_braces_control_and_caps_length():
    assert "{" not in _safe("a{x}b") and "}" not in _safe("a{x}b")
    assert "\n" not in _safe("line1\nline2")
    assert len(_safe("x" * 500)) <= 200
