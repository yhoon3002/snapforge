# 전투 사이클 C (효과 ability 시스템) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. **inline+TDD**. C1~C4는 순수 sim(완전 TDD + 결정성 가드), C5 wiring + 순수 신호, C6 렌더 VFX(빌드+스모크, 시각 수동), C7 검증. Steps use checkbox (`- [ ]`).

**Goal:** ability 시스템(트리거 훅 모듈) + 대표 효과 3개(explode/healAura/shield). 순수 결정적 sim, purity/replay/golden 유지.

**Architecture:** `sim/effects.dart`가 트리거별 순수함수(periodic·on-death·on-deploy)와 공유 `applyDamage`(shield 흡수)를 제공, `_stepEntities`는 훅만 호출. 효과는 `special`에 선형 스케일(config 상수). 렌더는 F 선례대로 `EntitySnapshot` 읽기전용 출력(shieldHp·effect) + 순수 파생(healAmountsBetween)만 읽음.

**Tech Stack:** 순수 Dart sim, Flutter/Flame 렌더, `flutter_test`.

설계: `docs/superpowers/specs/2026-06-18-battle-effects-cycle-c-design.md`. 경로 `apps/mobile/` 기준. 브랜치: C1 전 `feat/battle-effects-cycle-c`(현재 main).

---

## File Structure
- `data/models/effect_id.dart`(신규, 순수) — `enum EffectId { none, explode, healAura, shield }`.
- `sim/unit_spec.dart` — EffectId import+re-export.
- `sim/entity.dart` — `int special`·`double shieldHp` 추가.
- `sim/combat.dart` — `applyDamage`(shield 흡수) + `applyAttack` 위임.
- `sim/effects.dart`(신규, 순수) — `applyPeriodicEffects`·`applyDeployEffect`·`resolveDeaths`·`CrownDelta`.
- `sim/battle_sim.dart` — periodic/death-trigger 페이즈·on-deploy 훅·스냅샷 2필드.
- `sim/battle_state.dart` — `EntitySnapshot` += `shieldHp`·`effect`.
- `sim/battle_config.dart` — 효과 상수.
- `battle_controller.dart` — `healAmountsBetween` + 위임.
- `render/battle_game.dart` — burst·heal숫자·shield버블·aura글로우.
- wiring: `data/models/game_models.dart`(OwnedCard.effect+re-export), `unit_adapter.dart`, `data/mock/mock_data.dart`.
- 테스트: `test/battle/effects_test.dart`(신규), `battle_vfx_signals_test.dart`(healAmountsBetween), `battle_controller_test.dart`(스냅샷 노출).

---

## Task 1: 브랜치 생성
- [ ] **Step 1**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git checkout -b feat/battle-effects-cycle-c
git branch --show-current
```
Expected: `feat/battle-effects-cycle-c`

---

## Task 2 (C1): 신호/상태 plumbing + applyDamage + effects 스텁 (컴파일 + 결정성 가드)

**Files:** Create `lib/data/models/effect_id.dart`, `lib/features/battle/sim/effects.dart`. Modify `unit_spec.dart`, `game_models.dart`, `entity.dart`, `combat.dart`, `battle_state.dart`, `battle_sim.dart`, `battle_config.dart`. Test `test/battle/effects_test.dart`.

- [ ] **Step 1: EffectId 이동**

Create `apps/mobile/lib/data/models/effect_id.dart`:
```dart
/// 효과 식별자(순수, 시뮬·UI 공용). 사이클 C 효과 ability.
enum EffectId { none, explode, healAura, shield }
```
`apps/mobile/lib/features/battle/sim/unit_spec.dart` 상단의 `enum EffectId { none }`(주석 포함 2줄) 삭제하고, import 추가 + re-export:
```dart
import '../../../data/models/card_element.dart';
import '../../../data/models/effect_id.dart';

export '../../../data/models/effect_id.dart' show EffectId;
```
(나머지 UnitSpec/DeckSpec 그대로 — `effect = EffectId.none` 기본값 유지.)

`apps/mobile/lib/data/models/game_models.dart`의 `export 'card_element.dart';` 아래에 추가:
```dart
export 'effect_id.dart';
```

- [ ] **Step 2: Entity에 special·shieldHp 추가**

`entity.dart`의 가변 상태 블록(`Vec2 facing;` 아래)에:
```dart
  int attackCooldownTicks;
  Vec2 facing;
  final int special; // 효과 세기 스케일 입력(0~100 예산 축)
  double shieldHp = 0; // 흡수 실드(shield 효과)
