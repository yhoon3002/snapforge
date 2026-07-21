# 효과 재조정(③ a+c) 구현 계획

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 힐 대상 K=2 상한(A2)으로 다수 저DPS 무한 지탱을 차단하고, 효과 분류를 "기능만 효과" 규율 v2로 교체해 shield 쏠림을 해소한다.

**Architecture:** sim은 `effects.dart`의 periodic 훅 지역 수정(파이프라인·시그니처 무변경, 결정적 선정), 프롬프트는 `claude_card._PROMPT` 가이드 문자열 치환. 산식·가격(w_sp·bump)·폭발 무접촉.

**Tech Stack:** Dart(Flutter sim, flutter test), Python(백엔드 프롬프트, pytest).

**스펙:** `docs/superpowers/specs/2026-07-21-effect-rebalance-design.md`

## Global Constraints

- `healPerSecK=0.6`·`auraRadius=60`·shield/explode 상수·`kDeckBudgetMax=58`·`energyMax=14` **값 변경 금지**. 신규 상수는 `healMaxTargets = 2` 하나뿐.
- A2 선정 규칙(결정적): 반경 내 `owner 동일·isAlive·!isStructure·hp<maxHp` 유닛을 `(hp 오름차순, id 오름차순)` 정렬 → 상위 K명만 회복. full-HP는 슬롯 미소비. 힐러 자신 포함 가능(기존 동작).
- RNG 금지·sim 순수성 불변(`sim/` flutter import 금지 가드 존재). `battle_golden_test.dart` 수정 금지(자체 덱, effect 없음 — 무관).
- 프롬프트 교체 문자열은 스펙 §c의 v2 원문 그대로(스파이크 검증 — 창의적 수정 금지).
- 커밋은 명시적 파일 staging만(`git add -A` 금지). 워킹트리 `apps/mobile/lib/data/card_gen_service.dart` 무접촉.
- 백엔드 테스트: `cd apps/backend && DEBUG=false .venv/bin/pytest`. 모바일: `cd apps/mobile && flutter test`.

---

### Task 1: sim A2 — 힐 대상 K=2 상한

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/battle_config.dart` (효과 블록에 상수 1개)
- Modify: `apps/mobile/lib/features/battle/sim/effects.dart:16-29` (`applyPeriodicEffects` 교체)
- Test: `apps/mobile/test/battle/effects_test.dart`

**Interfaces:**
- Consumes: `BattleConfig.healPerSecK/tickRate/auraRadius`(무변경), `Entity`(hp/maxHp/owner/isAlive/isStructure/id — 무변경).
- Produces: `applyPeriodicEffects(List<Entity> ordered)` 시그니처 무변경(호출부 무수정). 신규 상수 `BattleConfig.healMaxTargets`.

- [ ] **Step 1: 실패 테스트 추가** — `effects_test.dart`의 healAura 그룹에 추가(기존 테스트의 엔티티 생성 헬퍼 패턴을 따를 것 — 파일을 읽고 기존 스타일대로 작성):

```dart
    test('A2: 손상 3기 중 최저 hp 2기만 회복(K=healMaxTargets)', () {
      // 힐러(만피) + 손상 아군 3기(hp 10/20/30) 전부 반경 내
      // → 틱 후 hp 10·20 두 기만 +heal, hp 30은 그대로
    });

    test('A2: full-HP 아군은 슬롯을 소비하지 않는다', () {
      // 만피 2기 + 손상 1기 → 손상 1기가 회복(만피가 슬롯을 먹지 않음)
    });

    test('A2: hp 동률은 id 오름차순 타이브레이크', () {
      // 동일 hp 손상 3기(id 1,2,3) → id 1,2만 회복
    });
```

각 테스트는 위 주석의 시나리오를 실제 Entity 배열로 구성하고 `applyPeriodicEffects` 1회 호출 후 hp를 단언한다(heal 기대값 = `special * BattleConfig.healPerSecK / BattleConfig.tickRate` 정확 계산). 기존 "교환법칙" 성 테스트가 다중 대상 전제라 깨지면 **단일 힐러 clamp 검증으로 재규정**(스펙 §A2 — 삭제가 아니라 재규정).

- [ ] **Step 2: 실패 확인** — Run: `cd apps/mobile && flutter test test/battle/effects_test.dart`
  Expected: 신규 3개 FAIL(현 구현은 반경 내 전원 회복)

- [ ] **Step 3: 구현** — `battle_config.dart` 효과 블록에 추가:

```dart
  static const int healMaxTargets = 2; // A2: 틱당 힐 대상 상한(최저 hp K명) — ×N 무한 지탱 차단
