from app.services.card_normalize import normalize_card


# ---------------------------------------------------------------------------
# effect 카드: 합 100 (변경 없음)
# ---------------------------------------------------------------------------

def test_sum_forced_to_100():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 999, "health": 1, "speed": 1, "special": 1,
                        "effect": "explode"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100


# ---------------------------------------------------------------------------
# none 카드: 합 108, special == _MIN_AXIS(10), 전투 3축 합 98
# ---------------------------------------------------------------------------

def test_none_card_gets_premium_108_special_min():
    c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                        "attack": 50, "health": 30, "speed": 20, "special": 40,
                        "rarity": "common"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 108
    assert c["special"] == 10   # _MIN_AXIS, 효과 없으니 바닥
    # 전투 3축은 [10,70] 클램프 + 합 98
    assert all(10 <= c[k] <= 70 for k in ("attack", "health", "speed"))
    assert c["attack"] + c["health"] + c["speed"] == 98


def test_effect_card_stays_100():
    c = normalize_card({"name": "x", "element": "metal", "effect": "explode",
                        "attack": 40, "health": 30, "speed": 20, "special": 10,
                        "rarity": "rare"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100


def test_axis_clamped_10_to_70_none():
    # none 카드: 특수=10 고정, 전투 3축 [10,70] 클램프, 합 108
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 0, "speed": 0, "special": 0,
                        "effect": "none"})
    assert c["special"] == 10
    for k in ("attack", "health", "speed"):
        assert 10 <= c[k] <= 70
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 108


def test_two_axes_exceed_redistribute():
    # [1000,1000,1,1] → none 카드 → special=10, 3축 재분배, 합 108, 경계 [10,70]
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 1000, "speed": 1, "special": 1,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 108
    for k in ("attack", "health", "speed"):
        assert 10 <= c[k] <= 70
    assert c["special"] == 10
    assert c["attack"] == c["health"]  # 대칭 입력 → 대칭 결과(결정적)


def test_effect_card_two_axes_clamped_redistributes():
    # n=4, total=100: attack 단독 극단 입력 → 70으로 클램프, 잉여는 나머지 3축으로 재분배
    # (n=4,total=100에서 두 축이 동시에 70이 되는 건 불가 — 140 > 100)
    c = normalize_card({"name": "x", "element": "metal", "effect": "explode",
                        "attack": 9999, "health": 1, "speed": 1, "special": 1})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100
    assert c["attack"] == 70  # 극단 입력 → 상한 클램프
    for k in ("attack", "health", "speed", "special"):
        assert 10 <= c[k] <= 70


def test_min_raised_redistribute():
    # [1000,1000,1000,1] → none 카드 → special=10, 3축 경계 내, 합 108
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 1000, "speed": 1000, "special": 1,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 108
    assert c["special"] == 10  # none → min 고정
    for k in ("attack", "health", "speed"):
        assert 10 <= c[k] <= 70


def test_rounding_residual_exact_108_none():
    # 소수부 발생 입력 → none 카드 정수 잔차 보정으로 합 정확히 108
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 7, "health": 11, "speed": 13, "special": 17,
                        "effect": "none"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 108
    assert c["special"] == 10
    for k in ("attack", "health", "speed"):
        assert 10 <= c[k] <= 70


def test_converges_and_valid_for_skewed_inputs():
    # none 카드: 다양한 치우친 입력 → 합 108·경계·무한루프 없음(수렴)
    # 주의: none 카드라 special 입력은 무시됨(재분배는 전투 3축만, special=10 고정)
    cases = [[100, 0, 0, 0], [1, 2, 3, 4], [50, 50, 50, 50],
             [999, 999, 999, 999], [0, 0, 1, 99], [3, 3, 3, 91]]
    for raw in cases:
        c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                            "attack": raw[0], "health": raw[1],
                            "speed": raw[2], "special": raw[3]})
        vals = [c["attack"], c["health"], c["speed"], c["special"]]
        assert sum(vals) == 108, raw
        assert c["special"] == 10, raw
        for k in ("attack", "health", "speed"):
            assert 10 <= c[k] <= 70, raw


def test_non_finite_and_non_numeric_stats_safe():
    # Claude가 Infinity/NaN/문자열/None을 줘도 none 카드 합108·경계 유효(크래시·502 없음)
    for bad in (float("inf"), float("nan"), float("-inf"), "x", None):
        c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                            "attack": bad, "health": 30, "speed": 30, "special": 30})
        vals = [c["attack"], c["health"], c["speed"], c["special"]]
        assert sum(vals) == 108, bad
        assert c["special"] == 10, bad
        for k in ("attack", "health", "speed"):
            assert 10 <= c[k] <= 70, bad


def test_all_zero_none_card_even_combat_axes():
    # none 카드 전부 0 → special=10, 전투 3축 균등(→ [33,33,32], 합 98; 잔차는 소수부 큰 축부터)
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 0, "health": 0, "speed": 0, "special": 0,
                        "effect": "none"})
    assert c["special"] == 10
    assert c["attack"] + c["health"] + c["speed"] == 98
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 108
    for k in ("attack", "health", "speed"):
        assert 10 <= c[k] <= 70


def test_effect_out_of_pool_defaults_none():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "effect": "teleport"})
    assert c["effect"] == "none"
    # unknown effect → none → 108
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 108
    assert c["special"] == 10


def test_rarity_from_claude_not_effect():
    # 효과(explode)와 무관하게 Claude 추정 rarity 채택
    c = normalize_card({"name": "x", "element": "metal", "effect": "explode",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "rarity": "legendary"})
    assert c["rarity"] == "legendary"
    assert c["effect"] == "explode"   # rarity 채택이 effect를 건드리지 않음


def test_rarity_invalid_or_missing_defaults_common():
    c1 = normalize_card({"name": "x", "element": "metal", "effect": "none",
                         "attack": 25, "health": 25, "speed": 25, "special": 25})
    assert c1["rarity"] == "common"           # 누락 → common
    c2 = normalize_card({"name": "x", "element": "metal", "effect": "none",
                         "attack": 25, "health": 25, "speed": 25, "special": 25,
                         "rarity": "bogus"})
    assert c2["rarity"] == "common"           # 유효하지 않음 → common


def test_invalid_element_defaults_metal():
    c = normalize_card({"name": "x", "element": "plasma",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "effect": "none"})
    assert c["element"] == "metal"


# ---------------------------------------------------------------------------
# attackType(병종): 통과·기본 melee·이상값 방어(스탯/예산 로직과 무관)
# ---------------------------------------------------------------------------

def test_normalize_attack_type_passthrough_and_default():
    base = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common",
            "description": ""}
    assert normalize_card({**base, "attackType": "ranged"})["attackType"] == "ranged"
    assert normalize_card(base)["attackType"] == "melee"           # 누락→melee
    assert normalize_card({**base, "attackType": "bogus"})["attackType"] == "melee"  # 이상값→melee