```
`Entity._` 생성자 파라미터에 `required this.special,` 추가(`required this.facing,` 다음). `Entity.unit` 팩토리 반환에 `special: spec.special,` 추가, `Entity.structure` 반환에 `special: 0,` 추가.

- [ ] **Step 3: applyDamage 실패 테스트**

Create `apps/mobile/test/battle/effects_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/combat.dart';
import 'package:snapforge/features/battle/sim/effects.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/data/models/effect_id.dart';

Entity _unit(int id, Owner owner, Vec2 pos,
        {EffectId effect = EffectId.none,
        int special = 20,
        int health = 100,
        CardElement element = CardElement.metal}) =>
    Entity.unit(
      id: id,
      owner: owner,
      pos: pos,
      spec: UnitSpec(
        cardId: 'u$id',
        element: element,
        attack: 10,
        health: health,
        speed: 20,
        special: special,
        cost: 2,
        effect: effect,
      ),
    );

void main() {
  test('applyDamage: 실드 우선 흡수 → hp, 사망 판정', () {
    final e = _unit(1, Owner.me, const Vec2(0, 0), health: 50);
    e.shieldHp = 30;
    expect(applyDamage(e, 20), isFalse); // 실드 30→10, hp 50
    expect(e.shieldHp, 10);
    expect(e.hp, 50);
    expect(applyDamage(e, 25), isFalse); // 실드 10흡수, 15 → hp 35
    expect(e.shieldHp, 0);
    expect(e.hp, 35);
    expect(applyDamage(e, 40), isTrue); // hp 35→0 사망
    expect(e.hp, 0);
  });
}
```

- [ ] **Step 4: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/effects_test.dart`
Expected: FAIL (`applyDamage`·`effects.dart` 미정의).

- [ ] **Step 5: combat.applyDamage + effects.dart 스텁 + config**

`combat.dart` 전체 교체:
```dart
import '../../../data/models/card_element.dart';
import 'entity.dart';

/// 1회 타격 피해 = 공격 × 타입 상성 배수.
double damageFor(Entity attacker, Entity defender) =>
    attacker.attackDamage * elementMultiplier(attacker.element, defender.element);

/// 피해 적용(실드 우선 흡수 → hp). 방어자 사망 시 dying + true.
/// combat·explode AoE 공통 진입점(실드 보편 적용).
bool applyDamage(Entity defender, double amount) {
  var dmg = amount;
  if (defender.shieldHp > 0) {
    final absorbed = dmg < defender.shieldHp ? dmg : defender.shieldHp;
    defender.shieldHp -= absorbed;
    dmg -= absorbed;
  }
  if (dmg <= 0) return false;
  defender.hp -= dmg;
  if (defender.hp <= 0) {
    defender.hp = 0;
    defender.state = EntityState.dying;
    return true;
  }
  return false;
}

/// 공격 = 상성 피해를 applyDamage로.
bool applyAttack(Entity attacker, Entity defender) =>
    applyDamage(defender, damageFor(attacker, defender));
```

Create `apps/mobile/lib/features/battle/sim/effects.dart`:
```dart
import '../../../data/models/effect_id.dart';
import 'battle_config.dart';
import 'battle_field.dart';
import 'combat.dart';
import 'entity.dart';

/// explode가 적 구조물 파괴 시 크라운 델타.
class CrownDelta {
  final int me;
  final int ai;
  const CrownDelta(this.me, this.ai);
  static const zero = CrownDelta(0, 0);
}

/// periodic 효과(매 틱) — healAura. id순 호출 전제.
void applyPeriodicEffects(List<Entity> ordered) {
  // C3에서 구현.
}

/// on-deploy 효과 — shield. 배치 직후 호출.
void applyDeployEffect(Entity deployed, List<Entity> entities) {
  // C2에서 구현.
}

/// on-death 효과 — explode. §3 동결·단일패스. 구조물 파괴 크라운 델타.
CrownDelta resolveDeaths(List<Entity> entities) {
  // C4에서 구현.
  return CrownDelta.zero;
}
```

`battle_config.dart`의 충돌 상수 아래에 추가:
```dart
  // 효과(사이클 C). 시작값(핫리로드 튜닝). special(0~100)에 선형 스케일.
  static const double explodeRadius = 45;
  static const double explodeDamageK = 1.2; // AoE = special × K
  static const double auraRadius = 60;
  static const double healPerSecK = 0.6; // healPerTick = special × K / tickRate
  static const double shieldRadius = 55;
  static const double shieldK = 2.0; // shield = special × K
```

- [ ] **Step 6: applyDamage 테스트 통과**

Run: `cd apps/mobile && flutter test test/battle/effects_test.dart`
Expected: PASS.

- [ ] **Step 7: EntitySnapshot 2필드 + sim 빌더 + 페이즈 훅 배선**

