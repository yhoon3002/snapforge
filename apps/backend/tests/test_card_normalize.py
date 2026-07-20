"""⭐ 파리티 by construction 전수 검증(B의 성립 조건).
스펙 명시 1: 전 코스트×전 효과×경계(정수화 잔차·축 캡 오버플로·라운딩 경계 스윕)."""
import itertools

from app.conversion.rulebook import compute_cost, cv_of, cv_target
from app.services.card_normalize import normalize_card

_EFFECTS = ("none", "healAura", "explode", "shield")


def _norm(a, h, s, sp, effect):
    return normalize_card({"name": "x", "element": "metal", "effect": effect,
                           "attack": a, "health": h, "speed": s, "special": sp})


def _check_invariants(c):
    """모든 정규화 결과의 공통 불변식. 위반 시 AssertionError."""
    a, h, s, sp = c["attack"], c["health"], c["speed"], c["special"]
    for v in (a, h, s, sp):
        assert isinstance(v, int) and 5 <= v <= 95, c
    cost = compute_cost(a, h, s, sp, c["effect"])
    cv = cv_of(a, h, s, sp, c["effect"])
    assert abs(cv - cv_target(cost, c["effect"])) <= 0.5, \
        f"양자화 이탈: cv={cv} target={cv_target(cost, c['effect'])} {c}"
    if c["effect"] == "none":
        assert sp == 5, c   # none은 special=5 고정(+8 프리미엄 폐지)
    return cost


# ---------------------------------------------------------------------------
# ⭐ 1. 전 코스트 × 전 효과 도달 + 왕복(대표 shape)
# ---------------------------------------------------------------------------

def test_all_costs_reachable_per_effect_roundtrip():
    reached = {e: set() for e in _EFFECTS}
    # 대표 shape 4종(탱커/글라스/스피디/밸런스) × 총량 스케일 스윕
    shapes = [(10, 60, 15, 15), (55, 15, 20, 10), (15, 15, 60, 10), (25, 25, 25, 25)]
    for eff in _EFFECTS:
        for base in shapes:
            for scale in [x / 10 for x in range(4, 33, 2)]:  # T ≈ 40~320(클램프 경유)
                raw = [v * scale for v in base]
                c = _norm(*raw, eff)
                reached[eff].add(_check_invariants(c))
    assert reached["none"] == set(range(1, 10)), reached["none"]
    assert reached["healAura"] == set(range(1, 10)), reached["healAura"]
    # 즉발은 하한 2코(스펙 결정: bump +1, 1코 물량 불가)
    assert reached["explode"] == set(range(2, 10)), reached["explode"]
    assert reached["shield"] == set(range(2, 10)), reached["shield"]


# ---------------------------------------------------------------------------
# ⭐ 2. 라운딩 경계 그리드 스윕 — cv 보존 정수화가 경계에서 안 새는가
# ---------------------------------------------------------------------------

def test_boundary_grid_sweep():
    # 축 그리드(step 10) 전수 — T 클램프·축 캡·정수화 잔차 전부 경유
    grid = range(5, 96, 10)
    for eff in ("none", "explode"):
        for a, h, s, sp in itertools.product(grid, grid, grid, grid):
            _check_invariants(_norm(a, h, s, sp, eff))


def test_boundary_fine_sweep_attack_line():
    # attack 1단위 미세 스윕: cv_raw가 밴드 경계(±0.5)를 촘촘히 가로지름
    for eff in _EFFECTS:
        for a in range(5, 96):
            _check_invariants(_norm(a, 20, 20, 20, eff))


# ---------------------------------------------------------------------------
# ⭐ 3. 축 캡 오버플로 재분배 — 극단 탱커가 health 95 캡에 걸릴 때
# ---------------------------------------------------------------------------

def test_axis_cap_overflow_redistributes():
    c = _norm(5, 95, 5, 5, "none")     # 순수 탱커, 고코 분류 → 캡 경유
    cost = _check_invariants(c)
    assert cost >= 7 and c["health"] == 95


# ---------------------------------------------------------------------------
# ⭐ 4. bump 기저 티어(파리티 함정 회귀) — 픽스처 #8과 동일 벡터
# ---------------------------------------------------------------------------

def test_bump_card_quantizes_to_base_tier():
    c = _norm(30, 30, 22, 60, "explode")
    cost = _check_invariants(c)
    assert cost == 7
    cv = cv_of(c["attack"], c["health"], c["speed"], c["special"], "explode")
    assert abs(cv - 95.0) <= 0.5   # cv_target(7,explode)=20+15*(7-2)=95


# ---------------------------------------------------------------------------
# 방어: 비유한/비숫자/무효 필드(기존 동작 유지)
# ---------------------------------------------------------------------------

def test_nonfinite_and_invalid_inputs_safe():
    for bad in (float("nan"), float("inf"), None, "abc", -5):
        c = _norm(bad, 20, 20, 20, "none")
        _check_invariants(c)
    c = normalize_card({"name": "", "element": "wood", "effect": "laser",
                        "attack": 0, "health": 0, "speed": 0, "special": 0})
    assert c["element"] == "metal" and c["effect"] == "none"
    _check_invariants(c)


def test_metadata_passthrough_unchanged():
    c = normalize_card({"name": "이름", "element": "liquid", "effect": "shield",
                        "attack": 30, "health": 30, "speed": 20, "special": 20,
                        "rarity": "epic", "attackType": "ranged"})
    assert (c["element"], c["rarity"], c["attackType"]) == ("liquid", "epic", "ranged")
