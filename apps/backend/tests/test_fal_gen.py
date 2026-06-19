from app.integrations.fal_gen import build_prompt


def test_build_prompt_injects_object_prompt_friendly():
    p = build_prompt("coffee_mug")
    assert "coffee mug" in p          # 언더스코어→공백
    assert "creature" not in p        # 별도 캐릭터 유발 단어 금지
    assert "character" not in p


def test_build_prompt_generic_when_empty_or_none():
    assert "object" in build_prompt("")
    assert "object" in build_prompt(None)
    assert "object" in build_prompt("   ")