`battle_state.dart` 상단에 `import '../../../data/models/effect_id.dart';` 추가. `EntitySnapshot`에 필드 + 생성자 파라미터 추가(`facing` 다음):
```dart
  final Vec2 facing;
  final int? targetId;
  final int attackCooldownTicks;
  final double shieldHp; // 효과: 흡수 실드(렌더 버블)
  final EffectId effect; // 효과: 종류(렌더 explode 버스트·aura 글로우)
```
생성자에 `this.shieldHp = 0,` `this.effect = EffectId.none,` 추가(optional, 기존 생성처 무파손).

`battle_sim.dart`:
1) 상단 import에 `import 'effects.dart';` 추가.
2) state 빌더의 `EntitySnapshot(...)`에 `shieldHp: e.shieldHp,` `effect: e.effect,` 추가(`attackCooldownTicks` 다음).
3) `_stepEntities`의 `separateEntities(_entities);` 다음 줄에:
```dart
    // 2) periodic 효과(aura) — 전투 전 top-up
    applyPeriodicEffects(ordered);
```
4) 사망 제거(`_entities.removeWhere((e) => !e.isAlive);`) **직전**에:
```dart
    // 4) death-trigger(explode) — §3 동결·단일패스
    final crowns = resolveDeaths(_entities);
    _meCrowns += crowns.me;
    _aiCrowns += crowns.ai;
```
5) `_deployFor`의 `_entities.add(Entity.unit(...));` 를 캡처+훅으로 교체:
```dart
    final unit = Entity.unit(id: _nextId++, owner: owner, spec: spec, pos: pos);
    _entities.add(unit);
    applyDeployEffect(unit, _entities); // on-deploy 효과(shield)
```

- [ ] **Step 8: 컴파일 + 결정성 가드(스텁 무동작 → 무영향)**

Run: `cd apps/mobile && flutter analyze lib/features/battle lib/data && flutter test`
Expected: No issues; **전체 PASS**(골든·리플레이·순수성 — 스텁 no-op·shieldHp=0이라 기존과 동일 동작).

- [ ] **Step 9: 커밋**
```bash
cd apps/mobile
git add lib/data/models/effect_id.dart lib/data/models/game_models.dart lib/features/battle/sim/effects.dart lib/features/battle/sim/unit_spec.dart lib/features/battle/sim/entity.dart lib/features/battle/sim/combat.dart lib/features/battle/sim/battle_state.dart lib/features/battle/sim/battle_sim.dart lib/features/battle/sim/battle_config.dart test/battle/effects_test.dart
git commit -m "feat(battle): 효과 plumbing — EffectId 이동·Entity special/shieldHp·applyDamage(실드 흡수)·effects 훅 배선(스텁)"
```

---

## Task 3 (C2): shield (on-deploy + 자신+아군 stack)

**Files:** Modify `lib/features/battle/sim/effects.dart`, `test/battle/effects_test.dart`

- [ ] **Step 1: 실패 테스트**

`effects_test.dart`의 `main()` 안에 추가:
```dart
  test('shield on-deploy: 자신+반경내 아군에 stack, 적·반경밖 제외', () {
    final deployed =
        _unit(1, Owner.me, const Vec2(100, 100), effect: EffectId.shield, special: 20);
    final ally = _unit(2, Owner.me, const Vec2(120, 100)); // 반경 내
    final farAlly = _unit(3, Owner.me, const Vec2(400, 100)); // 반경 밖
    final enemy = _unit(4, Owner.ai, const Vec2(110, 100)); // 반경 내·적
    final all = [deployed, ally, farAlly, enemy];
    applyDeployEffect(deployed, all);
    final amt = 20 * BattleConfig.shieldK;
    expect(deployed.shieldHp, closeTo(amt, 1e-9));
    expect(ally.shieldHp, closeTo(amt, 1e-9));
    expect(farAlly.shieldHp, 0);
    expect(enemy.shieldHp, 0);
  });

  test('shield stack: 2회 부여=합(순서 무관)', () {
    final a =
        _unit(1, Owner.me, const Vec2(0, 0), effect: EffectId.shield, special: 10);
    final b =
        _unit(2, Owner.me, const Vec2(0, 0), effect: EffectId.shield, special: 30);
    final all = [a, b];
    applyDeployEffect(a, all);
    applyDeployEffect(b, all);
    // 같은 위치·같은 편 → 각자/서로 부여. a:+10K,b:+10K 후 a:+30K,b:+30K = 각 40K
    expect(a.shieldHp, closeTo(40 * BattleConfig.shieldK, 1e-9));
    expect(b.shieldHp, closeTo(40 * BattleConfig.shieldK, 1e-9));
  });

  test('shield: 아군 구조물 제외(유닛만)', () {
    final tower = Entity.structure(id: 9, spec: BattleField.towersFor(Owner.me).first);
    final deployed = _unit(1, Owner.me, Vec2(tower.pos.x, tower.pos.y),
        effect: EffectId.shield, special: 20);
    applyDeployEffect(deployed, [deployed, tower]);
    expect(deployed.shieldHp, closeTo(20 * BattleConfig.shieldK, 1e-9)); // 자신(유닛) O
    expect(tower.shieldHp, 0); // 구조물 X
  });
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/effects_test.dart`
Expected: FAIL(shieldHp 0 — applyDeployEffect 미구현).

