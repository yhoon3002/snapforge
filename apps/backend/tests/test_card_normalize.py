from app.services.card_normalize import normalize_card


def test_sum_forced_to_100():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 999, "health": 1, "speed": 1, "special": 1,
                        "effect": "explode"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100


def test_axis_clamped_10_to_70():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 0, "speed": 0, "special": 0,
                        "effect": "none"})
    for k in ("attack", "health", "speed", "special"):
        assert 10 <= c[k] <= 70
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100


def test_two_axes_exceed_redistribute():
    # [1000,1000,1,1] → 작은 둘 min(10)로, 큰 둘은 재분배로 내려 합 100·경계 유지
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 1000, "speed": 1, "special": 1,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 100
    for v in vals:
        assert 10 <= v <= 70
    assert c["attack"] == c["health"]  # 대칭 입력 → 대칭 결과(결정적)


def test_min_raised_redistribute():
    # [1000,1000,1000,1] → 4번째 min(10)로 올리고 나머지서 차감, 합 100
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 1000, "speed": 1000, "special": 1,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 100
    assert c["special"] == 10  # min으로 올라감
    for v in vals:
        assert 10 <= v <= 70


def test_rounding_residual_exact_100():
    # 소수부 발생 입력 → 정수 잔차 보정으로 합 정확히 100
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 7, "health": 11, "speed": 13, "special": 17,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 100
    for v in vals:
        assert 10 <= v <= 70


def test_converges_and_valid_for_skewed_inputs():
    # 다양한 치우친 입력 → 항상 합 100·경계·무한루프 없음(수렴)
    cases = [[100, 0, 0, 0], [1, 2, 3, 4], [50, 50, 50, 50],
             [999, 999, 999, 999], [0, 0, 1, 99], [3, 3, 3, 91]]
    for raw in cases:
        c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                            "attack": raw[0], "health": raw[1],
                            "speed": raw[2], "special": raw[3]})
        vals = [c["attack"], c["health"], c["speed"], c["special"]]
        assert sum(vals) == 100, raw
        for v in vals:
            assert 10 <= v <= 70, raw


def test_non_finite_and_non_numeric_stats_safe():
    # Claude가 Infinity/NaN/문자열/None을 줘도 합100·경계 유효 카드(크래시·502 없음)
    for bad in (float("inf"), float("nan"), float("-inf"), "x", None):
        c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                            "attack": bad, "health": 30, "speed": 30, "special": 30})
        vals = [c["attack"], c["health"], c["speed"], c["special"]]
        assert sum(vals) == 100, bad
        for v in vals:
            assert 10 <= v <= 70, bad


def test_all_zero_defaults_even():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 0, "health": 0, "speed": 0, "special": 0,
                        "effect": "none"})
    assert [c["attack"], c["health"], c["speed"], c["special"]] == [25, 25, 25, 25]


def test_effect_out_of_pool_defaults_none():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "effect": "teleport"})
    assert c["effect"] == "none"


def test_rarity_from_effect_tier():
    base = {"name": "x", "element": "metal",
            "attack": 25, "health": 25, "speed": 25, "special": 25}
    assert normalize_card({**base, "effect": "none"})["rarity"] == "common"
    assert normalize_card({**base, "effect": "shield"})["rarity"] == "rare"
    assert normalize_card({**base, "effect": "healAura"})["rarity"] == "rare"
    assert normalize_card({**base, "effect": "explode"})["rarity"] == "epic"


def test_invalid_element_defaults_metal():
    c = normalize_card({"name": "x", "element": "plasma",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "effect": "none"})
    assert c["element"] == "metal"
