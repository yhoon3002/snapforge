import json
from pathlib import Path

import pytest

from app.conversion.rulebook import compute_cost

# parents[3] = 리포 루트 (tests/ → backend/ → apps/ → repo root)
_FIXTURE = (Path(__file__).resolve().parents[3]
            / "docs" / "superpowers" / "balance_cost_parity.json")


def _vectors():
    return json.loads(_FIXTURE.read_text())


def test_fixture_present_and_sized():
    v = _vectors()
    assert len(v) == 12   # Dart 테스트와 동일 픽스처 — 동기 유지


@pytest.mark.parametrize("v", _vectors())
def test_compute_cost_parity(v):
    got = compute_cost(v["a"], v["h"], v["s"], v["sp"], v["effect"])
    assert got == v["cost"], f"{v['a']}/{v['h']}/{v['s']}/{v['sp']} {v['effect']}"


def test_half_up_not_bankers():
    # raw=6.5 → half-up 7 (banker's round()는 6 — 절대 쓰지 말 것)
    assert compute_cost(40, 20, 33, 5, "none") == 7
