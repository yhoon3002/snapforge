# 코스트 스펙트럼 티어형(B) + 2층 프롬프트 구현 계획 (카드 다양성 ①+②)

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 코스트 1~9 전 스펙트럼을 실현하는 티어형 산식(코스트별 cv 양자화) + 2층 스탯 프롬프트로 교체하고, 파리티를 by construction으로 증명한다.

**Architecture:** 백엔드 `rulebook`(분류기·cv_target) → `card_normalize`(정합→분류→양자화) → Dart `costFromStats`(동일 상수 재계산)의 3층. 스탯 합은 파생값이 되고, 같은 코스트·같은 효과군 = 같은 cv(±0.5). 프롬프트는 총량/분배 2층 지시(스파이크 v2 검증 완료).

**Tech Stack:** Python(FastAPI 백엔드, pytest), Dart(Flutter, flutter test), 공유 픽스처 JSON.

**스펙:** `docs/superpowers/specs/2026-07-20-cost-spectrum-tier-b-design.md`(①), `docs/superpowers/specs/2026-07-20-stat-prompt-two-layer-design.md`(②)

## Global Constraints

- 새 상수: 축 [5,95] 정수, raw 합 T 비례 클램프 [40,160], CV_MIN=20.0, CV_MAX=140.0, 밴드폭 15.0, none 카드 special=5 고정(+8 프리미엄 폐지), bump: explode/shield=+1.
- cv_target(c, effect) = 20 + 15·(c − 1 − bump(effect)) — **bump 카드는 기저 티어 기준**(c 기준으로 잡으면 파리티 파괴).
- 양자화 보장: 정수화 후 |cv − cv_target| ≤ 0.5 (파리티 마진 ±7.5).
- 라운딩은 round-half-up(`math.floor(x+0.5)` / Dart `(raw+0.5).floor()`) — banker's 금지.
- `kDeckBudgetMax=58`·`energyMax=14`는 **변경 금지**(명시 4 — 실사진 실분포 후 재산정). TODO 마커만.
- 커밋은 명시적 파일 staging만(`git add <파일들>`), `git add -A` 금지.
- 백엔드 테스트: `cd apps/backend && DEBUG=false .venv/bin/pytest`(pytest만 치면 시스템 pytest 충돌 가능 — `.venv/bin/pytest` 필수). 모바일: `cd apps/mobile && flutter test`.
- Task 1~3은 backend만, Task 4~5는 mobile만 그린이면 됨(교차 중간상태 허용). Task 5 끝에 양쪽 전체 그린.

## 공유 데이터: 새 파리티 픽스처 = 새 mock 12종 스탯라인

Task 1(픽스처)과 Task 5(mock)가 같은 12개 스탯라인을 쓴다(픽스처가 mock 코스트를 자동 증명). 전부 cv가 밴드 중심에 정확히 놓이도록 설계됨:

| # | id | 이름 | effect | a | h | s | sp | cv | cost |
|---|---|---|---|---|---|---|---|---|---|
| 1 | oc-03 | 열쇠 | none | 7 | 6 | 12 | 5 | 20 | **1** |
| 2 | oc-11 | 안경 | none | 10 | 10 | 28 | 5 | 35 | **2** |
| 3 | oc-01 | 낡은 손목시계 | none | 14 | 10 | 50 | 5 | 50 | **3** |
| 4 | oc-02 | 머그컵 | none | 12 | 44 | 16 | 5 | 65 | **4** |
| 5 | oc-04 | 전구 | none | 30 | 29 | 40 | 5 | 80 | **5** |
| 6 | oc-05 | 가위 | none | 60 | 14 | 40 | 5 | 95 | **6** |
| 7 | oc-06 | 물병 | healAura | 10 | 36 | 20 | 60 | 80 | **5** |
| 8 | oc-07 | 배터리 | explode | 30 | 30 | 22 | 60 | 95 | **7** |
| 9 | oc-08 | 화분 | shield | 10 | 40 | 16 | 55 | 80 | **6** |
| 10 | oc-09 | 손거울 | none | 75 | 30 | 38 | 5 | 125 | **8** |
| 11 | oc-10 | 방패 장난감 | none | 34 | 95 | 20 | 5 | 140 | **9** |
| 12 | oc-12 | 자물쇠 | none | 90 | 29 | 40 | 5 | 140 | **9** |