- [ ] **Step 3: 구현**

`effects.dart`의 `applyDeployEffect` 교체:
```dart
void applyDeployEffect(Entity deployed, List<Entity> entities) {
  switch (deployed.effect) {
    case EffectId.shield:
      final amount = deployed.special * BattleConfig.shieldK;
      for (final e in entities) {
        // 아군 유닛만(구조물 제외 — 타워 버프로 수비 과강화 방지)
        if (e.owner != deployed.owner || !e.isAlive || e.isStructure) continue;
        if (e.pos.distanceTo(deployed.pos) > BattleConfig.shieldRadius) continue;
        e.shieldHp += amount; // stack(가산, 순서 무관)
      }
      break;
    case EffectId.none:
    case EffectId.explode:
    case EffectId.healAura:
      break;
  }
}
```

- [ ] **Step 4: 통과**

Run: `cd apps/mobile && flutter test test/battle/effects_test.dart`
Expected: PASS(applyDamage + shield 3개).

- [ ] **Step 5: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/sim/effects.dart test/battle/effects_test.dart
git commit -m "feat(battle): shield 효과 — on-deploy 자신+아군 흡수 실드(stack)"
```

---

## Task 4 (C3): healAura (periodic phase)

**Files:** Modify `lib/features/battle/sim/effects.dart`, `test/battle/effects_test.dart`

- [ ] **Step 1: 실패 테스트**
```dart
  test('healAura: 반경내 아군(자신포함) 회복·maxHp clamp, 적 제외', () {
    final src = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.healAura, special: 30, health: 100)
      ..hp = 50;
    final ally = _unit(2, Owner.me, const Vec2(120, 100), health: 100)..hp = 50;
    final far = _unit(3, Owner.me, const Vec2(400, 100), health: 100)..hp = 50;
    final enemy = _unit(4, Owner.ai, const Vec2(110, 100), health: 100)..hp = 50;
    applyPeriodicEffects([src, ally, far, enemy]);
    final heal = 30 * BattleConfig.healPerSecK / BattleConfig.tickRate;
    expect(src.hp, closeTo(50 + heal, 1e-9));
    expect(ally.hp, closeTo(50 + heal, 1e-9));
    expect(far.hp, 50);
    expect(enemy.hp, 50);
  });

  test('healAura: maxHp clamp + 2소스 교환법칙', () {
    final s1 = _unit(1, Owner.me, const Vec2(0, 0),
        effect: EffectId.healAura, special: 30, health: 100);
    final s2 = _unit(2, Owner.me, const Vec2(0, 0),
        effect: EffectId.healAura, special: 30, health: 100);
    final t = _unit(3, Owner.me, const Vec2(0, 0), health: 100)..hp = 99;
    applyPeriodicEffects([s1, s2, t]);
    expect(t.hp, 100); // 99 + 2*heal > maxHp → clamp
  });

  test('healAura: 아군 구조물 제외(유닛만)', () {
    final tower = Entity.structure(id: 9, spec: BattleField.towersFor(Owner.me).first)
      ..hp = 100;
    final src = _unit(1, Owner.me, Vec2(tower.pos.x, tower.pos.y),
        effect: EffectId.healAura, special: 30, health: 100)
      ..hp = 50;
    applyPeriodicEffects([src, tower]);
    final heal = 30 * BattleConfig.healPerSecK / BattleConfig.tickRate;
    expect(src.hp, closeTo(50 + heal, 1e-9)); // 자신(유닛) O
    expect(tower.hp, 100); // 구조물 X
  });
```

- [ ] **Step 2: 실패 확인** — `cd apps/mobile && flutter test test/battle/effects_test.dart` → FAIL.

- [ ] **Step 3: 구현**

`effects.dart`의 `applyPeriodicEffects` 교체:
```dart
void applyPeriodicEffects(List<Entity> ordered) {
  for (final src in ordered) {
    if (!src.isAlive || src.effect != EffectId.healAura) continue;
    final heal = src.special * BattleConfig.healPerSecK / BattleConfig.tickRate;
    if (heal <= 0) continue;
    for (final e in ordered) {
      // 아군 유닛만(구조물 제외)
      if (e.owner != src.owner || !e.isAlive || e.isStructure) continue;
      if (e.pos.distanceTo(src.pos) > BattleConfig.auraRadius) continue;
      e.hp = (e.hp + heal).clamp(0.0, e.maxHp); // 가산+clamp(교환법칙)
    }
  }
}
```

- [ ] **Step 4: 통과** — `cd apps/mobile && flutter test test/battle/effects_test.dart` → PASS.

- [ ] **Step 5: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/sim/effects.dart test/battle/effects_test.dart
git commit -m "feat(battle): healAura 효과 — periodic 아군 회복(maxHp clamp, 교환법칙)"
```

