# Balance Model Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans. Steps use checkbox (`- [ ]`).
>
> **⚠️ 순서 의존성:** `feat/concept-generation`이 **머지된 뒤** `feat/balance-model`을 그 위에 rebase하고 실행한다(설계 §7). 특히 `claude_card._PROMPT`는 concept-gen이 추가한 `description`+effect 가이드를 **유지한 채** rarity 필드를 더한다.

**Goal:** 스탯/코스트/레어도를 깨끗한 단일 출처로 분리 — cost=스탯 파생 결정적 룰북(1–9), none 프리미엄 +8, 레어도=Claude 물체 발견 희귀도(코스메틱).

**Architecture:** Dart `costFromStats`가 `deckCostForRarity`를 대체(덱예산+배틀 단일 출처) · Python `rulebook.compute_cost` 미러(파리티 벡터) · `card_normalize` none 프리미엄 + rarity=Claude값(`_EFFECT_RARITY` 제거).

**Tech Stack:** Dart(`game_models`·`deck_logic`·`unit_adapter`·`battle_config`) · FastAPI(`conversion/rulebook.py`·`card_normalize`·`claude_card`). 백엔드 `cd apps/backend && DEBUG=false .venv/bin/python -m pytest`. 모바일 `cd apps/mobile && flutter test`.

설계: `docs/superpowers/specs/2026-06-22-balance-model-design.md`.

**불변:** 스탯 분배 메커니즘(`_axes_to_*`) · dedup/캐시 키 · name/key 분리 · 효과 시스템·sim 결정성/purity.

