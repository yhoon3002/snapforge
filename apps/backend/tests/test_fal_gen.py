import pytest

from app.integrations.fal_gen import DEFAULT_TMPL, MODELS, TEMPLATES, WALK_INSTR, _build_args, _safe, _walk_args, build_creature_prompt


@pytest.mark.parametrize("model", ["sdxl", "flux"])
@pytest.mark.parametrize("tmpl", ["body", "themed"])
def test_creature_prompt_all_combos_inject_object_no_braces(model, tmpl):
    p = build_creature_prompt("coffee_mug", "white ceramic mug", model=model, tmpl=tmpl)
    assert "coffee mug" in p            # 언더스코어→공백
    assert "{" not in p and "}" not in p


def test_body_template_phrasing():
    p = build_creature_prompt("banana", "yellow banana", model="sdxl", tmpl="body")
    assert "its body is made of" in p


def test_themed_template_phrasing():
    # S3 스타일 전환(2026-07-07, 의도된 무회귀 갱신):
    # "monster themed after X" → "the X itself brought to life, retaining silhouette".
    # 크리처-테마 → 물체-정체성. 스칼라 전투력·예산·타입상성 무관.
    p = build_creature_prompt("banana", "yellow banana", model="sdxl", tmpl="themed")
    assert "brought to life" in p
    assert "silhouette" in p
    assert "themed after" not in p


def test_flux_body_appends_positive_guard():
    # body(크리처-바디 스타일)는 flux에서 POSITIVE_GUARD 부착 유지.
    p = build_creature_prompt("banana", "yellow banana", model="flux", tmpl="body")
    assert "not a lifeless plain inanimate object" in p


def test_flux_themed_omits_positive_guard():
    # S3 전환(방식 b, 사용자 승인): themed(S3)는 flux에서도 guard 생략 — spike 조건(가드
    # 없음)과 일치. "living creature character" 가드가 물체-실루엣 보존을 희석하지 않도록.
    p = build_creature_prompt("banana", "yellow banana", model="flux", tmpl="themed")
    assert "not a lifeless plain inanimate object" not in p


def test_sdxl_has_no_positive_guard():
    p = build_creature_prompt("banana", "yellow banana", model="sdxl", tmpl="body")
    assert "not a lifeless plain inanimate object" not in p


def test_flux_no_desc_has_no_empty_parens():
    p = build_creature_prompt("banana", "", model="flux", tmpl="themed")
    assert "()" not in p


def test_monster_template_injects_object_geometry_temperament():
    p = build_creature_prompt("sports_drink", "a sports drink",
                              model="flux", tmpl="monster",
                              geometry="a tall cylindrical bottle with a screw cap",
                              temperament="dark")
    assert "sports drink" in p
    assert "a tall cylindrical bottle with a screw cap" in p    # 지오메트리 주입
    assert "dark-type" in p                                     # dark 레지스터 문구
    assert "{" not in p and "}" not in p


def test_monster_no_geometry_fallback_no_empty_parens():
    p = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                              geometry="", temperament="good")
    assert "banana" in p
    assert "()" not in p          # 지오메트리 없으면 빈 괄호 금지
    assert "starter Pokemon" in p # good 레지스터


def test_monster_temperament_defaults_when_none():
    p = build_creature_prompt("mug", "", model="flux", tmpl="monster",
                              geometry="", temperament=None)
    # None → DEFAULT_TEMPERAMENT("cool") 레지스터
    assert "cool" in p.lower()


def test_registry_keys_include_monster():
    assert set(TEMPLATES) == {"body", "themed", "monster"}


def test_default_tmpl_is_monster():
    from app.integrations import fal_gen
    assert fal_gen.DEFAULT_TMPL == "monster"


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


def test_build_args_sdxl_has_negative_no_guidance_when_none():
    a = _build_args("banana", "yellow banana", seed=0, model="sdxl", tmpl="body",
                    guidance=None)
    assert a["negative_prompt"]                  # sdxl은 negative 사용
    assert a["num_inference_steps"] == 30
    assert "guidance_scale" not in a             # None → 미전달(무회귀)
    assert a["seed"] == 0
    assert a["prompt"]
    assert a["image_size"] == "square_hd"


def test_build_args_flux_no_negative_steps28():
    a = _build_args("banana", "yellow banana", seed=1, model="flux", tmpl="body",
                    guidance=None)
    assert "negative_prompt" not in a            # Flux는 negative 미전달
    assert a["num_inference_steps"] == 28
    assert "guidance_scale" not in a


@pytest.mark.parametrize("model", ["flux", "sdxl"])
def test_build_args_guidance_passed_through(model):
    # guidance는 supports_negative와 무관하게 전달돼야 함(양 모델 확인).
    a = _build_args("banana", "yellow banana", seed=0, model=model, tmpl="themed",
                    guidance=5.0)
    assert a["guidance_scale"] == 5.0


def test_walk_args_kontext_params():
    a = _walk_args("https://x/idle.png", seed=3)
    assert a["image_url"] == "https://x/idle.png"
    assert a["prompt"] == WALK_INSTR
    assert a["num_inference_steps"] == 28
    assert a["guidance_scale"] == 2.5
    assert a["seed"] == 3


def test_walk_instr_mentions_identity_and_walking():
    # S3 전환(2026-07-07): 크리처-어휘 → object-어휘. "the object walking on its small
    # limbs" + 생물화 금지 가드(spike에서 포즈 생물반전 억제 검증). 의도된 갱신.
    assert "identical" in WALK_INSTR
    assert "walking" in WALK_INSTR
    assert "object silhouette" in WALK_INSTR
    assert "small limbs" in WALK_INSTR
    assert "biological" in WALK_INSTR


def test_monster_neutral_negation_free():
    from app.integrations.fal_gen import build_creature_prompt
    p = build_creature_prompt("hammer", "", model="flux", tmpl="monster",
                              geometry="the handle is the body", temperament="good")
    assert "its whole body is formed from a hammer: the handle is the body" in p
    assert "gory horror demon" not in p          # negation 제거
    assert "excessive gore or flames" not in p   # flames-backfire 절 제거
    assert "dominating the entire silhouette" not in p  # 전략 절 제거


def test_monster_features_injected_after_geometry():
    p = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                              geometry="a curved body", temperament="good",
                              features="yellow skin, brown speckles")
    assert "its surface is yellow skin, brown speckles" in p
    # 위치 = geometry 직후, "one unified" 앞
    assert "a curved body; its surface is yellow skin, brown speckles; one unified" in p
    assert "{" not in p and "}" not in p


def test_monster_features_none_byte_identical():
    base = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                                 geometry="a curved body", temperament="good")
    none = build_creature_prompt("banana", "", model="flux", tmpl="monster",
                                 geometry="a curved body", temperament="good",
                                 features=None)
    assert base == none                              # 기본=None
    assert "surface" not in base                     # 절 미주입(현행 byte-identical)
    assert "a curved body; one unified" in base
