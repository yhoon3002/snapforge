"""Claude 드래프트 카드 → 검증/정규화(티어 양자화). 순수·결정적."""
import math

from app.conversion.rulebook import cost_from_cv, cv_of, cv_target
from app.models.canonical_item import ATTACK_MELEE, ATTACK_RANGED

_ELEMENTS = {"metal", "organic", "liquid", "electronic", "mineral"}
_EFFECTS = {"explode", "healAura", "shield", "none"}
_RARITIES = {"common", "rare", "epic", "legendary"}
_ATTACK_TYPES = {ATTACK_MELEE, ATTACK_RANGED}  # 전투 사거리 확장 v1(병종). 스탯/예산과 무관.

_MIN_AXIS = 5
_MAX_AXIS = 95
_T_MIN = 40
_T_MAX = 160
_NONE_SPECIAL = 5  # none은 special 고정(죽은 축 최소). +8 프리미엄 폐지 — 보상은 가격으로.


def _coerce_axis(x) -> float:
    """축 값을 안전한 유한 float로. Infinity/NaN/비숫자(None·문자열) → 0.0."""
    try:
        f = float(x)
    except (TypeError, ValueError):
        return 0.0
    return f if math.isfinite(f) and f > 0 else 0.0


def _weights(effect: str) -> list:
    return [1.0, 1.0, 0.5, 0.2 if effect == "none" else 0.4]


def _clamp(x: float) -> float:
    return min(max(x, float(_MIN_AXIS)), float(_MAX_AXIS))


def _nudge_to_cv(out: list, weights: list, cv_t: float, adjustable: list) -> None:
    """정수 축을 ±1 스텝으로 조정해 |cv - cv_t| <= 0.5. 결정적(우선순위 고정).
    스텝 크기 = 축 가중치(1.0/1.0/0.5). |diff|>=1이면 코스(가중치 1.0: a→h),
    아니면 파인(0.5: s). 전투 3축이 전부 캡이면(재스케일 잔여가 special로 몰린
    극단 케이스: 클램프가 combat을 min으로 되올려 잔차가 special 항에만 남음)
    special(0.4)을 최후 폴백 조정축으로 사용 — 전투축에 여유가 있으면 절대 안
    건드림(효과 세기 보존). 조정 가능 축이 하나도 없으면 중단(전수 테스트가 커버 증명)."""
    guard = 0
    while guard < 400:
        guard += 1
        cv = sum(w * x for w, x in zip(weights, out))
        diff = cv_t - cv
        if abs(diff) <= 0.5:
            return
        coarse = [i for i in adjustable if weights[i] == 1.0]
        fine = [i for i in adjustable if weights[i] == 0.5]
        extra = [i for i in adjustable if weights[i] not in (1.0, 0.5)]
        order = (coarse + fine) if abs(diff) >= 1.0 else (fine + coarse)
        order = order + extra  # special은 최후 폴백(전투 3축 전부 캡일 때만 도달)
        for i in order:
            if diff > 0 and out[i] < _MAX_AXIS:
                out[i] += 1
                break
            if diff < 0 and out[i] > _MIN_AXIS:
                out[i] -= 1
                break
        else:
            return  # 조정 불가(전 축 캡) — 전수 테스트가 미발생 증명


def _quantized_axes(draft: dict, effect: str) -> list:
    """raw 4축 → [정합 → 분류 → cv_target 양자화 → 정수화] (스펙 §양자화)."""
    raw = [_coerce_axis(draft.get(k, 0))
           for k in ("attack", "health", "speed", "special")]
    # 1) 축 클램프 [5,95]
    v = [_clamp(x) for x in raw]
    # none은 special을 정합 전에 바닥(5)으로 고정 — 죽은 축(보상은 가격으로).
    if effect == "none":
        v[3] = float(_NONE_SPECIAL)
    # 2) 합 T 비례 클램프 [40,160] — 카드 총 질량(none은 고정 special=5 포함) 1차 정합.
    #    none의 special은 상수라 *스케일* 대상에서만 제외(합엔 포함해야 저코 하한 도달,
    #    스케일 제외해야 고코 상한 도달 — 양끝 1~9 전부 열림). 재스케일 후 합은 자유.
    scale_idx = [0, 1, 2] if effect == "none" else [0, 1, 2, 3]
    t = sum(v)
    if t < _T_MIN or t > _T_MAX:
        f = (_T_MIN if t < _T_MIN else _T_MAX) / t
        for i in scale_idx:
            v[i] = _clamp(v[i] * f)
    w = _weights(effect)
    # 3) 분류(cost) → 양자화 목표
    cv_raw = sum(wi * x for wi, x in zip(w, v))
    cost = cost_from_cv(cv_raw, effect)
    cv_t = cv_target(cost, effect)
    # 4) 비례 재스케일(모양 보존). none은 special 고정, 전투 3축만 스케일.
    if effect == "none":
        sp_part = w[3] * v[3]
        combat = cv_raw - sp_part
        f = (cv_t - sp_part) / combat
        v = [_clamp(x * f) for x in v[:3]] + [v[3]]
    else:
        v = [_clamp(x * cv_t / cv_raw) for x in v]
    # 5) 정수화 + cv 잔차 보정(캡 오버플로 질량도 여기서 가중치 우선순위로 복원)
    out = [int(min(max(math.floor(x), _MIN_AXIS), _MAX_AXIS)) for x in v]
    if effect == "none":
        out[3] = _NONE_SPECIAL
    adjustable = [0, 1, 2] if effect == "none" else [0, 1, 2, 3]
    _nudge_to_cv(out, w, cv_t, adjustable)
    return out


def normalize_card(draft: dict) -> dict:
    effect = draft.get("effect")
    if effect not in _EFFECTS:
        effect = "none"
    a, h, s, sp = _quantized_axes(draft, effect)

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
        attack_type = ATTACK_MELEE
    return {
        "name": name, "element": element,
        "attack": a, "health": h, "speed": s, "special": sp,
        "effect": effect, "rarity": rarity,
        "attackType": attack_type,
    }