(cv 검산: none은 w_sp=0.2·5=1, 효과는 0.4. 예: #8 explode cv=30+30+11+24=95 → raw=1+8·75/120+1=7.0 → 7코.)

---

### Task 1: 백엔드 룰북 새 산식 + 파리티 픽스처 재생성

**Files:**
- Modify: `apps/backend/app/conversion/rulebook.py` (전체 교체)
- Modify: `docs/superpowers/balance_cost_parity.json` (전체 교체)
- Modify: `apps/backend/tests/test_rulebook.py`

**Interfaces:**
- Produces(후속 태스크가 사용): `cv_of(attack, health, speed, special, effect) -> float`, `cost_from_cv(cv: float, effect: str) -> int`, `compute_cost(attack, health, speed, special, effect) -> int`(시그니처 유지), `cv_target(cost: int, effect: str) -> float`, 상수 `CV_MIN=20.0, CV_MAX=140.0, BAND=15.0, BUMP` (모듈 공개).

- [ ] **Step 1: 픽스처 교체** — `docs/superpowers/balance_cost_parity.json` 전체를 다음으로 교체(위 표의 12행):

```json
[
  {"a": 7,  "h": 6,  "s": 12, "sp": 5,  "effect": "none",     "cost": 1},
  {"a": 10, "h": 10, "s": 28, "sp": 5,  "effect": "none",     "cost": 2},
  {"a": 14, "h": 10, "s": 50, "sp": 5,  "effect": "none",     "cost": 3},
  {"a": 12, "h": 44, "s": 16, "sp": 5,  "effect": "none",     "cost": 4},
  {"a": 30, "h": 29, "s": 40, "sp": 5,  "effect": "none",     "cost": 5},
  {"a": 60, "h": 14, "s": 40, "sp": 5,  "effect": "none",     "cost": 6},
  {"a": 10, "h": 36, "s": 20, "sp": 60, "effect": "healAura", "cost": 5},
  {"a": 30, "h": 30, "s": 22, "sp": 60, "effect": "explode",  "cost": 7},
  {"a": 10, "h": 40, "s": 16, "sp": 55, "effect": "shield",   "cost": 6},
  {"a": 75, "h": 30, "s": 38, "sp": 5,  "effect": "none",     "cost": 8},
  {"a": 34, "h": 95, "s": 20, "sp": 5,  "effect": "none",     "cost": 9},
  {"a": 90, "h": 29, "s": 40, "sp": 5,  "effect": "none",     "cost": 9}
]
```

- [ ] **Step 2: 실패 테스트 갱신** — `apps/backend/tests/test_rulebook.py` 전체를 다음으로 교체:

```python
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
```

- [ ] **Step 3: 실패 확인** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest tests/test_rulebook.py -q`
  Expected: FAIL (`ImportError: cannot import name 'BAND'` 또는 파리티 불일치)

- [ ] **Step 4: rulebook.py 구현** — `apps/backend/app/conversion/rulebook.py` 전체 교체:

```python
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
```

- [ ] **Step 5: 통과 확인** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest tests/test_rulebook.py -q`
  Expected: PASS (전체)

- [ ] **Step 6: Commit**

```bash
git add apps/backend/app/conversion/rulebook.py docs/superpowers/balance_cost_parity.json apps/backend/tests/test_rulebook.py
git commit -m "feat(balance): 룰북 티어형 산식 — CV 20/140·cv_target(기저티어)·픽스처 재생성"
```

---

### Task 2: card_normalize 티어 양자화 재작성 + ⭐ 파리티 전수 테스트

**Files:**
- Modify: `apps/backend/app/services/card_normalize.py` (스탯 부분 전체 교체)
- Modify: `apps/backend/tests/test_card_normalize.py` (전체 교체)

**Interfaces:**
- Consumes: Task 1의 `cv_of`, `cost_from_cv`, `cv_target` (from `app.conversion.rulebook`).
- Produces: `normalize_card(draft: dict) -> dict` — 반환 dict 키·타입 무변경(name/element/attack/health/speed/special/effect/rarity/attackType). 파이프라인(card_pipeline)·엔드포인트 호출부 무수정.

- [ ] **Step 1: ⭐ 테스트 전체 교체** — `apps/backend/tests/test_card_normalize.py`:

```python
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
```

- [ ] **Step 2: 실패 확인** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest tests/test_card_normalize.py -q`
  Expected: FAIL (구 정규화는 합 100/108 강제 → special=5 단언 등 실패)

- [ ] **Step 3: normalize 구현** — `apps/backend/app/services/card_normalize.py`에서 상수부(`_MIN_AXIS`~`_NONE_PREMIUM`)와 `_axes_to_n`/`_axes_to_100`/`normalize_card`를 다음으로 교체(`_coerce_axis`·`_ELEMENTS` 등 검증 상수는 유지):

```python
from app.conversion.rulebook import cost_from_cv, cv_of, cv_target

_MIN_AXIS = 5
_MAX_AXIS = 95
_T_MIN = 40
_T_MAX = 160
_NONE_SPECIAL = 5  # none은 special 고정(죽은 축 최소). +8 프리미엄 폐지 — 보상은 가격으로.


def _weights(effect: str) -> list:
    return [1.0, 1.0, 0.5, 0.2 if effect == "none" else 0.4]


def _clamp(x: float) -> float:
    return min(max(x, float(_MIN_AXIS)), float(_MAX_AXIS))


def _nudge_to_cv(out: list, weights: list, cv_t: float, adjustable: list) -> None:
    """정수 축을 ±1 스텝으로 조정해 |cv - cv_t| <= 0.5. 결정적(우선순위 고정).
    스텝 크기 = 축 가중치(1.0/1.0/0.5). |diff|>=1이면 코스(가중치 1.0: a→h),
    아니면 파인(0.5: s). 모든 조정축이 캡이면 중단(전수 테스트가 커버 증명)."""
    guard = 0
    while guard < 400:
        guard += 1
        cv = sum(w * x for w, x in zip(weights, out))
        diff = cv_t - cv
        if abs(diff) <= 0.5:
            return
        coarse = [i for i in adjustable if weights[i] == 1.0]
        fine = [i for i in adjustable if weights[i] == 0.5]
        order = (coarse + fine) if abs(diff) >= 1.0 else (fine + coarse)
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
    # 2) raw 합 T 비례 클램프 [40,160] (입력 정합 전용 — 재스케일 후 합은 자유)
    t = sum(v)
    if t < _T_MIN or t > _T_MAX:
        f = (_T_MIN if t < _T_MIN else _T_MAX) / t
        v = [_clamp(x * f) for x in v]
    if effect == "none":
        v[3] = float(_NONE_SPECIAL)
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
```

주의: `_nudge_to_cv`의 special 스텝(가중치 0.2/0.4)은 조정에 쓰지 않는다 — 효과 카드도 coarse/fine은 전투 3축으로 충분하고(0.5 스텝으로 |diff|≤0.5 도달 가능), special은 스케일된 효과 세기를 보존한다. `adjustable`에 3(special)이 들어있어도 order(coarse/fine)엔 가중치 1.0/0.5만 포함되므로 실제로 안 움직임 — 전수 테스트가 수렴을 증명한다.

- [ ] **Step 4: 통과 확인** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest tests/test_card_normalize.py -q`
  Expected: PASS. 실패 시 `_nudge_to_cv` 수렴/캡 케이스를 테스트 출력 벡터로 디버그(산식·상수 변경 금지).

- [ ] **Step 5: 백엔드 전체 확인 + 파급 수리** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest -q`
  Expected: `test_cards_endpoint`/`test_card_pipeline_cache`/`test_recognition_handoff` 등에서 스탯 합 100/108을 단언하는 케이스가 있으면 FAIL. 해당 단언을 새 불변식(`compute_cost(정규화 스탯)==분류 코스트` 또는 축 [5,95])으로 교체하거나, 정규화 결과 상수를 새 값으로 갱신. 스탯 무관 실패는 없어야 함.

- [ ] **Step 6: Commit**

```bash
git add apps/backend/app/services/card_normalize.py apps/backend/tests/test_card_normalize.py
# Step 5에서 수정한 테스트 파일이 있으면 함께 명시 staging
git commit -m "feat(balance): 정규화 티어 양자화(B) — 정합→분류→cv_target 재스케일, ⭐전수 파리티"
```

---

### Task 3: ② 프롬프트 2층 교체 + 보수적 폴백

**Files:**
- Modify: `apps/backend/app/integrations/claude_card.py:50` (스탯 지시부), `:70-76` (FALLBACK_DRAFT)
- Modify: `apps/backend/tests/test_parse_draft.py` (폴백 스탯 기대값이 있으면)

**Interfaces:**
- Consumes: 없음(문자열 교체). Produces: 없음(파이프라인 시그니처 무변경).

- [ ] **Step 1: 스탯 지시부 교체** — `_PROMPT` 안의 다음 문자열을:

```
스탯 4축은 합 100 근처로(서버가 재정규화). 물체의 의미에 맞는 원소·효과. 
```

다음으로 교체(② 스펙 v2 원문, 끝 공백 포함 주의):

```
스탯 4축의 합 = 물체의 전투 잠재력(총량 판정): 하찮은 소품(클립·지우개·병뚜껑)=합 40~60, 일상 도구(머그컵·가위·책)=70~100, 묵직한 물건(프라이팬·공구박스·의자)=110~140, 위압적 헤비(소화기·대형 공구·해머)=140~160. 총량은 오직 물체의 크기·질량·존재감으로 판정한다 — 작지만 위험한 물체(라이터·가위·커터칼)도 총량은 크기대로 낮게, 위험성은 총량이 아니라 attack 집중과 effect로 표현하라. 대부분의 일상 소품은 낮은 총량이 정상이다 — 합을 100 근처로 모으지 마라(서버가 재정규화). 분배 = 역할 모양(분배 판정): 무거움/단단함→health, 날카로움/위협→attack, 가벼움/작음→speed, 기이함/기능성→special. 물체의 두드러진 속성 1~2축에 몰아라(4축 균등 배분 금지). 물체의 의미에 맞는 원소·효과. 
```

- [ ] **Step 2: 폴백 교체** — `FALLBACK_DRAFT`의 `"attack": 25, "health": 25, "speed": 25, "special": 25`를 `"attack": 15, "health": 15, "speed": 15, "special": 5`로 교체(파싱 실패 = 보수적 2코, 구세계 중앙 6코 방지).

- [ ] **Step 3: 테스트 확인/갱신** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest tests/test_parse_draft.py -q`
  폴백 스탯(25) 기대값이 있으면 15/15/15/5로 갱신. Expected: PASS.

- [ ] **Step 4: 백엔드 전체 그린 확인** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest -q`
  Expected: PASS (전체)

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/integrations/claude_card.py
# test_parse_draft.py 수정 시 함께 staging
git commit -m "feat(prompt): 스탯 지시 2층(총량/분배)+층분리 규율, 폴백 15/15/15/5(2코)"
```

---

### Task 4: Dart costFromStats 새 상수 + cost_test 갱신

**Files:**
- Modify: `apps/mobile/lib/data/models/game_models.dart:127-137`
- Modify: `apps/mobile/test/data/cost_test.dart`

**Interfaces:**
- Consumes: Task 1의 픽스처(리포 루트 `docs/superpowers/balance_cost_parity.json`).
- Produces: `costFromStats(int attack, int health, int speed, int special, EffectId effect) -> int` — 시그니처 무변경(사용처 `OwnedCard.deckCost` 등 무수정).

- [ ] **Step 1: 실패 테스트 갱신** — `cost_test.dart`의 두 번째 테스트를 교체하고 half-up 케이스 추가:

```dart
  test('deckCost가 costFromStats를 사용(rarity 무관)', () {
    final c = OwnedCard(
        id: 'x', name: 'n', element: CardElement.metal,
        rarity: CardRarity.legendary, icon: Icons.abc, level: 1,
        attack: 10, health: 36, speed: 20, special: 60,
        effectName: '', effectDesc: '', effect: EffectId.healAura);
    expect(c.deckCost, 5); // rarity legendary지만 스탯 파생 5(cv 80 = 밴드 중심)
  });

  test('half-up 라운딩(banker\'s 금지)', () {
    // none: cv=15+15+11.5+1=42.5 → raw 2.5 → half-up 3
    expect(costFromStats(15, 15, 23, 5, EffectId.none), 3);
  });
```

- [ ] **Step 2: 실패 확인** — Run: `cd apps/mobile && flutter test test/data/cost_test.dart`
  Expected: FAIL (구 상수 39/95로 파리티·기대값 불일치)

- [ ] **Step 3: 구현** — `game_models.dart:130-137`의 `costFromStats`에서 `const cvMin = 39.0, cvMax = 95.0;`를 `const cvMin = 20.0, cvMax = 140.0;`로 교체하고, 주석(127-129행)에 한 줄 추가:

```dart
/// 티어형(B): 서버 정규화가 cv를 코스트별 cv_target(20+15·(c−1−bump))에 양자화하므로
/// 이 재계산은 by construction 으로 서버 분류와 일치. (스펙 2026-07-20-cost-spectrum-tier-b)
```

- [ ] **Step 4: 통과 확인** — Run: `cd apps/mobile && flutter test test/data/cost_test.dart`
  Expected: PASS (픽스처 12행 + deckCost + half-up)

- [ ] **Step 5: Commit**

```bash
git add apps/mobile/lib/data/models/game_models.dart apps/mobile/test/data/cost_test.dart
git commit -m "feat(balance): Dart costFromStats CV 20/140 — 티어형 파리티(Dart측)"
```

---

### Task 5: mock 시드 1~9 재작성 + 모바일 재베이스라인 + TODO 마커

**Files:**
- Modify: `apps/mobile/lib/data/mock/mock_data.dart:46-206` (스탯만)
- Modify: `apps/mobile/lib/data/models/game_models.dart:15` (TODO 마커)
- Modify: `apps/mobile/test/battle/battle_hud_test.dart` (mock 디커플링)
- Modify: 코스트 파생 기대값을 가진 모바일 테스트(아래 Step 4)

**Interfaces:**
- Consumes: Task 4의 `costFromStats`(새 상수). mock 스탯 = 공유 표의 12종(정규화 결과 형태 — 서버 우회 시드이므로 밴드 중심값을 직접 기입).
- Produces: `mockCollection` 12장(id·name·effect·icon·rarity·level 무변경, **스탯만 교체**). 덱 시드(앞 8장) 코스트 = 3,4,1,5,6,5,7,6 → 합 37 ≤ 58(예산 무변경으로 통과).

- [ ] **Step 1: mock 스탯 교체** — `mock_data.dart`의 각 카드 스탯 4줄을 공유 표대로 교체(효과 3장의 effect 필드는 기존 그대로):

| id | attack | health | speed | special | (cost) |
|---|---|---|---|---|---|
| oc-01 | 14 | 10 | 50 | 5 | 3 |
| oc-02 | 12 | 44 | 16 | 5 | 4 |
| oc-03 | 7 | 6 | 12 | 5 | 1 |
| oc-04 | 30 | 29 | 40 | 5 | 5 |
| oc-05 | 60 | 14 | 40 | 5 | 6 |
| oc-06 | 10 | 36 | 20 | 60 | 5 (healAura) |
| oc-07 | 30 | 30 | 22 | 60 | 7 (explode) |
| oc-08 | 10 | 40 | 16 | 55 | 6 (shield) |
| oc-09 | 75 | 30 | 38 | 5 | 8 |
| oc-10 | 34 | 95 | 20 | 5 | 9 |
| oc-11 | 10 | 10 | 28 | 5 | 2 |
| oc-12 | 90 | 29 | 40 | 5 | 9 |

`mockRevealedCard`(34-44행)의 스탯도 oc-01과 동일하게(28/22/34/16 → 14/10/50/5) 교체.

- [ ] **Step 2: TODO 마커(명시 4)** — `game_models.dart:15` 주석 뒤에 추가:

```dart
// TODO(balance-명시4): 티어형 전환 후 실사진 실분포 확인 시 재산정 — 지금 변경 금지.
```

`apps/mobile/lib/features/battle/sim/battle_config.dart`의 `energyMax` 줄에도 동일 TODO 주석 추가(값 변경 금지).

- [ ] **Step 3: HUD 테스트 mock 디커플링** — `battle_hud_test.dart`의 `buildFixture`에서 덱 구성을 다음으로 교체(초기 핸드에 감당불가 카드 보장 — mock 순서 의존 제거):

```dart
    // oc-09(8코)를 덱 선두로 — 시작 에너지(5)로 감당불가 카드가 초기 핸드에 확실히 존재
    final deckCards = [mockCollection[8], ...mockCollection.take(7)];
    final controller = BattleController(
      playerDeck: toDeckSpec(deckCards),
      aiDeck: aiPresetDeck(),
      seed: 1,
    );
```

- [ ] **Step 4: 전체 스위트 → 재베이스라인** — Run: `cd apps/mobile && flutter test`
  Expected: 코스트 파생 기대값 실패 그룹이 나옴. **before/after 원칙: 산식 검증은 backend ⭐가 담당 — 모바일 테스트는 배선 검증이므로 신값 채택이 올바름.** 알려진 후보와 처리:
  - `test/deck/*`(deck_logic·deck_store·eligibility): 예산/코스트 숫자 기대값 → 새 코스트(표)로 갱신. 시드 덱 예산 합 = 37.
  - `test/battle/ai_preset_test.dart`·`unit_adapter_test.dart`: cost=deckCost 매핑 기대값 → 신값 갱신.
  - `test/battle/balance_dump_test.dart`: 스탯 파생 덤프 기대값 → 신값 갱신(덤프 도구 자체는 무변경).
  - `test/battle/battle_golden_test.dart`: **자체 고정 UnitSpec 덱이라 무관 — 수정 금지**(수정이 필요해 보이면 다른 곳이 잘못된 것).
  - sim 코어(`effects_test`·`collision_test` 등 자체 스펙 생성 테스트): 무관 — 실패 시 원인 규명(mock 무관해야 정상).
  전부 갱신 후 재실행. Expected: PASS (전체).

- [ ] **Step 5: Commit (명시 3 — before/after 문서화를 커밋 메시지에)**

```bash
git add apps/mobile/lib/data/mock/mock_data.dart apps/mobile/lib/data/models/game_models.dart apps/mobile/lib/features/battle/sim/battle_config.dart apps/mobile/test/battle/battle_hud_test.dart
# Step 4에서 갱신한 테스트 파일들 명시 staging 추가
git commit -m "$(cat <<'EOF'
feat(balance): mock 시드 1~9 스펙트럼 재작성 + 코스트 파생 기대값 재베이스라인

before: 전 카드 합100/108(코스트 5~8 몰림) → after: 티어형 12종(1,2,3,4,5,5,6,6,7,8,9,9코).
1코 물량(열쇠)·5코 주력(전구/물병)·9코 탱커(방패)+글라스(자물쇠) 커버. 덱 시드 예산 37/58.
효과 3장(물병 heal·배터리 explode·화분 shield) id/effect 유지 — AI 프리셋 등장 불변.
battle_golden은 자체 고정 덱이라 무변경(의도 변경 문서화: 명시 3).
EOF
)"
```

---

### Task 6: 절대 규칙 개정 — 별도 명시 커밋 (명시 2)

**Files:**
- Modify: `CLAUDE.md` (게임 설계 규칙 + 백엔드 상수 언급)
- Modify: `docs/architecture.md` (변환 규칙)

**Interfaces:** 없음(문서 전용, 코드 커밋과 분리).

- [ ] **Step 1: CLAUDE.md 규칙 교체** — "절대 지켜야 할 게임 설계 규칙" 중 스탯 총량 불릿:

기존: `- 스탯 총량: **효과 카드=100 고정, none 카드=108(프리미엄 +8: special=min, 전투 3축 재분배)**. AI는 4축(공격/체력/속도/특수) **분배만** 결정 → 절대 강자 없음(+8 ≈ 효과 기댓값, 균형 유지). (브레인스토밍 2026-06-24)`

교체: `- 스탯: **같은 코스트·같은 효과군 = 같은 전투가치 cv(양자화, cv_t=20+15·(c−1−bump)) — 코스트 내 절대 강자 없음.** 합은 파생값(모양 따라 가변, 축 [5,95]), 파워의 단일 가격은 코스트(1~9). AI는 총량(전투 잠재력)+분배(역할 모양)를 판정, 서버가 밴드 양자화. none은 special=5 고정(+8 프리미엄 폐지 — 보상은 가격으로). (티어형 B 개정 2026-07-20, 구 룰: 합 100/108 고정)`

같은 파일의 `상수 STAT_BUDGET=100(효과 없는 카드=108)` 언급도 `티어 양자화(축 [5,95]·CV 20/140)`으로 갱신.

- [ ] **Step 2: architecture.md 교체** — "변환 규칙 (핵심)"의 `- 스탯 총량: 효과 카드=100 고정, none 카드=108(프리미엄 +8, special=min). 분배만 다름 → 절대 강자 없음.` 을 `- 스탯: 같은 코스트·같은 효과군 = 같은 cv(티어 양자화) — 코스트 내 절대 강자 없음. 합은 파생값, 파워의 가격은 코스트(1~9).` 로 교체.

- [ ] **Step 3: 별도 커밋(코드와 분리, 의도적 개정 명시)**

```bash
git add CLAUDE.md docs/architecture.md
git commit -m "$(cat <<'EOF'
docs(rules): 절대규칙 의도적 개정 — 스탯 합 고정(100/108) → 코스트별 cv 양자화

"절대 강자 없음"을 일반화: 전체 동일 총량 → 같은 코스트 안 동일 전투가치(cv_t=20+15·(c−1−bump)).
근거·열거 증명: docs/superpowers/specs/2026-07-20-cost-spectrum-tier-b-design.md
EOF
)"
```

---

### Task 7: reset_db + 실사진 미니 게이트 (수동 검증 체크포인트)

**Files:** 없음(수동 절차). ② 스펙 §실사진 미니 게이트가 판정 기준.

- [ ] **Step 1: 인프라·DB** — Run:

```bash
cd /Users/lim_younghoon/Desktop/snapforge && docker compose up -d
cd apps/backend && DEBUG=true .venv/bin/python -m app.scripts.reset_db
```

Expected: drop_all + alembic upgrade head 성공(스키마 무변경이지만 옛 캐시 무효화 — 현재 0행이라 형식적).

- [ ] **Step 2: 백엔드 + 터널 기동** — Run(별도 터미널 2개):

```bash
cd apps/backend && DEBUG=false .venv/bin/python -m uvicorn app.main:app --reload --port 8000
cloudflared tunnel --url http://localhost:8000   # 새 URL을 card_gen_service.dart defaultValue 또는 --dart-define로
```

- [ ] **Step 3: 기기 촬영 게이트(사용자 수행)** — `flutter run --release -d <device>`로 **저코 소품 1(예: 클립/지우개) + 중코 1(예: 머그컵) + 헤비 1(예: 소화기/공구)** 촬영 → 카드 리빌 코스트 확인.
  **통과 기준(② 스펙)**: 각 물체의 코스트가 텍스트 스파이크 밴드와 ±1코 일치(소품 1~2, 중간 3~5, 헤비 7~9). effect 분류(shield 쏠림 여부)도 함께 기록 → ③ 입력.
  불합격 시: 프롬프트 재보강 트랙 오픈(사진 맥락 총량 판정 문제로 취급, 층1 앵커표 보강) — 코드 산식은 건드리지 않는다.

- [ ] **Step 4: 게이트 결과 기록** — ② 스펙 문서 하단에 결과 3~5줄 추가 커밋(`docs(balance): 실사진 미니 게이트 결과`).

---

## Self-Review 결과

- 스펙 커버리지: ① 산식·제약(T1-2)·⭐파리티(T1 bump회귀+T2 전수)·명시2(T6)·명시3(T5 커밋)·명시4(T5 TODO·변경금지)·reset_db(T7) / ② 프롬프트·폴백(T3)·실사진 게이트(T7). 골든: battle_golden 자체덱 확인됨 — sim 무변경이라 by construction 유지.
- 타입 일관성: `cv_of/cost_from_cv/cv_target/BAND/BUMP/CV_MIN`(T1 정의 → T2 소비), `costFromStats` 시그니처 무변경(T4), mock 표 = 픽스처 표 동일(중복 기재 확인).
- 플레이스홀더 없음(모든 코드 스텝 실코드).
