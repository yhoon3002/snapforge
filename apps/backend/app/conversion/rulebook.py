"""결정적 코스트 룰북(티어형 B). Dart costFromStats 와 파리티.
반올림은 round-half-up(`math.floor(x+0.5)`) — Python 기본 round()는 banker's라 금지.
연산 순서·상수도 Dart와 동일(IEEE double 비트-동일). 파리티 픽스처:
docs/superpowers/balance_cost_parity.json (Dart·Python 양쪽 테스트가 로드).
card_normalize 가 분류(cost_from_cv)·양자화 목표(cv_target)에 사용.
스펙: docs/superpowers/specs/2026-07-20-cost-spectrum-tier-b-design.md"""
from __future__ import annotations

import math

CV_MIN, CV_MAX = 20.0, 140.0
BAND = 15.0  # 코스트 1칸당 cv 폭 = (CV_MAX-CV_MIN)/8
# 즉발(on-death/on-deploy) 효과 flat 가산. 효과풀 확장 시 card_normalize._EFFECTS 와 동기.
BUMP = {"explode": 1, "shield": 1, "healAura": 0, "none": 0}


def cv_of(attack: float, health: float, speed: float, special: float,
          effect: str) -> float:
    """전투가치 cv. 가중치 = 축별 포인트당 전투가치 가격표(스펙 레버 d: 유지)."""
    w_sp = 0.2 if effect == "none" else 0.4
    return attack + health + 0.5 * speed + w_sp * special


def cost_from_cv(cv: float, effect: str) -> int:
    raw = 1 + 8 * (cv - CV_MIN) / (CV_MAX - CV_MIN) + BUMP.get(effect, 0)
    return max(1, min(9, math.floor(raw + 0.5)))   # round-half-up, 파리티


def compute_cost(attack: int, health: int, speed: int, special: int,
                 effect: str) -> int:
    return cost_from_cv(cv_of(attack, health, speed, special, effect), effect)


def cv_target(cost: int, effect: str) -> float:
    """코스트별 양자화 목표 cv. ⚠ bump 카드는 기저 티어(cost-1-bump) 기준 —
    cost 기준으로 잡으면 compute_cost 재계산이 cost+1을 돌려주는 파리티 파괴."""
    return CV_MIN + BAND * (cost - 1 - BUMP.get(effect, 0))