**파리티 규칙(중요):** Dart·Python cost는 동일 결과여야 함. 반올림은 **round-half-up 통일**: `floor(x + 0.5)`(Dart `(x+0.5).floor()`, Python `math.floor(x+0.5)`) — 언어 기본 round(banker's vs half-away)의 .5 불일치 회피. **연산 순서도 동일**(`1 + 8*(cv-min)/(max-min) + bump`)해야 IEEE double 비트-동일.

**단일 파리티 벡터(Q3 결정, 브레인스토밍 2026-06-24):** 기대값을 두 테스트에 하드코딩(복붙) 금지 — drift 위험. **단일 JSON 픽스처** `docs/superpowers/balance_cost_parity.json`을 두 테스트가 **읽어** 비교한다.
- 픽스처 형식: `[{"a":10,"h":10,"s":10,"sp":70,"effect":"healAura","cost":3}, ...]`(설계 §4.2 worked examples 전부 + clamp 경계).
- 경로 해석: Python `tests/test_rulebook.py` → `Path(__file__).resolve().parents[3] / "docs/superpowers/balance_cost_parity.json"`; Dart `test/data/cost_test.dart`(CWD=`apps/mobile`) → `File('../../docs/superpowers/balance_cost_parity.json')`.
- (T1·T3 Step 1은 아래 하드코딩 예시 대신 이 픽스처를 로드해 parametrize한다. 픽스처 파일은 T1에서 함께 생성.)

---

## File Structure
- Create: `apps/backend/app/conversion/__init__.py`, `apps/backend/app/conversion/rulebook.py`
- Modify: `apps/backend/app/services/card_normalize.py` (none 프리미엄 + rarity=Claude, `_EFFECT_RARITY` 제거, `_axes_to_n`)
- Modify: `apps/backend/app/integrations/claude_card.py` (rarity 추정 필드 — concept-gen 프롬프트 위에)
- Modify: `apps/mobile/lib/data/models/game_models.dart` (`costFromStats` 신설, `deckCostForRarity` 대체, `kDeckBudgetMax` 재튜닝)
- Tests: `apps/backend/tests/test_rulebook.py`(신규), `test_card_normalize.py`(있으면 수정/신규), `apps/mobile/test/.../cost_test`(신규), 배틀/덱 테스트 갱신
- Modify: `CLAUDE.md`

---

## Task 1: Dart costFromStats (deckCostForRarity 대체)

**Files:** Modify `apps/mobile/lib/data/models/game_models.dart`, Test `apps/mobile/test/data/cost_test.dart`(신규)

- [ ] **Step 1: 실패 테스트** `test/data/cost_test.dart` — 설계 §4.2 worked example로:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  test('costFromStats: worked examples (백엔드 파리티)', () {
    // 힐 서포트 10/10/10/70 healAura → 3
    expect(costFromStats(10, 10, 10, 70, EffectId.healAura), 3);
    // 폭발 서포트 explode → 4 (+1)
    expect(costFromStats(10, 10, 10, 70, EffectId.explode), 4);
    // 탱커 10/70/10/10 shield → clamp 9
    expect(costFromStats(10, 70, 10, 10, EffectId.shield), 9);
    // none 글래스 70/18/10/10 → 9
    expect(costFromStats(70, 18, 10, 10, EffectId.none), 9);
    // none 스피드 18/10/70/10 → 5
    expect(costFromStats(18, 10, 70, 10, EffectId.none), 5);
  });

  test('deckCost가 costFromStats를 사용', () {
    final c = OwnedCard(
      id: 'x', name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.abc, level: 1, attack: 10, health: 10, speed: 10, special: 70,
      effectName: '', effectDesc: '', effect: EffectId.healAura);
    expect(c.deckCost, 3); // rarity 무관, 스탯 파생
  });
}
```

- [ ] **Step 2: Run → fail** `cd apps/mobile && flutter test test/data/cost_test.dart`.

- [ ] **Step 3: 구현** `game_models.dart` — `deckCostForRarity` 삭제, `costFromStats` 신설, `OwnedCard.deckCost` 교체:
```dart
/// 스탯 파생 배치 코스트(=덱 예산 단위). 결정적. rarity 무관(코스메틱).
/// 백엔드 conversion/rulebook.compute_cost 와 파리티(round-half-up).
int costFromStats(int attack, int health, int speed, int special, EffectId effect) {
  final wSp = effect == EffectId.none ? 0.2 : 0.4;
  final cv = attack + health + 0.5 * speed + wSp * special;
  const cvMin = 39.0, cvMax = 95.0;
  final bump =
      (effect == EffectId.explode || effect == EffectId.shield) ? 1 : 0;
  final raw = 1 + 8 * (cv - cvMin) / (cvMax - cvMin) + bump;
  return (raw + 0.5).floor().clamp(1, 9); // round-half-up, 파리티
}
```
`OwnedCard.deckCost` 게터:
```dart
int get deckCost => costFromStats(attack, health, speed, special, effect);
```

- [ ] **Step 4: Run → pass** `flutter test test/data/cost_test.dart`. (deckCostForRarity 참조처 컴파일 에러 나면 모두 deckCost/costFromStats로 정리.)

- [ ] **Step 5: Commit** `git commit -am "feat(balance): costFromStats(스탯 파생 1~9) — deckCostForRarity 대체"`

---

## Task 2: 덱 예산 + 에너지 재튜닝 + 배틀 cost 배선 확인

> 기기 테스트: cost 분포가 높게 뭉침(8장 평균 ~7, 싼 카드 ~3%). 예산/에너지를 평균-7에 맞춤(§4.4).

**Files:** Modify `apps/mobile/lib/data/models/game_models.dart`(`kDeckBudgetMax`), `apps/mobile/lib/features/battle/sim/battle_config.dart`(`energyMax`/`secondsPerEnergy`), 갱신 `test/battle/unit_adapter_test.dart`·`test/deck_*`

- [ ] **Step 1: 테스트 갱신** — `unit_adapter_test.dart`의 `cost=deckCostForRarity(rarity)` 단언을 `cost=costFromStats(...)`로. `deck_logic`/`deck_store` 테스트의 예산 기대값을 새 cost·`kDeckBudgetMax=58`로 재계산. (배틀 `battle_sim_deploy_test` 등 cost 의존 단언이 있으면 새 값으로 갱신.)

- [ ] **Step 2: 구현** `game_models.dart` `kDeckBudgetMax`:
```dart
const int kDeckBudgetMax = 58; // 8장 평균 cost ~6.9 ≈ 55 → 평균 덱 통과·all-8(64)/all-9(72)만 차단. (50은 평균 아래라 폐기 — 브레인스토밍 2026-06-24)
```
`battle_config.dart` 에너지(평균-7 페이싱 시작값, 핫리로드 튜닝):
```dart
static const double energyMax = 14.0;       // 1~9 cost·평균 7에 맞춰(was 10)
static const double secondsPerEnergy = 2.0;  // 7-cost를 합리적 간격에(was 2.7)
```
`unit_adapter.dart`는 `cost: c.deckCost` 그대로 → 자동으로 새 cost 사용(변경 불필요, 확인만).

- [ ] **Step 3: Run → pass** `cd apps/mobile && flutter test` (전체). 실패 단언은 새 cost/budget로 보정. (energy 상수는 config 파생이라 골든 영향 가능 — 확인.)

- [ ] **Step 4: Commit** `git commit -am "feat(balance): kDeckBudgetMax 50 + energyMax/regen 평균-7 재튜닝 + 새 cost 배선"`

---

## Task 3: Python rulebook.compute_cost (파리티)

**Files:** Create `apps/backend/app/conversion/__init__.py`, `apps/backend/app/conversion/rulebook.py`, Test `apps/backend/tests/test_rulebook.py`

- [ ] **Step 1: 실패 테스트** `tests/test_rulebook.py` — Dart와 동일 벡터:
```python
import pytest
from app.conversion.rulebook import compute_cost