---

## Task 5 (C4): explode (death-trigger, §3 동결·단일패스·크라운)

**Files:** Modify `lib/features/battle/sim/effects.dart`, `test/battle/effects_test.dart`

- [ ] **Step 1: 실패 테스트 (연쇄 없음 핵심 포함)**
```dart
  test('explode 단일패스(연쇄 없음): AoE로 죽은 폭발유닛은 안 터짐', () {
    // A(me,explode,hp=0=전투사망) → AoE가 B(ai,explode) 죽임. C(me)는 A 반경밖·B 반경안.
    final a = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.explode, special: 50)
      ..hp = 0;
    final b = _unit(2, Owner.ai, const Vec2(140, 100),
        effect: EffectId.explode, special: 50, health: 30);
    final c = _unit(3, Owner.me, const Vec2(175, 100), health: 100);
    final crowns = resolveDeaths([a, b, c]);
    expect(b.hp, lessThanOrEqualTo(0)); // A가 B 처치(dist40<45, dmg60>30)
    expect(c.hp, 100); // B가 안 터져 C 무손상(연쇄 없음)
    expect(crowns.me, 0);
    expect(crowns.ai, 0);
  });

  test('explode: 반경내 적 유닛 피해 + 구조물 파괴 크라운', () {
    final a = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.explode, special: 50)
      ..hp = 0;
    final enemyUnit = _unit(2, Owner.ai, const Vec2(120, 100), health: 100);
    final tower = Entity.structure(
        id: 9, spec: BattleField.towersFor(Owner.ai).first)
      ..hp = 5;
    final a2 = _unit(3, Owner.me, Vec2(tower.pos.x, tower.pos.y),
        effect: EffectId.explode, special: 50)
      ..hp = 0;
    final crowns = resolveDeaths([a, enemyUnit, a2, tower]);
    expect(enemyUnit.hp, lessThan(100)); // 피해
    expect(tower.hp, lessThanOrEqualTo(0)); // 파괴
    expect(crowns.me, 1); // me 폭발이 ai 구조물 파괴
  });

  test('explode AoE에 elementMultiplier 적용(typed, 공격과 일관)', () {
    // metal 폭발 vs organic 적 → 1.3배
    final a = _unit(1, Owner.me, const Vec2(100, 100),
        effect: EffectId.explode, special: 50, element: CardElement.metal)
      ..hp = 0;
    final org = _unit(2, Owner.ai, const Vec2(120, 100),
        health: 1000, element: CardElement.organic);
    resolveDeaths([a, org]);
    final expected = 50 * BattleConfig.explodeDamageK * 1.3;
    expect(1000 - org.hp, closeTo(expected, 1e-6));
  });
```

- [ ] **Step 2: 실패 확인** — `cd apps/mobile && flutter test test/battle/effects_test.dart` → FAIL.

- [ ] **Step 3: 구현 (§3 동결, typed)**

`effects.dart` 상단 import에 `import '../../../data/models/card_element.dart';` 추가(elementMultiplier용). `resolveDeaths` 교체:
```dart
CrownDelta resolveDeaths(List<Entity> entities) {
  // §3: 이번 컷의 폭발 사망자만 **먼저 동결**(AoE로 죽는 유닛은 미포함 = 연쇄 없음).
  final victims = <Entity>[
    for (final e in entities)
      if (e.hp <= 0 && e.effect == EffectId.explode) e
  ]..sort((a, b) => a.id.compareTo(b.id));
  var me = 0, ai = 0;
  for (final v in victims) {
    final base = v.special * BattleConfig.explodeDamageK;
    if (base <= 0) continue;
    for (final e in entities) {
      if (e.owner == v.owner || !e.isAlive) continue; // 적·생존만(friendly fire 없음)
      if (e.pos.distanceTo(v.pos) > BattleConfig.explodeRadius) continue;
      // typed: 공격과 일관되게 elementMultiplier 적용
      final died = applyDamage(e, base * elementMultiplier(v.element, e.element));
      if (died && e.isStructure) {
        if (v.owner == Owner.me) {
          me++;
        } else {
          ai++;
        }
      }
    }
  }
  return CrownDelta(me, ai);
}
```

