import json
from pathlib import Path

import pytest

from app.conversion.rulebook import (
    BAND, BUMP, CV_MIN, compute_cost, cv_of, cv_target,
)

# parents[3] = 리포 루트 (tests/ → backend/ → apps/ → repo root)
_FIXTURE = (Path(__file__).resolve().parents[3]
            / "docs" / "superpowers" / "balance_cost_parity.json")


def _vectors():
    return json.loads(_FIXTURE.read_text())


def test_fixture_present_and_sized():
    assert len(_vectors()) == 12   # Dart 테스트와 동일 픽스처 — 동기 유지


@pytest.mark.parametrize("v", _vectors())
def test_compute_cost_parity(v):
    got = compute_cost(v["a"], v["h"], v["s"], v["sp"], v["effect"])
    assert got == v["cost"], f"{v['a']}/{v['h']}/{v['s']}/{v['sp']} {v['effect']}"


def test_half_up_not_bankers():
    # cv=15+15+11.5+1=42.5 → raw=2.5 → half-up 3 (banker's round()는 2 — 금지)
    assert compute_cost(15, 15, 23, 5, "none") == 3


def test_cv_target_bump_base_tier():
    # ⭐ bump 함정 회귀: explode/shield의 cv_target은 기저 티어(c-1-bump) 기준.
    # c 기준(20+15*(c-1))으로 잡으면 costFromStats 재계산이 c+1을 돌려줌.
    assert cv_target(4, "explode") == 50.0   # 20 + 15*(4-1-1)
    assert cv_target(4, "none") == 65.0      # 20 + 15*(4-1)
    assert cv_target(1, "none") == 20.0
    assert cv_target(9, "shield") == 125.0


def test_cost_clamped_1_to_9():
    assert compute_cost(5, 5, 5, 5, "none") == 1     # cv=13.5 < CV_MIN → clamp
    assert compute_cost(95, 95, 95, 95, "none") == 9  # cv 초과 → clamp


def test_constants_exported():
    assert (CV_MIN, BAND) == (20.0, 15.0)
    assert BUMP == {"explode": 1, "shield": 1, "healAura": 0, "none": 0}
    assert cv_of(10, 10, 10, 10, "none") == 27.0   # 10+10+5+2
    assert cv_of(10, 10, 10, 10, "shield") == 29.0  # w_sp 0.4