@pytest.mark.parametrize("a,h,s,sp,eff,expected", [
    (10, 10, 10, 70, "healAura", 3),
    (10, 10, 10, 70, "explode", 4),
    (10, 70, 10, 10, "shield", 9),
    (70, 18, 10, 10, "none", 9),
    (18, 10, 70, 10, "none", 5),
    (25, 25, 25, 25, "shield", 7),
])
def test_compute_cost_vectors(a, h, s, sp, eff, expected):
    assert compute_cost(a, h, s, sp, eff) == expected


def test_clamp_bounds():
    assert compute_cost(70, 70, 70, 70, "explode") == 9   # 상한
    assert 1 <= compute_cost(10, 10, 10, 10, "none") <= 9
```

- [ ] **Step 2: Run → fail** `DEBUG=false .venv/bin/python -m pytest tests/test_rulebook.py -q`.

- [ ] **Step 3: 구현** `app/conversion/__init__.py`(빈 파일) + `app/conversion/rulebook.py`:
```python
"""결정적 코스트 룰북(스탯 파생). Dart costFromStats 와 파리티(round-half-up)."""
from __future__ import annotations

import math

_CV_MIN, _CV_MAX = 39.0, 95.0
_BUMP = {"explode": 1, "shield": 1, "healAura": 0, "none": 0}


def compute_cost(attack: int, health: int, speed: int, special: int,
                 effect: str) -> int:
    w_sp = 0.2 if effect == "none" else 0.4
    cv = attack + health + 0.5 * speed + w_sp * special
    raw = 1 + 8 * (cv - _CV_MIN) / (_CV_MAX - _CV_MIN) + _BUMP.get(effect, 0)
    return max(1, min(9, math.floor(raw + 0.5)))   # round-half-up, 파리티
```

- [ ] **Step 4: Run → pass** `DEBUG=false .venv/bin/python -m pytest tests/test_rulebook.py -q`.

- [ ] **Step 5: Commit** `git commit -am "feat(balance): conversion/rulebook.compute_cost(결정적, Dart 파리티)"`

---

## Task 4: card_normalize — none 프리미엄 (+8)

**Files:** Modify `apps/backend/app/services/card_normalize.py`, Test `apps/backend/tests/test_card_normalize.py`(신규/수정)

- [ ] **Step 1: 실패 테스트** `tests/test_card_normalize.py`:
```python
from app.services.card_normalize import normalize_card

def test_none_card_gets_premium_108_special_min():
    c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                        "attack": 50, "health": 30, "speed": 20, "special": 40,
                        "rarity": "common"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 108
    assert c["special"] == 10   # _MIN_AXIS, 효과 없으니 바닥

def test_effect_card_stays_100():
    c = normalize_card({"name": "x", "element": "metal", "effect": "explode",
                        "attack": 40, "health": 30, "speed": 20, "special": 10,
                        "rarity": "rare"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100
```

- [ ] **Step 2: Run → fail** `DEBUG=false .venv/bin/python -m pytest tests/test_card_normalize.py -q`.

- [ ] **Step 3: 구현** `card_normalize.py` — `_axes_to_100`을 `_axes_to_n(raw, total, n)`로 일반화(현 로직 파라미터화: `_TOTAL`→`total`, `4`→`n`, `range(4)`→`range(n)`), 하위호환 `_axes_to_100 = lambda raw: _axes_to_n(raw, _TOTAL, 4)`. `normalize_card`:
```python
_NONE_PREMIUM = 8

def normalize_card(draft: dict) -> dict:
    effect = draft.get("effect")
    if effect not in _EFFECTS:
        effect = "none"
    if effect == "none":
        a, h, s = _axes_to_n(
            [draft.get("attack", 0), draft.get("health", 0), draft.get("speed", 0)],
            total=_TOTAL + _NONE_PREMIUM - _MIN_AXIS, n=3)   # 98 over 3
        sp = _MIN_AXIS
    else:
        a, h, s, sp = _axes_to_n([
            draft.get("attack", 0), draft.get("health", 0),
            draft.get("speed", 0), draft.get("special", 0)], total=_TOTAL, n=4)
    element = draft.get("element")
    if element not in _ELEMENTS:
        element = "metal"
    name = str(draft.get("name") or "수수께끼 물체")[:40]
    # rarity는 Task 5에서 Claude값으로 — 일단 기존 유지(이 태스크 단독 통과용)
    return {"name": name, "element": element,
            "attack": a, "health": h, "speed": s, "special": sp,
            "effect": effect, "rarity": _EFFECT_RARITY[effect]}
```
(주: `_axes_to_n`이 음수/0 입력에 현 `_axes_to_100`과 동일하게 균등 분배로 방어하는지 확인 — total만 바뀜.)

- [ ] **Step 4: Run → pass** `DEBUG=false .venv/bin/python -m pytest tests/test_card_normalize.py -q` + 기존 normalize 의존 테스트(`test_card_pipeline_cache` 등) 통과 확인.

- [ ] **Step 5: Commit** `git commit -am "feat(balance): none 카드 프리미엄 +8(총 108, special=min 재분배)"`

---

## Task 5: 레어도 디커플 — Claude 추정 (_EFFECT_RARITY 제거)

**Files:** Modify `apps/backend/app/integrations/claude_card.py`, `apps/backend/app/services/card_normalize.py`, Tests 수정

- [ ] **Step 1: 테스트** `tests/test_card_normalize.py` 추가:
```python
def test_rarity_from_claude_not_effect():
    c = normalize_card({"name": "x", "element": "metal", "effect": "explode",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "rarity": "legendary"})
    assert c["rarity"] == "legendary"   # 효과(explode)와 무관, Claude값 채택

def test_rarity_invalid_defaults_common():
    c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                        "attack": 25, "health": 25, "speed": 25, "special": 25})
    assert c["rarity"] == "common"