- [ ] **Step 4: 통과 + 결정성 가드** — Run: `cd apps/mobile && flutter test`
Expected: effects 8개 + **전체 PASS**(골든·리플레이·순수성 — 효과 보유 엔티티 없는 시나리오 무영향).

- [ ] **Step 5: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/sim/effects.dart test/battle/effects_test.dart
git commit -m "feat(battle): explode 효과 — on-death AoE(§3 동결·단일패스·구조물 크라운)"
```

---

## Task 6 (C5): wiring(OwnedCard.effect+adapter+mock) + healAmountsBetween

**Files:** Modify `lib/data/models/game_models.dart`, `lib/features/battle/unit_adapter.dart`, `lib/data/mock/mock_data.dart`, `lib/features/battle/battle_controller.dart`. Test `test/battle/battle_vfx_signals_test.dart`, `test/battle/battle_controller_test.dart`.

- [ ] **Step 1: OwnedCard.effect**

`game_models.dart`의 `OwnedCard` 필드에 `final EffectId effect;` 추가(`final String effectDesc;` 아래), 생성자에 `this.effect = EffectId.none,` 추가(required 블록 끝, optional). (game_models는 Step C1에서 effect_id re-export 중 → EffectId 스코프 OK.)

- [ ] **Step 2: 어댑터 매핑**

`unit_adapter.dart`의 `toUnitSpec`에 `effect: c.effect,` 추가(`cost: c.deckCost,` 다음).

- [ ] **Step 3: mock 카드 3장에 효과 배정**

`mock_data.dart`의 `mockCollection`에서 서로 다른 3장에 `effect:` 추가 — `effectDesc` 뒤에 콤마+필드. 권장(special 높은 카드 우선):
- 한 장: `effect: EffectId.explode` (예: 폭탄/배터리류).
- 한 장: `effect: EffectId.healAura` (effectName '회복' 카드).
- 한 장: `effect: EffectId.shield` (방패류).
예시(회복 카드):
```dart
      effectName: '회복',
      effectDesc: '...',
      effect: EffectId.healAura),
```
(`import` 없이 가능 — mock_data가 game_models 통해 EffectId 노출. 안 되면 `mock_data.dart` 상단에 `import '../models/effect_id.dart';` 추가.)

- [ ] **Step 4: healAmountsBetween 실패 테스트**

`test/battle/battle_vfx_signals_test.dart`의 `main()`에 추가(파일 상단 import에 `effect_id`는 불필요 — `_snap`은 effect 미사용; healAmountsBetween만 검증):
```dart
  test('healAmountsBetween: hp 증가분만 양수로', () {
    final prev = [_snap(1, cd: 0, hp: 50), _snap(2, cd: 0, hp: 50)];
    final cur = [_snap(1, cd: 0, hp: 70), _snap(2, cd: 0, hp: 50)];
    final h = healAmountsBetween(prev: prev, current: cur);
    expect(h[1], closeTo(20, 1e-9));
    expect(h.containsKey(2), isFalse);
  });
```

- [ ] **Step 5: 실패 확인** — `cd apps/mobile && flutter test test/battle/battle_vfx_signals_test.dart` → FAIL(healAmountsBetween 미정의).

- [ ] **Step 6: healAmountsBetween + 위임 구현**

`battle_controller.dart`의 `damageAmountsBetween` 아래에 추가:
```dart
/// 순수: 이번 스텝 hp 증가분({id: gain}). 회복 "+X" 렌더용(damageAmountsBetween 역).
Map<int, double> healAmountsBetween({
  required List<EntitySnapshot> prev,
  required List<EntitySnapshot> current,
}) {
  final prevHp = {for (final e in prev) e.id: e.hp};
  final out = <int, double>{};
  for (final e in current) {
    final ph = prevHp[e.id];
    if (ph != null && e.hp > ph) out[e.id] = e.hp - ph;
  }
  return out;
}
```
컨트롤러 클래스 안 `damageAmountsThisStep()` 아래에:
```dart
  /// 이번 스텝 회복량({id: gain}) — 렌더 +X용.
  Map<int, double> healAmountsThisStep() =>
      healAmountsBetween(prev: _prev.entities, current: _current.entities);
```

- [ ] **Step 7: 통과 + 스냅샷 노출 테스트**

`test/battle/battle_controller_test.dart`에 추가(상단 import에 `import 'package:snapforge/data/models/effect_id.dart';` 필요 시):
```dart
  test('스냅샷 effect·shieldHp 노출(기본값 none/0)', () {
    final c = _ctrl();
    c.advance(1 / 30);
    final any = c.state.entities.first;
    expect(any.effect, isA<EffectId>());
    expect(any.shieldHp, isA<double>());
  });
