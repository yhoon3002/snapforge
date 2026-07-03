"""Claude 드래프트 카드 → 검증/정규화(예산 불변). 순수·결정적."""
import math

from app.models.canonical_item import ATTACK_MELEE, ATTACK_RANGED

_ELEMENTS = {"metal", "organic", "liquid", "electronic", "mineral"}
_EFFECTS = {"explode", "healAura", "shield", "none"}
_MIN_AXIS = 10
_MAX_AXIS = 70
_TOTAL = 100
_NONE_PREMIUM = 8  # effect=none 보너스: special=_MIN_AXIS(10) 고정, 전투 3축 합=(_TOTAL-_MIN_AXIS)+_NONE_PREMIUM=98, 총 108
_RARITIES = {"common", "rare", "epic", "legendary"}
_ATTACK_TYPES = {ATTACK_MELEE, ATTACK_RANGED}  # 전투 사거리 확장 v1(병종). 스탯/예산과 무관.


def _coerce_axis(x) -> float:
    """축 값을 안전한 유한 float로. Infinity/NaN/비숫자(None·문자열) → 0.0."""
    try:
        f = float(x)
    except (TypeError, ValueError):
        return 0.0
    return f if math.isfinite(f) and f > 0 else 0.0


def _axes_to_n(raw: list, total: int, n: int) -> list:
    """n축 → 합=total·각 [_MIN_AXIS,_MAX_AXIS] 정수. 제약 반올림(재분배+잔차, 결정적, 수렴).
    feasible: _MIN_AXIS*n <= total <= _MAX_AXIS*n → 해 항상 존재.
    n=4, total=100: 40 <= 100 <= 280 ✓
    n=3, total=98:  30 <=  98 <= 210 ✓"""
    vals = [_coerce_axis(v) for v in raw]  # 비유한(Infinity/NaN)·비숫자 방어
    s = sum(vals)
    if s <= 0:
        vals = [1.0] * n  # 전부 0 → 균등 비율로 처리(정수 잔차 루프 통과)
        s = float(n)
    # 1) 합 total 비례
    f = [v * total / s for v in vals]
    # 2) [min,max] 클램프 후 남는/모자란 양을 *여유 있는 축*에 재분배(합 total 유지, 반복 수렴)
    f = [min(max(x, _MIN_AXIS), _MAX_AXIS) for x in f]
    for _ in range(64):  # n축이라 수 회 내 수렴; guard
        resid = total - sum(f)
        if abs(resid) < 1e-9:
            break
        room = [i for i in range(n)
                if (resid > 0 and f[i] < _MAX_AXIS)
                or (resid < 0 and f[i] > _MIN_AXIS)]
        if not room:
            break
        share = resid / len(room)
        for i in room:
            f[i] = min(max(f[i] + share, _MIN_AXIS), _MAX_AXIS)
    # 3) 정수화: floor 후 ±1 잔차를 *소수부 큰 축*부터(경계 존중) 배분 → 합 정확히 total
    out = [min(max(int(x), _MIN_AXIS), _MAX_AXIS) for x in f]
    order = sorted(range(n), key=lambda i: f[i] - int(f[i]), reverse=True)
    k = 0
    while sum(out) != total and k < 1000:
        i = order[k % n]
        if sum(out) < total and out[i] < _MAX_AXIS:
            out[i] += 1
        elif sum(out) > total and out[i] > _MIN_AXIS:
            out[i] -= 1
        k += 1
    return out


def _axes_to_100(raw: list) -> list:
    """하위 호환 래퍼: 4축·합 100 (기존 호출처·테스트 무수정)."""
    return _axes_to_n(raw, _TOTAL, 4)


def normalize_card(draft: dict) -> dict:
    effect = draft.get("effect")
    if effect not in _EFFECTS:
        effect = "none"

    if effect == "none":
        # special은 _MIN_AXIS(10) 고정, 전투 3축에 98(=_TOTAL+_NONE_PREMIUM-_MIN_AXIS) 분배
        combat_total = _TOTAL + _NONE_PREMIUM - _MIN_AXIS  # 98
        a, h, s = _axes_to_n(
            [draft.get("attack", 0), draft.get("health", 0), draft.get("speed", 0)],
            total=combat_total, n=3,
        )
        sp = _MIN_AXIS
    else:
        a, h, s, sp = _axes_to_n([
            draft.get("attack", 0), draft.get("health", 0),
            draft.get("speed", 0), draft.get("special", 0),
        ], total=_TOTAL, n=4)

    element = draft.get("element")
    if element not in _ELEMENTS:
        element = "metal"
    name = str(draft.get("name") or "수수께끼 물체")[:40]
    rarity = draft.get("rarity")
    if rarity not in _RARITIES:
        rarity = "common"
    # rarity는 코스메틱(전투·스탯·코스트 무관). deck_cost는 스탯 파생(costFromStats/compute_cost).
    attack_type = draft.get("attackType")
    if attack_type not in _ATTACK_TYPES:
        attack_type = ATTACK_MELEE  # 누락/이상값 → 기본 근접(병종은 스탯/예산과 무관·가산 축)
    return {
        "name": name, "element": element,
        "attack": a, "health": h, "speed": s, "special": sp,
        "effect": effect, "rarity": rarity,
        "attackType": attack_type,
    }