```

- [ ] **Step 2: Run → fail**.

- [ ] **Step 3: 구현** `card_normalize.py` — `_EFFECT_RARITY` 삭제, `_RARITIES` 추가, `normalize_card` rarity 라인 교체:
```python
_RARITIES = {"common", "rare", "epic", "legendary"}
# ...
    rarity = draft.get("rarity")
    if rarity not in _RARITIES:
        rarity = "common"
    return {..., "rarity": rarity}
```
`claude_card.py` `_PROMPT`에 rarity 추정 필드 추가 — **순수 추가**(main `_PROMPT`의 description·effect 가이드·canonical_key·범주가이드 전부 그대로, rarity만 끼움; 충돌/삭제 없음):
```python
    '"rarity": "estimate everyday discovery rarity (전투 무관): common(spoon,mug,pen)|'
    'rare(telescope,drill)|epic(antique,instrument)|legendary(very rare/unique)", '
```
`FALLBACK_DRAFT`에 `"rarity": "common"` 추가.

- [ ] **Step 4: Run → pass** + 전체 백엔드 통과(`_EFFECT_RARITY` 참조처 없음 확인).

- [ ] **Step 5: Commit** `git commit -am "feat(balance): 레어도=Claude 물체 희귀도(코스메틱), _EFFECT_RARITY 제거"`

---

## Task 6: 전체 검증 + CLAUDE.md (규칙 갱신)

**Files:** Modify `CLAUDE.md`

- [ ] **Step 1: 백엔드 전체** `cd apps/backend && DEBUG=false .venv/bin/python -m pytest -q`.
- [ ] **Step 2: 모바일 전체 + analyze** `cd apps/mobile && flutter test && flutter analyze`.
- [ ] **Step 3: CLAUDE.md "변경 금지 규칙" 갱신**(설계 §9):
  - "스탯 총량 100 고정" → "효과 카드=100, none=108(프리미엄)".
  - "레어도=효과 등급, 강할수록 덱 코스트↑" → "레어도=물체 발견 희귀도(코스메틱·전투0); 덱 코스트=스탯 파생 룰북(`conversion/rulebook`/`costFromStats`)+즉발 효과 가산".
  - cost·rarity·rulebook 위치 + `kDeckBudgetMax=50`·`energyMax=14`/`secondsPerEnergy=2.0` 반영.
- [ ] **Step 4: Commit** `git commit -am "docs: CLAUDE.md balance-model 반영(규칙 갱신)"`

---

## Self-Review 메모
- **Spec coverage**: §3(none 프리미엄)=T4, §4(cost 룰북 Dart+Py)=T1·T3, §5(레어도 디커플)=T5, 경제 재튜닝=T2, §9(CLAUDE.md)=T6. ✓
- **파리티**: T1(Dart)·T3(Py) 동일 벡터 + round-half-up 통일. CV_MIN/MAX·w_sp·bump 동일 상수. ✓
- **순서**: concept-gen 머지 후 rebase 가정(claude_card 프롬프트 description+effect+rarity 공존). T5에서 명시. ✓
- **불변**: `_axes_to_n`은 현 `_axes_to_100` 일반화(분배 메커니즘 동일), sim/dedup/name-key 무변경. ✓
- **주의**: T4는 일단 `_EFFECT_RARITY` 유지(T5에서 제거) — 태스크 단독 통과 위해. T5 완료 전 중간상태 OK.