```

Run: `cd apps/mobile && flutter test test/battle/battle_vfx_signals_test.dart test/battle/battle_controller_test.dart && flutter analyze lib/data lib/features/battle`
Expected: PASS; No issues.

- [ ] **Step 8: 커밋**
```bash
cd apps/mobile
git add lib/data/models/game_models.dart lib/features/battle/unit_adapter.dart lib/data/mock/mock_data.dart lib/features/battle/battle_controller.dart test/battle/battle_vfx_signals_test.dart test/battle/battle_controller_test.dart
git commit -m "feat(battle): 효과 wiring(OwnedCard.effect·adapter·mock) + healAmountsThisStep"
```

---

## Task 7 (C6): 렌더 VFX — explode 버스트·heal +X·shield 버블·aura 글로우 (틱 게이트)

**Files:** Modify `lib/features/battle/render/battle_game.dart`

- [ ] **Step 1: VFX 상태 클래스 + 필드**

`battle_game.dart` 파일 끝(`_DamageNumber` 아래)에 `_Burst` 추가:
```dart
/// 렌더 전용 폭발 버스트(확장 링).
class _Burst {
  static const double duration = 0.4;
  final double x, y;
  double age = 0;
  _Burst(this.x, this.y);
}
```
`_DamageNumber`에 색·부호 일반화 — 클래스 교체:
```dart
class _DamageNumber {
  static const double duration = 0.8;
  final double x, y;
  final int amount;
  final bool heal; // true=초록 +X(회복), false=흰 -X(피해)
  double age = 0;
  _DamageNumber(this.x, this.y, this.amount, {this.heal = false});
}
```
BattleGame 필드(`_damageNumbers` 아래)에:
```dart
  final List<_Burst> _bursts = [];
```

- [ ] **Step 2: 틱 게이트 블록에 burst·heal 스폰 추가**

`update()`의 틱 게이트(`if (curTick != _lastVfxTick) { ... }`) 안, `damageAmountsThisStep().forEach(...)` 다음에:
```dart
      // explode 사망 → 버스트
      for (final id in controller.removedThisStep()) {
        final e = prevSnap[id];
        if (e != null && e.effect == EffectId.explode) {
          _bursts.add(_Burst(e.pos.x, e.pos.y));
        }
      }
      // 회복 → 초록 +X
      controller.healAmountsThisStep().forEach((id, amt) {
        final e = snap[id] ?? prevSnap[id];
        if (e != null && amt >= 1) {
          _damageNumbers.add(_DamageNumber(e.pos.x, e.pos.y, amt.round(), heal: true));
        }
      });
```
에이징 구역(`_damageNumbers.removeWhere(...)` 다음)에:
```dart
    for (final b in _bursts) {
      b.age += dt;
    }
    _bursts.removeWhere((b) => b.age >= _Burst.duration);
```
(상단 import에 `import '../../../data/models/effect_id.dart';` 추가 — `EffectId.explode` 참조용. 이미 game_models 통해 노출되면 생략 가능하나 명시 권장.)

- [ ] **Step 3: render()에 그리기 호출**

`_drawDamageNumbers(canvas, vp);` 다음:
```dart
    _drawBursts(canvas, vp);
    _drawShields(canvas, vp);
```
(shield는 엔티티 위 오버레이라 entities 다음이 자연스러움 — 단순화 위해 여기 둠.)

- [ ] **Step 4: 그리기 메서드 + heal 색 분기**

`_drawDamageNumbers`의 색을 heal 분기로 교체(`color:` 줄):
```dart
            color: (n.heal ? const Color(0xFF49D17A) : Colors.white)
                .withValues(alpha: a),
```
그리고 텍스트를 `text: '${n.heal ? '+' : '-'}${n.amount}',` 로 교체.

`_drawDamageNumbers` 아래에 추가:
```dart
  void _drawBursts(Canvas canvas, BattleViewport vp) {
    for (final b in _bursts) {
      final prog = b.age / _Burst.duration;
      final a = (1 - prog).clamp(0.0, 1.0);
      final sc = vp.scaleAt(b.y);
      final ground = vp.logicalToScreen(Vec2(b.x, b.y));
      final c = Offset(ground.dx, ground.dy - 14 * sc);
      final rad = (8 + 38 * prog) * sc;
      canvas.drawCircle(
          c,
          rad,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 3.0 * sc
            ..color = const Color(0xFFFF8A3D).withValues(alpha: a));
      canvas.drawCircle(
          c, rad * 0.5, Paint()..color = const Color(0xFFFFC857).withValues(alpha: a * 0.5));
    }
  }

  void _drawShields(Canvas canvas, BattleViewport vp) {
    for (final e in controller.state.entities) {
      if (e.shieldHp <= 0) continue;
      final sc = vp.scaleAt(e.pos.y);
      final ground = vp.logicalToScreen(Vec2(e.pos.x, e.pos.y));
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      final c = Offset(ground.dx, ground.dy - r * 1.6);
      canvas.drawCircle(
          c,
          r * 1.35,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * sc
            ..color = const Color(0xFF6FE9FF).withValues(alpha: 0.7));
    }
  }
