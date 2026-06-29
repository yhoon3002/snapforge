"""결정적 코스트 룰북(스탯 파생). Dart costFromStats 와 파리티.
반올림은 round-half-up(`math.floor(x+0.5)`) — Python 기본 round()는 banker's라 금지.
연산 순서·상수도 Dart와 동일(IEEE double 비트-동일). 파리티 픽스처:
docs/superpowers/balance_cost_parity.json (Dart·Python 양쪽 테스트가 로드).
프로덕션 호출자 없음 — Dart costFromStats의 파리티 앵커(+서버측 검증 여지)."""
from __future__ import annotations

import math

_CV_MIN, _CV_MAX = 39.0, 95.0
# 즉발(on-death/on-deploy) 효과 flat 가산. 효과풀 확장 시 card_normalize._EFFECTS 와 동기.
_BUMP = {"explode": 1, "shield": 1, "healAura": 0, "none": 0}


def compute_cost(attack: int, health: int, speed: int, special: int,
                 effect: str) -> int:
    w_sp = 0.2 if effect == "none" else 0.4
    cv = attack + health + 0.5 * speed + w_sp * special
    raw = 1 + 8 * (cv - _CV_MIN) / (_CV_MAX - _CV_MIN) + _BUMP.get(effect, 0)
    return max(1, min(9, math.floor(raw + 0.5)))   # round-half-up, 파리티
