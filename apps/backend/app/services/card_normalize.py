"""Claude 드래프트 카드 → 검증/정규화(예산 불변). 순수·결정적."""
import math

_ELEMENTS = {"metal", "organic", "liquid", "electronic", "mineral"}
_EFFECTS = {"explode", "healAura", "shield", "none"}
_MIN_AXIS = 10
_MAX_AXIS = 70
_TOTAL = 100
_EFFECT_RARITY = {"none": "common", "shield": "rare",
                  "healAura": "rare", "explode": "epic"}


def _coerce_axis(x) -> float:
    """축 값을 안전한 유한 float로. Infinity/NaN/비숫자(None·문자열) → 0.0."""
    try:
        f = float(x)
    except (TypeError, ValueError):
        return 0.0
    return f if math.isfinite(f) and f > 0 else 0.0


def _axes_to_100(raw: list) -> list:
    """4축 → 합=_TOTAL·각 [_MIN_AXIS,_MAX_AXIS] 정수. 제약 반올림(재분배+잔차, 결정적, 수렴).
    feasible: _MIN_AXIS*4(40) <= _TOTAL(100) <= _MAX_AXIS*4(280) → 해 항상 존재."""
    vals = [_coerce_axis(v) for v in raw]  # 비유한(Infinity/NaN)·비숫자 방어
    total = sum(vals)
    if total <= 0:
        return [_TOTAL // 4] * 4  # 전부 0 → 균등(25)
    # 1) 합 _TOTAL 비례
    f = [v * _TOTAL / total for v in vals]
    # 2) [min,max] 클램프 후 남는/모자란 양을 *여유 있는 축*에 재분배(합 _TOTAL 유지, 반복 수렴)
    f = [min(max(x, _MIN_AXIS), _MAX_AXIS) for x in f]
    for _ in range(64):  # 4축이라 수 회 내 수렴; guard
        resid = _TOTAL - sum(f)
        if abs(resid) < 1e-9:
            break
        room = [i for i in range(4)
                if (resid > 0 and f[i] < _MAX_AXIS)
                or (resid < 0 and f[i] > _MIN_AXIS)]
        if not room:
            break
        share = resid / len(room)
        for i in room:
            f[i] = min(max(f[i] + share, _MIN_AXIS), _MAX_AXIS)
    # 3) 정수화: floor 후 ±1 잔차를 *소수부 큰 축*부터(경계 존중) 배분 → 합 정확히 _TOTAL
    out = [min(max(int(x), _MIN_AXIS), _MAX_AXIS) for x in f]
    order = sorted(range(4), key=lambda i: f[i] - int(f[i]), reverse=True)
    k = 0
    while sum(out) != _TOTAL and k < 1000:
        i = order[k % 4]
        if sum(out) < _TOTAL and out[i] < _MAX_AXIS:
            out[i] += 1
        elif sum(out) > _TOTAL and out[i] > _MIN_AXIS:
            out[i] -= 1
        k += 1
    return out


def normalize_card(draft: dict) -> dict:
    a, h, s, sp = _axes_to_100([
        draft.get("attack", 0), draft.get("health", 0),
        draft.get("speed", 0), draft.get("special", 0),
    ])
    element = draft.get("element")
    if element not in _ELEMENTS:
        element = "metal"
    effect = draft.get("effect")
    if effect not in _EFFECTS:
        effect = "none"
    name = str(draft.get("name") or "수수께끼 물체")[:40]
    return {
        "name": name, "element": element,
        "attack": a, "health": h, "speed": s, "special": sp,
        "effect": effect, "rarity": _EFFECT_RARITY[effect],
    }