```

`effects.dart`의 `applyPeriodicEffects` 전체 교체:

```dart
/// periodic 효과(매 틱) — healAura. id순 호출 전제.
/// A2: 힐러당 반경 내 손상(hp<maxHp) 아군 유닛 중 최저 hp K명만(동률 id 오름차순).
/// full-HP는 슬롯 미소비. 다중 힐러는 id순 순회로 결정적(앞 힐러 회복이 뒤 선정에 반영).
void applyPeriodicEffects(List<Entity> ordered) {
  for (final src in ordered) {
    if (!src.isAlive || src.effect != EffectId.healAura) continue;
    final heal = src.special * BattleConfig.healPerSecK / BattleConfig.tickRate;
    if (heal <= 0) continue;
    final candidates = <Entity>[
      for (final e in ordered)
        if (e.owner == src.owner && e.isAlive && !e.isStructure &&
            e.hp < e.maxHp &&
            e.pos.distanceTo(src.pos) <= BattleConfig.auraRadius)
          e
    ]..sort((a, b) {
        final c = a.hp.compareTo(b.hp);
        return c != 0 ? c : a.id.compareTo(b.id);
      });
    final k = candidates.length < BattleConfig.healMaxTargets
        ? candidates.length
        : BattleConfig.healMaxTargets;
    for (var i = 0; i < k; i++) {
      final e = candidates[i];
      e.hp = (e.hp + heal).clamp(0.0, e.maxHp); // 가산+clamp
    }
  }
}
```

- [ ] **Step 4: focused 통과** — Run: `cd apps/mobile && flutter test test/battle/effects_test.dart`
  Expected: PASS 전체

- [ ] **Step 5: 전체 스위트 + 파급 확인** — Run: `cd apps/mobile && flutter test`
  Expected: healAura 다중 대상을 전제한 테스트(컨트롤러 `healAmountsBetween` 계열·시나리오)가 있으면 FAIL 가능 → **시나리오가 K≤2 대상이면 무변경으로 통과해야 정상**, 3기+ 회복을 전제하면 A2 반영으로 기대값 갱신(파일·before→after를 보고서에 기록). `battle_golden_test.dart`는 무변경으로 통과해야 함 — 실패 시 BLOCKED 보고.

- [ ] **Step 6: Commit**

```bash
git add apps/mobile/lib/features/battle/sim/battle_config.dart apps/mobile/lib/features/battle/sim/effects.dart apps/mobile/test/battle/effects_test.dart
# Step 5 갱신 테스트 파일 있으면 함께 명시 staging
git commit -m "feat(effects): 힐 대상 K=2 상한(A2) — 최저hp·id 타이브레이크, full-HP 슬롯 미소비"
```

---

### Task 2: 프롬프트 "기능만 효과" 규율 v2

**Files:**
- Modify: `apps/backend/app/integrations/claude_card.py` (effect 분류 가이드 문자열)

**Interfaces:** 없음(문자열 치환, 시그니처 무변경).

- [ ] **Step 1: 가이드 교체** — `_PROMPT`에서 기존 가이드(연결된 리터럴 3줄):

```
effect는 물체 의미로 정확히 분류: explode=날카롭/위험/터질 것, shield=단단/보호/감싸는 것, healAura=음식·식물·치유, none=의미가 안 맞을 때. none도 흔하고 정상적인 결과다. 어떤 한 값으로도 몰지 말 것(healAura로도 none으로도 쏠리지 말고 물체대로). 
```

를 다음으로 교체(스펙 §c v2 원문, 끝 공백 포함):

```
effect는 물체의 기능으로만 분류한다 — 물성(단단함·날카로움·무거움·부드러움)은 이미 스탯 분배로 반영되므로 effect의 근거가 아니다. explode=폭발/분사/점화가 본성인 것(라이터·폭죽·스프레이). shield=몸을 지키는 것이 본래 기능인 것(방패·헬멧·갑옷). healAura=그 자체가 먹거리·생명·치유인 것(음식·식물·약). 담거나 나르는 물체(컵·병·그릇·가방·캐리어·케이스)는 내용물이 아니라 용기다 → none. 단단하기만 한 물체(책·프라이팬)도 none. 대부분의 일상 물체는 none이 정상이다. 
```

- [ ] **Step 2: 프로그램 검증** — Run: `cd apps/backend && DEBUG=false .venv/bin/python -c "from app.integrations.claude_card import _PROMPT; assert '기능으로만 분류' in _PROMPT and '물체 의미로 정확히 분류' not in _PROMPT and _PROMPT.count('none이 정상이다') == 1; print('OK')"`
  Expected: `OK`

- [ ] **Step 3: 백엔드 전체 그린** — Run: `cd apps/backend && DEBUG=false .venv/bin/pytest -q`
  Expected: 168 passed(프롬프트는 테스트 미참조 문자열 — 실패 시 원인 규명)

- [ ] **Step 4: Commit**

```bash
git add apps/backend/app/integrations/claude_card.py
git commit -m "feat(prompt): effect 분류 '기능만 효과' 규율 v2 — 물성 이중반영 해소·none 복권"
```

---

## Self-Review 결과

- 스펙 커버리지: A2 선정 규칙·상수·재규정 원칙(T1), c v2 원문·검증(T2). b/d는 no-op(태스크 없음 정상). 통합 검증 3항목·렌더 백로그는 컨트롤러 직접 처리(코드 외).
- 타입 일관성: `healMaxTargets`(T1 정의·소비 동일 파일 쌍), `applyPeriodicEffects` 시그니처 무변경.
- 플레이스홀더: T1 Step 1 테스트가 시나리오 주석 형태이나 단언 대상(hp 정확값 계산식)과 구성 규칙을 명시 — 기존 파일 스타일 준수가 우선이라 의도적(구현 코드는 전문 제공).