```
(선택 aura 글로우: 여유 시 `_drawEntities`에서 `e.effect==EffectId.healAura`면 빌보드 아래 연초록 반투명 원 추가. v1 생략 가능.)

- [ ] **Step 5: 분석 + 스모크**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test test/battle/battle_screen_test.dart`
Expected: No issues; 스모크 통과.

- [ ] **Step 6: 수동 확인(시뮬레이터)** — `flutter run`: 폭탄 유닛 사망 시 주황 버스트, 힐러 주변 아군에 초록 +X, 방패 유닛/아군에 청록 버블. 틱 게이트로 중복 없음. 수치(`_Burst.duration`·버블 반경·색)·effect별 카드 핫리로드 튠.

- [ ] **Step 7: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/render/battle_game.dart
git commit -m "feat(battle): 효과 VFX — explode 버스트·heal +X·shield 버블(틱 게이트, 렌더 전용)"
```

---

## Task 8 (C7): 전체 검증 + 수동 + CLAUDE.md

- [ ] **Step 1: 전체 테스트 + 분석**
Run: `cd apps/mobile && flutter test && flutter analyze lib/features/battle lib/data`
Expected: All pass(골든·리플레이·순수성 포함); No issues.

- [ ] **Step 2: 수동 플레이** — `flutter run`: 효과 3종 작동·가독성·재미 확인. 효과 보유 카드가 양 덱에 등장하는지. 수치 핫리로드 튠.

- [ ] **Step 3: CLAUDE.md 갱신** — `features/battle/` 설명에 효과 시스템(트리거 훅 `sim/effects.dart`: periodic/on-death/on-deploy + 공유 applyDamage[실드 흡수]; 효과 3개 explode/healAura/shield; special 선형 스케일; 스냅샷 읽기전용 `shieldHp`·`effect`; `healAmountsThisStep`; VFX 버스트·+X·버블) 추가. "다음 작업"에서 사이클 C 제거(완료), 효과 확장(20개)·폭발 연쇄(fast-follow)·생성아트 명시. `EffectId`가 `data/models/effect_id.dart`로 이동·re-export 기록. 커밋:
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md
git commit -m "docs: 전투 사이클 C(효과 ability) 완료 반영 (CLAUDE.md)"
```

---

## Self-Review 메모
- **스펙 커버리지:** §2 효과3개→C2/C3/C4(파라미터·special 스케일) / §3 결정성(explode 동결·heal+shield 교환법칙)→C4 동결 테스트·C2 stack·C3 clamp / §4 훅 모듈→effects.dart+applyDamage / §5 파이프라인 지점→C1 Step7 배선 / §6 새 상태·신호→C1(shieldHp·effect·special)+C5(healAmountsBetween) / §7 VFX→C6 / §8 wiring→C5 / §9 테스트→effects_test+vfx_signals+controller+결정성 가드.
- **결정성(필수):** explode `victims=[...].toList()` 동결 후 순회(변이 중 순회 없음, AoE-사망 미포함) — C4 Step3 + 연쇄없음 테스트(C 무손상). shield=`+=`(stack), heal=가산+clamp — 교환법칙.
- **타입 일관성:** `EffectId{none,explode,healAura,shield}` · `applyDamage(Entity,double)→bool` · `applyAttack`·`applyPeriodicEffects(List<Entity>)`·`applyDeployEffect(Entity,List)`·`resolveDeaths(List)→CrownDelta{me,ai}` · `Entity.special/shieldHp` · `EntitySnapshot.shieldHp/effect` · `healAmountsBetween`/`healAmountsThisStep` · 렌더 `_Burst`/`_DamageNumber{heal}`/`_drawBursts`/`_drawShields`. 정의·사용 일치.
- **불변:** sim tick 결정성·Commander·config 미변경 동작(스텁→채움, 효과는 추가 동작). 스냅샷 2필드·신호 read-only(F 동형). VFX 렌더 전용·틱 게이트(F `_lastVfxTick` 재사용).
- **플레이스홀더:** C1~C4 완전 TDD. C5 wiring 구체. C6 실제 렌더 코드(시각 수동). 빈 항목 없음.
- **범위:** C만(효과 3개+시스템). 확장·연쇄·액티브·경제·촬영 제외.
