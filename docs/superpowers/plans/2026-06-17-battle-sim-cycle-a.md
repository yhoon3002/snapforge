# 전투 시뮬 사이클 A (순수 코어) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 입력 기반·결정적이며 단위/골든 테스트로 검증되는 순수 Dart 전투 시뮬레이션 코어를 만든다(렌더·효과 제외). 헤드리스로 한 판(플레이어 덱 vs AI)이 전개·종료된다.

**Architecture:** `lib/features/battle/sim/`는 순수 Dart(`package:flutter` 금지). 고정 timestep `tick()`, 시드 RNG, 불변 `BattleState` 스냅샷. 레인 스코프 전방 타깃팅 + 구조물 타깃 순서(레인타워→킹)로 킹 수렴. 핸드는 RNG 없는 큐. 입력은 AI/사람/네트워크 공통 `BattleInput`.

**Tech Stack:** Dart(순수), `flutter_test`(테스트만). Flame 미사용.

설계 문서: `docs/superpowers/specs/2026-06-17-battle-sim-cycle-a-design.md`
상위 스펙: `docs/battle-phase1-spec.md`

작업 디렉터리: 모든 경로는 `apps/mobile/` 기준. 명령은 `cd apps/mobile` 후 실행. 브랜치: 구현 시작 전 `feat/battle-sim-cycle-a` 생성(현재 main).

---

## File Structure

순수 코어 (`apps/mobile/lib/features/battle/sim/`):
- `vec2.dart` — 불변 2D 벡터.
- `battle_rng.dart` — 시드 LCG RNG(32-bit, 결정적).
- `battle_config.dart` — 모든 튜닝 상수.
- `unit_spec.dart` — `UnitSpec`/`DeckSpec`/`EffectId`.
- `battle_field.dart` — `Owner`/`Lane`/`TowerSpec`/`BattleField`(필드·타워·레인 helper).
- `entity.dart` — `EntityState`/`Entity`(unit/structure 팩토리, 파생 전투값).
- `combat.dart` — `damageFor`/`applyAttack`.
- `targeting.dart` — 레인 스코프 타깃 획득 + 이동 스텝.
- `input.dart` — `BattleInput`/`DeployInput`.
- `battle_state.dart` — `EntitySnapshot`/`BattleResult`/`BattleState`(+`debugAsciiField`).
- `commander.dart` — `Commander` 인터페이스.
- `ai_commander.dart` — `AiCommander`.
- `battle_sim.dart` — `BattleSim`(월드·applyInput·tick·state·result).
- `battle_runner.dart` — `BattleRunner`(sim+commanders 구동).

공용 추출:
- `apps/mobile/lib/data/models/card_element.dart` — `CardElement` enum + `elementMultiplier` (game_models에서 추출).
- `apps/mobile/lib/data/models/game_models.dart` — `CardElement` 정의 제거 + `card_element.dart` import/export.

테스트 (`apps/mobile/test/battle/`): 모듈별 단위 + 골든/리플레이 + 순수성 가드.

---

## Task 1: 브랜치 생성

**Files:** 없음(git)

- [ ] **Step 1: 피처 브랜치 생성**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git checkout -b feat/battle-sim-cycle-a
git branch --show-current
```
Expected: `feat/battle-sim-cycle-a`

---

## Task 2: CardElement 추출 (순수)

`game_models.dart`의 `CardElement`를 순수 파일로 옮기고 타입 배수 함수를 추가. 기존 import 사용처는 export로 무수정 유지.

**Files:**
- Create: `apps/mobile/lib/data/models/card_element.dart`
- Modify: `apps/mobile/lib/data/models/game_models.dart`
- Test: `apps/mobile/test/battle/card_element_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/card_element_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/card_element.dart';

void main() {
  group('elementMultiplier', () {
    test('상성 우위는 1.3 (금속→유기물 등 순환)', () {
      expect(elementMultiplier(CardElement.metal, CardElement.organic), 1.3);
      expect(elementMultiplier(CardElement.organic, CardElement.liquid), 1.3);
      expect(elementMultiplier(CardElement.liquid, CardElement.electronic), 1.3);
      expect(elementMultiplier(CardElement.electronic, CardElement.mineral), 1.3);
      expect(elementMultiplier(CardElement.mineral, CardElement.metal), 1.3);
    });
    test('상성 열위는 0.8', () {
      expect(elementMultiplier(CardElement.organic, CardElement.metal), 0.8);
      expect(elementMultiplier(CardElement.metal, CardElement.mineral), 0.8);
    });
    test('그 외(동일·비순환)는 1.0', () {
      expect(elementMultiplier(CardElement.metal, CardElement.metal), 1.0);
      expect(elementMultiplier(CardElement.metal, CardElement.electronic), 1.0);
    });
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/card_element_test.dart`
Expected: FAIL — `card_element.dart` 없음.

- [ ] **Step 3: card_element.dart 생성**

`apps/mobile/lib/data/models/card_element.dart`:
```dart
/// 카드 원소 타입. 순수 Dart(시뮬·UI 공용). UI 색/라벨 헬퍼는 game_models.dart에 둔다.
enum CardElement { metal, organic, liquid, electronic, mineral }

/// 타입 상성 배수. 금속>유기물>액체>전자>광물>금속(단일 순환).
/// 유리 1.3 / 불리 0.8 / 그 외 1.0.
double elementMultiplier(CardElement attacker, CardElement defender) {
  const beats = <CardElement, CardElement>{
    CardElement.metal: CardElement.organic,
    CardElement.organic: CardElement.liquid,
    CardElement.liquid: CardElement.electronic,
    CardElement.electronic: CardElement.mineral,
    CardElement.mineral: CardElement.metal,
  };
  if (beats[attacker] == defender) return 1.3;
  if (beats[defender] == attacker) return 0.8;
  return 1.0;
}
```

- [ ] **Step 4: game_models.dart에서 enum 제거 + import/export**

`apps/mobile/lib/data/models/game_models.dart` 최상단 `import 'package:flutter/material.dart';` 아래에 추가:
```dart
import 'card_element.dart';
export 'card_element.dart';
```
그리고 기존 `enum CardElement { metal, organic, liquid, electronic, mineral }` 줄(3행 부근)을 **삭제**한다. (나머지 `colorForElement`/`labelForElement`/모델들은 그대로 — 이제 import된 `CardElement`를 사용.)

- [ ] **Step 5: 추출 테스트 + 기존 스위트 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/card_element_test.dart && flutter test`
Expected: 신규 PASS, 그리고 전체(덱 빌더 등) 여전히 PASS — 기존 코드는 export로 `CardElement`를 동일하게 본다.

- [ ] **Step 6: analyze + 커밋**

```bash
cd apps/mobile
flutter analyze lib/data/models/card_element.dart lib/data/models/game_models.dart
git add lib/data/models/card_element.dart lib/data/models/game_models.dart test/battle/card_element_test.dart
git commit -m "refactor: CardElement 순수 파일 추출 + elementMultiplier(타입 배수)"
```
Expected: analyze No issues; 커밋 완료.

---

## Task 3: Vec2 (순수 2D 벡터)

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/vec2.dart`
- Test: `apps/mobile/test/battle/vec2_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/vec2_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

void main() {
  test('덧셈/뺄셈/스케일', () {
    expect(const Vec2(1, 2) + const Vec2(3, 4), const Vec2(4, 6));
    expect(const Vec2(3, 4) - const Vec2(1, 1), const Vec2(2, 3));
    expect(const Vec2(2, 3).scale(2), const Vec2(4, 6));
  });
  test('거리/길이', () {
    expect(const Vec2(0, 0).distanceTo(const Vec2(3, 4)), 5);
    expect(const Vec2(3, 4).length, 5);
  });
  test('정규화: 길이 1, 영벡터는 0', () {
    final n = const Vec2(0, 5).normalized();
    expect(n.x, 0);
    expect(n.y, closeTo(1, 1e-9));
    expect(const Vec2(0, 0).normalized(), const Vec2(0, 0));
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/vec2_test.dart`
Expected: FAIL — `vec2.dart` 없음.

- [ ] **Step 3: vec2.dart 구현**

`apps/mobile/lib/features/battle/sim/vec2.dart`:
```dart
import 'dart:math' as math;

/// 순수 불변 2D 벡터(Flutter Offset 대체 — 시뮬 순수성 유지).
class Vec2 {
  final double x;
  final double y;
  const Vec2(this.x, this.y);

  Vec2 operator +(Vec2 o) => Vec2(x + o.x, y + o.y);
  Vec2 operator -(Vec2 o) => Vec2(x - o.x, y - o.y);
  Vec2 scale(double s) => Vec2(x * s, y * s);

  double get length => math.sqrt(x * x + y * y);
  double distanceTo(Vec2 o) => (this - o).length;

  Vec2 normalized() {
    final l = length;
    return l == 0 ? const Vec2(0, 0) : Vec2(x / l, y / l);
  }

  @override
  bool operator ==(Object other) =>
      other is Vec2 && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() => 'Vec2($x, $y)';
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/vec2_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/vec2.dart test/battle/vec2_test.dart
git commit -m "feat(battle): 순수 Vec2 2D 벡터"
```

---

## Task 4: BattleRng (시드 결정적 RNG)

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/battle_rng.dart`
- Test: `apps/mobile/test/battle/battle_rng_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_rng_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_rng.dart';

void main() {
  test('같은 시드 → 같은 수열(결정적/재현)', () {
    final a = BattleRng(42);
    final b = BattleRng(42);
    for (var i = 0; i < 100; i++) {
      expect(a.nextInt(1000), b.nextInt(1000));
    }
  });
  test('다른 시드 → 다른 수열(첫 값 기준)', () {
    expect(BattleRng(1).nextInt(1 << 20) == BattleRng(2).nextInt(1 << 20),
        isFalse);
  });
  test('nextInt 범위 [0, max)', () {
    final r = BattleRng(7);
    for (var i = 0; i < 1000; i++) {
      final v = r.nextInt(3);
      expect(v, inInclusiveRange(0, 2));
    }
  });
  test('nextDouble 범위 [0,1)', () {
    final r = BattleRng(7);
    for (var i = 0; i < 1000; i++) {
      final v = r.nextDouble();
      expect(v, inInclusiveRange(0, 1));
      expect(v < 1, isTrue);
    }
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_rng_test.dart`
Expected: FAIL — `battle_rng.dart` 없음.

- [ ] **Step 3: battle_rng.dart 구현**

`apps/mobile/lib/features/battle/sim/battle_rng.dart`:
```dart
/// 시드 기반 결정적 RNG(32-bit LCG, Numerical Recipes 계수).
/// VM·web 모두 동일 결과(32-bit 마스킹). wall-clock/실난수 금지 — 시뮬 결정성 보장.
class BattleRng {
  int _state;
  BattleRng(int seed) : _state = seed & 0xFFFFFFFF;

  int _next() {
    _state = (1664525 * _state + 1013904223) & 0xFFFFFFFF;
    return _state;
  }

  /// [0, maxExclusive) 정수. maxExclusive > 0.
  int nextInt(int maxExclusive) => _next() % maxExclusive;

  /// [0, 1) 실수.
  double nextDouble() => _next() / 0x100000000;
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_rng_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/battle_rng.dart test/battle/battle_rng_test.dart
git commit -m "feat(battle): 시드 결정적 RNG(BattleRng)"
```

---

## Task 5: BattleConfig + UnitSpec

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/battle_config.dart`
- Create: `apps/mobile/lib/features/battle/sim/unit_spec.dart`
- Test: `apps/mobile/test/battle/battle_config_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_config_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/data/models/card_element.dart';

void main() {
  test('핵심 상수 시작값', () {
    expect(BattleConfig.tickRate, 30);
    expect(BattleConfig.matchDurationTicks, 5400);
    expect(BattleConfig.energyMax, 10.0);
    expect(BattleConfig.handSize, 4);
    expect(BattleConfig.laneX.length, 3);
  });
  test('불변식: aggro 반경 < 레인 간격, aggro >= 공격 사거리', () {
    expect(BattleConfig.aggroRadius, lessThan(BattleConfig.laneSpacing));
    expect(BattleConfig.aggroRadius,
        greaterThanOrEqualTo(BattleConfig.unitAttackRange));
  });
  test('UnitSpec 기본 effect는 none', () {
    const u = UnitSpec(
        cardId: 'x',
        element: CardElement.metal,
        attack: 25,
        health: 25,
        speed: 25,
        special: 25,
        cost: 2);
    expect(u.effect, EffectId.none);
    expect(u.cost, 2);
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_config_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: battle_config.dart 구현**

`apps/mobile/lib/features/battle/sim/battle_config.dart`:
```dart
/// 전투 시뮬 튜닝 상수 일원화. 모두 시작값(튜닝 대상). 순수 Dart.
class BattleConfig {
  // 시간
  static const int tickRate = 30; // ticks/sec
  static const int matchDurationTicks = 5400; // 180s

  // 에너지
  static const double energyStart = 5.0;
  static const double energyRegenPerTick = 1.0 / tickRate; // +1/s
  static const double energyMax = 10.0;

  // 핸드/덱
  static const int handSize = 4;

  // 필드
  static const double fieldW = 360;
  static const double fieldH = 640;
  static const List<double> laneX = [72, 180, 288]; // 좌/중/우
  static const double laneSpacing = 108; // laneX[1]-laneX[0]
  static const double riverY = 320; // fieldH/2
  static const double meSpawnY = 336; // 강 바로 뒤(me 진영)
  static const double aiSpawnY = 304; // 강 바로 뒤(ai 진영)

  // 전투(스탯→값)
  static const double moveBase = 8; // units/sec
  static const double moveK = 0.6;
  static const double atkBaseSeconds = 1.2;
  static const double atkSpeedK = 40;
  static const double unitAttackRange = 22;
  static const double aggroRadius = 80; // < laneSpacing, >= unitAttackRange

  // 타워(스탯 100예산과 별개)
  static const double kingHp = 600;
  static const double kingAttack = 20;
  static const double kingRange = 90;
  static const int kingAttackIntervalTicks = 30;
  static const double laneTowerHp = 360;
  static const double laneTowerAttack = 18;
  static const double laneTowerRange = 80;
  static const int laneTowerAttackIntervalTicks = 33;

  // 도달 판정 epsilon
  static const double reachEpsilon = 1.0;
}
```

- [ ] **Step 4: unit_spec.dart 구현**

`apps/mobile/lib/features/battle/sim/unit_spec.dart`:
```dart
import '../../../data/models/card_element.dart';

/// 효과 식별자. 사이클 A는 none만 사용(효과 ability는 사이클 C).
enum EffectId { none }

/// 시뮬 입력 계약(순수). OwnedCard→UnitSpec 어댑터는 사이클 B.
class UnitSpec {
  final String cardId;
  final CardElement element;
  final int attack;
  final int health;
  final int speed;
  final int special;
  final int cost; // 배치 에너지 비용 = deckCost(1~4)
  final EffectId effect;
  const UnitSpec({
    required this.cardId,
    required this.element,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
    required this.cost,
    this.effect = EffectId.none,
  });
}

/// 한 진영의 덱(배치 후보 8장). 핸드 큐의 소스.
class DeckSpec {
  final List<UnitSpec> cards;
  const DeckSpec(this.cards);
}
```

- [ ] **Step 5: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_config_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 6: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/battle_config.dart lib/features/battle/sim/unit_spec.dart test/battle/battle_config_test.dart
git commit -m "feat(battle): BattleConfig 상수 + UnitSpec/DeckSpec/EffectId"
```

---

## Task 6: BattleField (필드·타워·레인)

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/battle_field.dart`
- Test: `apps/mobile/test/battle/battle_field_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_field_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

void main() {
  test('레인 center-x', () {
    expect(BattleField.laneCenterX(Lane.left), 72);
    expect(BattleField.laneCenterX(Lane.center), 180);
    expect(BattleField.laneCenterX(Lane.right), 288);
  });
  test('enemyOf', () {
    expect(BattleField.enemyOf(Owner.me), Owner.ai);
    expect(BattleField.enemyOf(Owner.ai), Owner.me);
  });
  test('배치구역: me는 강 이남(y>river), ai는 이북', () {
    expect(BattleField.inDeployZone(Owner.me, const Vec2(180, 400)), isTrue);
    expect(BattleField.inDeployZone(Owner.me, const Vec2(180, 100)), isFalse);
    expect(BattleField.inDeployZone(Owner.ai, const Vec2(180, 100)), isTrue);
  });
  test('타워: 진영당 킹1 + 레인타워2(좌/우)', () {
    final t = BattleField.towersFor(Owner.ai);
    expect(t.length, 3);
    expect(t.where((s) => s.isKing).length, 1);
    final king = t.firstWhere((s) => s.isKing);
    expect(king.pos, const Vec2(180, 48)); // ai 후방 중앙
  });
  test('me 킹은 하단, ai 킹은 상단', () {
    expect(BattleField.kingPos(Owner.ai), const Vec2(180, 48));
    expect(BattleField.kingPos(Owner.me), const Vec2(180, 592));
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_field_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: battle_field.dart 구현**

`apps/mobile/lib/features/battle/sim/battle_field.dart`:
```dart
import 'battle_config.dart';
import 'vec2.dart';

enum Owner { me, ai }

enum Lane { left, center, right }

/// 타워 스폰 명세(BattleSim 초기화 시 구조물 엔티티 생성에 사용).
class TowerSpec {
  final Owner owner;
  final bool isKing;
  final Lane? lane; // 킹은 null
  final Vec2 pos;
  final double hp;
  final double attack;
  final double range;
  final int attackIntervalTicks;
  const TowerSpec({
    required this.owner,
    required this.isKing,
    required this.lane,
    required this.pos,
    required this.hp,
    required this.attack,
    required this.range,
    required this.attackIntervalTicks,
  });
}

/// 필드 기하·타워·레인 helper. 순수 정적 함수.
class BattleField {
  static double laneCenterX(Lane lane) => BattleConfig.laneX[lane.index];

  static Owner enemyOf(Owner o) => o == Owner.me ? Owner.ai : Owner.me;

  /// me는 강 이남(y>river), ai는 강 이북(y<river)에만 배치 가능.
  static bool inDeployZone(Owner o, Vec2 pos) => o == Owner.me
      ? pos.y > BattleConfig.riverY
      : pos.y < BattleConfig.riverY;

  /// 기본 스폰 위치(lane 중앙, 강 바로 뒤). depthY 지정 시 그 y.
  static Vec2 spawnPos(Owner o, Lane lane, {double? depthY}) => Vec2(
        laneCenterX(lane),
        depthY ?? (o == Owner.me ? BattleConfig.meSpawnY : BattleConfig.aiSpawnY),
      );

  static double _kingY(Owner o) =>
      o == Owner.ai ? 48 : BattleConfig.fieldH - 48;
  static double _laneTowerY(Owner o) =>
      o == Owner.ai ? 192 : BattleConfig.fieldH - 192;

  static Vec2 kingPos(Owner o) => Vec2(BattleConfig.laneX[1], _kingY(o));
  static Vec2 laneTowerPos(Owner o, Lane lane) =>
      Vec2(laneCenterX(lane), _laneTowerY(o));

  static List<TowerSpec> towersFor(Owner o) => [
        TowerSpec(
          owner: o,
          isKing: true,
          lane: null,
          pos: kingPos(o),
          hp: BattleConfig.kingHp,
          attack: BattleConfig.kingAttack,
          range: BattleConfig.kingRange,
          attackIntervalTicks: BattleConfig.kingAttackIntervalTicks,
        ),
        for (final lane in [Lane.left, Lane.right])
          TowerSpec(
            owner: o,
            isKing: false,
            lane: lane,
            pos: laneTowerPos(o, lane),
            hp: BattleConfig.laneTowerHp,
            attack: BattleConfig.laneTowerAttack,
            range: BattleConfig.laneTowerRange,
            attackIntervalTicks: BattleConfig.laneTowerAttackIntervalTicks,
          ),
      ];

  /// 레인 폴리라인(렌더/디버그용). 시뮬 이동은 구조물 타깃 순서로 실현(설계 §6 구현 노트).
  /// o가 적 킹으로 향하는 정점들: 좌/우=[적 레인타워, 적 킹], 중앙=[적 킹].
  static List<Vec2> laneWaypoints(Owner o, Lane lane) {
    final e = enemyOf(o);
    if (lane == Lane.center) return [kingPos(e)];
    return [laneTowerPos(e, lane), kingPos(e)];
  }
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_field_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/battle_field.dart test/battle/battle_field_test.dart
git commit -m "feat(battle): BattleField(필드·타워·레인 폴리라인)"
```

---

## Task 7: Entity (엔티티 + 파생 전투값)

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/entity.dart`
- Test: `apps/mobile/test/battle/entity_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/entity_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

UnitSpec _spec({int attack = 30, int health = 40, int speed = 20}) => UnitSpec(
      cardId: 'u',
      element: CardElement.metal,
      attack: attack,
      health: health,
      speed: speed,
      special: 10,
      cost: 2,
    );

void main() {
  test('유닛 파생값: maxHp=health, dmg=attack, moveSpeed/attackInterval 공식', () {
    final e = Entity.unit(
        id: 1, owner: Owner.me, spec: _spec(), lane: Lane.center,
        pos: const Vec2(180, 336));
    expect(e.maxHp, 40);
    expect(e.hp, 40);
    expect(e.attackDamage, 30);
    expect(e.isStructure, isFalse);
    expect(e.moveSpeedPerTick,
        closeTo((BattleConfig.moveBase + BattleConfig.moveK * 20) / 30, 1e-9));
    expect(e.attackIntervalTicks,
        (BattleConfig.atkBaseSeconds / (1 + 20 / BattleConfig.atkSpeedK) * 30)
            .round());
    expect(e.range, BattleConfig.unitAttackRange);
  });
  test('구조물(타워): isStructure, moveSpeed 0, 자체 hp/range', () {
    final spec = BattleField.towersFor(Owner.ai).firstWhere((s) => s.isKing);
    final e = Entity.structure(id: 2, spec: spec);
    expect(e.isStructure, isTrue);
    expect(e.isKing, isTrue);
    expect(e.moveSpeedPerTick, 0);
    expect(e.maxHp, BattleConfig.kingHp);
    expect(e.range, BattleConfig.kingRange);
    expect(e.pos, const Vec2(180, 48));
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/entity_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: entity.dart 구현**

`apps/mobile/lib/features/battle/sim/entity.dart`:
```dart
import 'dart:math' as math;

import '../../../data/models/card_element.dart';
import 'battle_config.dart';
import 'battle_field.dart';
import 'unit_spec.dart';
import 'vec2.dart';

enum EntityState { moving, attacking, dying }

/// 시뮬 엔티티(가변). 유닛/구조물 공용. 전투 파생값은 생성 시 계산해 저장.
class Entity {
  final int id;
  final Owner owner;
  final String cardId;
  final CardElement element;
  final bool isStructure;
  final bool isKing;
  final Lane lane;
  final EffectId effect;

  // 전투 파생값(불변)
  final double maxHp;
  final double attackDamage;
  final double range;
  final int attackIntervalTicks;
  final double moveSpeedPerTick; // 구조물=0

  // 가변 상태
  Vec2 pos;
  double hp;
  EntityState state;
  int? targetId;
  int attackCooldownTicks;
  Vec2 facing;

  Entity._({
    required this.id,
    required this.owner,
    required this.cardId,
    required this.element,
    required this.isStructure,
    required this.isKing,
    required this.lane,
    required this.effect,
    required this.maxHp,
    required this.attackDamage,
    required this.range,
    required this.attackIntervalTicks,
    required this.moveSpeedPerTick,
    required this.pos,
    required this.hp,
    required this.state,
    required this.facing,
  })  : targetId = null,
        attackCooldownTicks = 0;

  factory Entity.unit({
    required int id,
    required Owner owner,
    required UnitSpec spec,
    required Lane lane,
    required Vec2 pos,
  }) {
    final interval = math.max(
        1,
        (BattleConfig.atkBaseSeconds /
                (1 + spec.speed / BattleConfig.atkSpeedK) *
                BattleConfig.tickRate)
            .round());
    return Entity._(
      id: id,
      owner: owner,
      cardId: spec.cardId,
      element: spec.element,
      isStructure: false,
      isKing: false,
      lane: lane,
      effect: spec.effect,
      maxHp: spec.health.toDouble(),
      attackDamage: spec.attack.toDouble(),
      range: BattleConfig.unitAttackRange,
      attackIntervalTicks: interval,
      moveSpeedPerTick:
          (BattleConfig.moveBase + BattleConfig.moveK * spec.speed) /
              BattleConfig.tickRate,
      pos: pos,
      hp: spec.health.toDouble(),
      state: EntityState.moving,
      facing: owner == Owner.me ? const Vec2(0, -1) : const Vec2(0, 1),
    );
  }

  factory Entity.structure({required int id, required TowerSpec spec}) {
    return Entity._(
      id: id,
      owner: spec.owner,
      cardId: spec.isKing ? 'king' : 'tower-${spec.lane!.name}',
      element: CardElement.metal, // 타워 기본 원소(튜닝 대상)
      isStructure: true,
      isKing: spec.isKing,
      lane: spec.lane ?? Lane.center,
      effect: EffectId.none,
      maxHp: spec.hp,
      attackDamage: spec.attack,
      range: spec.range,
      attackIntervalTicks: spec.attackIntervalTicks,
      moveSpeedPerTick: 0,
      pos: spec.pos,
      hp: spec.hp,
      state: EntityState.attacking,
      facing: const Vec2(0, 0),
    );
  }

  bool get isAlive => hp > 0;
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/entity_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/entity.dart test/battle/entity_test.dart
git commit -m "feat(battle): Entity(유닛/구조물 + 파생 전투값)"
```

---

## Task 8: Combat (피해 계산)

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/combat.dart`
- Test: `apps/mobile/test/battle/combat_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/combat_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/combat.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _unit(CardElement el, {int attack = 30, int health = 40}) => Entity.unit(
      id: 1,
      owner: Owner.me,
      spec: UnitSpec(
          cardId: 'u',
          element: el,
          attack: attack,
          health: health,
          speed: 20,
          special: 10,
          cost: 2),
      lane: Lane.center,
      pos: const Vec2(180, 336),
    );

void main() {
  test('피해 = 공격 × 타입배수 (유리 1.3)', () {
    final atk = _unit(CardElement.metal, attack: 30); // 금속
    final def = _unit(CardElement.organic, health: 100); // 유기물(불리)
    expect(damageFor(atk, def), closeTo(30 * 1.3, 1e-9));
  });
  test('applyAttack: hp 차감, hp<=0이면 dying + true 반환', () {
    final atk = _unit(CardElement.metal, attack: 30);
    final def = _unit(CardElement.organic, health: 30); // 39 피해 → 사망
    final died = applyAttack(atk, def);
    expect(died, isTrue);
    expect(def.hp, 0);
    expect(def.state, EntityState.dying);
  });
  test('살아남으면 false, hp 감소', () {
    final atk = _unit(CardElement.metal, attack: 10);
    final def = _unit(CardElement.metal, health: 100); // 동일타입 ×1.0 → 10
    final died = applyAttack(atk, def);
    expect(died, isFalse);
    expect(def.hp, 90);
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/combat_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: combat.dart 구현**

`apps/mobile/lib/features/battle/sim/combat.dart`:
```dart
import '../../../data/models/card_element.dart';
import 'entity.dart';

/// 1회 타격 피해 = 공격 × 타입 상성 배수.
double damageFor(Entity attacker, Entity defender) =>
    attacker.attackDamage * elementMultiplier(attacker.element, defender.element);

/// 피해 적용. 방어자 사망 시 dying 처리 + true 반환.
bool applyAttack(Entity attacker, Entity defender) {
  defender.hp -= damageFor(attacker, defender);
  if (defender.hp <= 0) {
    defender.hp = 0;
    defender.state = EntityState.dying;
    return true;
  }
  return false;
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/combat_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/combat.dart test/battle/combat_test.dart
git commit -m "feat(battle): combat(타입배수 피해 계산/적용)"
```

---

## Task 9: Targeting (레인 스코프 타깃 + 이동)

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/targeting.dart`
- Test: `apps/mobile/test/battle/targeting_test.dart`

설계 §6: 비구조 유닛 후보 = 같은 레인 전방 적 유닛(aggro 내) → 없으면 자기 레인 적 구조물(레인타워 생존 시, 아니면 킹). 이동은 타깃 위치로 한 스텝. 전방 = 적 킹에 더 가까운(거리 ≤ 자신).

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/targeting_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/targeting.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _u(int id, Owner o, Lane lane, Vec2 pos, {int speed = 20}) => Entity.unit(
      id: id,
      owner: o,
      spec: UnitSpec(
          cardId: 'u$id',
          element: CardElement.metal,
          attack: 20,
          health: 50,
          speed: speed,
          special: 10,
          cost: 2),
      lane: lane,
      pos: pos,
    );

List<Entity> _aiTowers() => [
      for (final s in BattleField.towersFor(Owner.ai))
        Entity.structure(id: 100 + s.lane.hashCode, spec: s)
    ];

void main() {
  test('옆 레인 적은 무시(레인 스코프) — 같은 레인 구조물로 폴백', () {
    // me 중앙 유닛, 적 유닛은 좌측 레인(같은 y) → 후보 아님 → 적 킹 타깃.
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300));
    final aiSide = _u(2, Owner.ai, Lane.left, const Vec2(72, 300));
    final all = [me, aiSide, ..._aiTowers()];
    final t = acquireTarget(me, all);
    expect(t, isNotNull);
    expect(t!.isKing, isTrue); // 중앙은 레인타워 없음 → 킹
  });
  test('같은 레인 전방 적 유닛이 aggro 내면 그 적을 타깃', () {
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300));
    // 전방(=적 킹 쪽, y 작음)으로 aggro 내 거리
    final enemy = _u(2, Owner.ai, Lane.center,
        const Vec2(180, 300 - BattleConfig.aggroRadius + 5));
    final all = [me, enemy, ..._aiTowers()];
    expect(acquireTarget(me, all)!.id, 2);
  });
  test('aggro 밖 같은 레인 적은 무시 → 구조물 폴백', () {
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300));
    final far = _u(2, Owner.ai, Lane.center,
        const Vec2(180, 300 - BattleConfig.aggroRadius - 20));
    final all = [me, far, ..._aiTowers()];
    expect(acquireTarget(me, all)!.isKing, isTrue);
  });
  test('좌측 레인 유닛: 레인타워 생존 시 타워, 파괴 후 킹', () {
    final me = _u(1, Owner.me, Lane.left, const Vec2(72, 300));
    final towers = _aiTowers();
    final all = [me, ...towers];
    final first = acquireTarget(me, all)!;
    expect(first.isStructure && !first.isKing && first.lane == Lane.left, isTrue);
    // 레인타워 제거 후 → 킹
    first.hp = 0;
    final alive = all.where((e) => e.isAlive).toList();
    expect(acquireTarget(me, alive)!.isKing, isTrue);
  });
  test('stepToward: 사거리 밖이면 이동(거리 감소), 사거리 내면 attacking', () {
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300), speed: 20);
    final king = _aiTowers().firstWhere((e) => e.isKing);
    final before = me.pos.distanceTo(king.pos);
    stepToward(me, king);
    expect(me.pos.distanceTo(king.pos), lessThan(before));
    expect(me.state, EntityState.moving);
    // 사거리 내로 옮기면 attacking + 정지
    me.pos = Vec2(king.pos.x, king.pos.y + me.range - 1);
    final p = me.pos;
    stepToward(me, king);
    expect(me.state, EntityState.attacking);
    expect(me.pos, p); // 정지
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/targeting_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: targeting.dart 구현**

`apps/mobile/lib/features/battle/sim/targeting.dart`:
```dart
import 'battle_config.dart';
import 'battle_field.dart';
import 'entity.dart';
import 'vec2.dart';

/// 비구조 유닛의 타깃 획득(설계 §6).
/// 1) 같은 레인 전방 적 유닛 중 aggro 내 최근접. 없으면
/// 2) 자기 레인 적 구조물(레인타워 생존 시, 아니면 킹).
Entity? acquireTarget(Entity unit, List<Entity> all) {
  if (unit.isStructure) return _structureTarget(unit, all);

  final enemy = BattleField.enemyOf(unit.owner);
  final enemyKing = BattleField.kingPos(enemy);
  final myGoalDist = unit.pos.distanceTo(enemyKing);

  Entity? mob;
  var best = double.infinity;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive || e.isStructure) continue;
    if (e.lane != unit.lane) continue; // 레인 스코프
    if (e.pos.distanceTo(enemyKing) > myGoalDist) continue; // 전방만
    final d = unit.pos.distanceTo(e.pos);
    if (d <= BattleConfig.aggroRadius && d < best) {
      best = d;
      mob = e;
    }
  }
  if (mob != null) return mob;

  // 구조물 폴백: 같은 레인 적 레인타워 → 없으면 적 킹
  Entity? laneTower;
  Entity? king;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive || !e.isStructure) continue;
    if (e.isKing) {
      king = e;
    } else if (e.lane == unit.lane) {
      laneTower = e;
    }
  }
  return laneTower ?? king;
}

/// 구조물(타워)의 타깃: 사거리 내 2D 최근접 적(레인 무관).
Entity? _structureTarget(Entity tower, List<Entity> all) {
  final enemy = BattleField.enemyOf(tower.owner);
  Entity? best;
  var bestD = double.infinity;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive) continue;
    final d = tower.pos.distanceTo(e.pos);
    if (d <= tower.range && d < bestD) {
      bestD = d;
      best = e;
    }
  }
  return best;
}

/// 타깃을 향해 한 틱 이동/공격 상태 전이.
/// 사거리 내면 정지+attacking, 밖이면 moving + moveSpeedPerTick 전진.
void stepToward(Entity unit, Entity target) {
  final d = unit.pos.distanceTo(target.pos);
  if (d <= unit.range) {
    unit.state = EntityState.attacking;
    return;
  }
  unit.state = EntityState.moving;
  if (unit.moveSpeedPerTick <= 0) return; // 구조물
  final dir = (target.pos - unit.pos).normalized();
  unit.facing = dir;
  unit.pos = unit.pos + dir.scale(unit.moveSpeedPerTick);
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/targeting_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/targeting.dart test/battle/targeting_test.dart
git commit -m "feat(battle): 레인 스코프 타깃팅 + 이동 스텝"
```

---

## Task 10: Input + BattleState (스냅샷 + ASCII 덤프)

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/input.dart`
- Create: `apps/mobile/lib/features/battle/sim/battle_state.dart`
- Test: `apps/mobile/test/battle/battle_state_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_state_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

void main() {
  test('DeployInput 필드', () {
    const d = DeployInput(cardId: 'c1', lane: Lane.left, tick: 5);
    expect(d.cardId, 'c1');
    expect(d.lane, Lane.left);
    expect(d.depthY, isNull);
  });
  test('BattleState 기본 필드 + ASCII 덤프에 타워/유닛 표시', () {
    final snap = BattleState(
      tick: 0,
      phase: BattlePhase.playing,
      result: null,
      entities: [
        EntitySnapshot(
            id: 1,
            cardId: 'u',
            owner: Owner.me,
            pos: const Vec2(180, 336),
            hp: 40,
            maxHp: 40,
            state: 'moving',
            element: CardElement.metal,
            isStructure: false,
            isKing: false,
            lane: Lane.center,
            facing: const Vec2(0, -1)),
        EntitySnapshot(
            id: 2,
            cardId: 'king',
            owner: Owner.ai,
            pos: const Vec2(180, 48),
            hp: 600,
            maxHp: 600,
            state: 'attacking',
            element: CardElement.metal,
            isStructure: true,
            isKing: true,
            lane: Lane.center,
            facing: const Vec2(0, 0)),
      ],
      meEnergy: 5,
      aiEnergy: 5,
      meHand: const ['a', 'b', 'c', 'd'],
      aiHand: const ['a', 'b', 'c', 'd'],
      meCrowns: 0,
      aiCrowns: 0,
      timeRemainingTicks: 5400,
    );
    final dump = snap.debugAsciiField();
    expect(dump, contains('K')); // 킹 표시
    expect(dump, isNotEmpty);
    expect(dump, contains('tick 0'));
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_state_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: input.dart 구현**

`apps/mobile/lib/features/battle/sim/input.dart`:
```dart
import 'battle_field.dart';

/// AI/사람/네트워크 공통 전투 입력.
sealed class BattleInput {
  final int tick;
  const BattleInput(this.tick);
}

/// 카드 배치 입력. depthY 미지정 시 기본 스폰 깊이.
class DeployInput extends BattleInput {
  final String cardId;
  final Lane lane;
  final double? depthY;
  const DeployInput({
    required this.cardId,
    required this.lane,
    required int tick,
    this.depthY,
  }) : super(tick);
}
```

- [ ] **Step 4: battle_state.dart 구현**

`apps/mobile/lib/features/battle/sim/battle_state.dart`:
```dart
import '../../../data/models/card_element.dart';
import 'battle_config.dart';
import 'battle_field.dart';
import 'vec2.dart';

enum BattlePhase { playing, ended }

enum BattleWinner { me, ai, draw }

enum BattleEndReason { kingDestroyed, crownsOnTimeout, draw }

class BattleResult {
  final BattleWinner winner;
  final BattleEndReason reason;
  final int endTick;
  const BattleResult(this.winner, this.reason, this.endTick);
}

/// 렌더/AI가 읽는 불변 엔티티 스냅샷.
class EntitySnapshot {
  final int id;
  final String cardId;
  final Owner owner;
  final Vec2 pos;
  final double hp;
  final double maxHp;
  final String state;
  final CardElement element;
  final bool isStructure;
  final bool isKing;
  final Lane lane;
  final Vec2 facing;
  const EntitySnapshot({
    required this.id,
    required this.cardId,
    required this.owner,
    required this.pos,
    required this.hp,
    required this.maxHp,
    required this.state,
    required this.element,
    required this.isStructure,
    required this.isKing,
    required this.lane,
    required this.facing,
  });
}

/// 매 틱 불변 스냅샷. 시뮬↔렌더 계약.
class BattleState {
  final int tick;
  final BattlePhase phase;
  final BattleResult? result;
  final List<EntitySnapshot> entities;
  final double meEnergy;
  final double aiEnergy;
  final List<String> meHand;
  final List<String> aiHand;
  final int meCrowns;
  final int aiCrowns;
  final int timeRemainingTicks;
  const BattleState({
    required this.tick,
    required this.phase,
    required this.result,
    required this.entities,
    required this.meEnergy,
    required this.aiEnergy,
    required this.meHand,
    required this.aiHand,
    required this.meCrowns,
    required this.aiCrowns,
    required this.timeRemainingTicks,
  });

  /// UI 없이 전개 검증용 텍스트 덤프(필드를 18×16 그리드로 다운스케일).
  /// 타워: 킹=K/k, 레인타워=T/t. 유닛: me=대문자 'O', ai=소문자 'o'.
  String debugAsciiField({int cols = 18, int rows = 16}) {
    final grid =
        List.generate(rows, (_) => List<String>.filled(cols, '.'));
    int cx(double x) =>
        (x / BattleConfig.fieldW * cols).clamp(0, cols - 1).floor();
    int cy(double y) =>
        (y / BattleConfig.fieldH * rows).clamp(0, rows - 1).floor();
    for (final e in entities) {
      final gx = cx(e.pos.x);
      final gy = cy(e.pos.y);
      final String ch;
      if (e.isStructure) {
        ch = e.isKing
            ? (e.owner == Owner.me ? 'K' : 'k')
            : (e.owner == Owner.me ? 'T' : 't');
      } else {
        ch = e.owner == Owner.me ? 'O' : 'o';
      }
      grid[gy][gx] = ch;
    }
    final buf = StringBuffer()
      ..writeln(
          'tick $tick  E me=${meEnergy.toStringAsFixed(1)} ai=${aiEnergy.toStringAsFixed(1)}  crown me=$meCrowns ai=$aiCrowns');
    for (final row in grid) {
      buf.writeln(row.join());
    }
    return buf.toString();
  }
}
```

- [ ] **Step 5: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_state_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 6: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/input.dart lib/features/battle/sim/battle_state.dart test/battle/battle_state_test.dart
git commit -m "feat(battle): BattleInput/DeployInput + BattleState 스냅샷(ASCII 덤프)"
```

---

## Task 11: BattleSim — 초기화 · 에너지 · 배치 · 핸드 큐

`BattleSim`의 토대: 생성(타워·핸드 큐·에너지), `applyInput`(FIFO 보류), 에너지 재생, 배치 입력 처리(검증·스폰·핸드 순환), `state` 스냅샷. **타깃/이동/교전/승리는 Task 12·13에서 추가.**

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/battle_sim.dart`
- Test: `apps/mobile/test/battle/battle_sim_deploy_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_sim_deploy_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/data/models/card_element.dart';

UnitSpec _c(String id, int cost) => UnitSpec(
    cardId: id,
    element: CardElement.metal,
    attack: 20,
    health: 40,
    speed: 20,
    special: 10,
    cost: cost);

DeckSpec _deck() => DeckSpec([
      for (var i = 0; i < 8; i++) _c('c$i', 2),
    ]);

BattleSim _sim() =>
    BattleSim(meDeck: _deck(), aiDeck: _deck(), seed: 1);

void main() {
  test('초기 상태: 양측 타워 6개, 핸드 4장, 에너지 시작값', () {
    final s = _sim().state;
    expect(s.entities.where((e) => e.isStructure).length, 6);
    expect(s.meHand.length, 4);
    expect(s.meEnergy, 5.0);
    expect(s.tick, 0);
  });
  test('에너지 재생: 30틱 후 +1', () {
    final sim = _sim();
    for (var i = 0; i < 30; i++) {
      sim.tick();
    }
    expect(sim.state.meEnergy, closeTo(6.0, 1e-9));
  });
  test('배치: 핸드 카드 cost 차감 + 유닛 스폰 + 핸드 큐 순환', () {
    final sim = _sim();
    final firstCard = sim.state.meHand.first; // 'c0'
    sim.applyInput(
        DeployInput(cardId: firstCard, lane: Lane.center, tick: 1));
    sim.tick();
    final s = sim.state;
    expect(s.entities.any((e) => !e.isStructure && e.owner == Owner.me), isTrue);
    expect(s.meEnergy, closeTo(5.0 + 1 / 30 - 2, 1e-9)); // +regen -cost(2)
    expect(s.meHand.contains(firstCard), isFalse); // 큐 뒤로
    expect(s.meHand.length, 4);
  });
  test('에너지 부족 시 배치 거부(스폰 없음)', () {
    final sim = BattleSim(
        meDeck: DeckSpec([for (var i = 0; i < 8; i++) _c('c$i', 4)]),
        aiDeck: _deck(),
        seed: 1);
    // 에너지 5, cost 4 두 번 시도 → 첫 장만 가능
    final hand = sim.state.meHand;
    sim.applyInput(DeployInput(cardId: hand[0], lane: Lane.left, tick: 1));
    sim.applyInput(DeployInput(cardId: hand[1], lane: Lane.right, tick: 1));
    sim.tick();
    final myUnits =
        sim.state.entities.where((e) => !e.isStructure && e.owner == Owner.me);
    expect(myUnits.length, 1); // 두 번째는 에너지 부족으로 거부
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_sim_deploy_test.dart`
Expected: FAIL — `battle_sim.dart` 없음.

- [ ] **Step 3: battle_sim.dart 구현(타깃/교전/승리는 비워둠)**

`apps/mobile/lib/features/battle/sim/battle_sim.dart`:
```dart
import 'battle_config.dart';
import 'battle_field.dart';
import 'battle_state.dart';
import 'battle_rng.dart';
import 'entity.dart';
import 'input.dart';
import 'unit_spec.dart';

/// 결정적 입력 기반 전투 시뮬. tick()은 고정 1/30s.
class BattleSim {
  final BattleRng rng;
  final List<Entity> _entities = [];
  final List<BattleInput> _pending = [];

  // 진영별 핸드 큐(앞 handSize가 핸드). 카드id 큐.
  final List<String> _meQueue;
  final List<String> _aiQueue;
  // cardId → UnitSpec 조회
  final Map<String, UnitSpec> _meSpecs;
  final Map<String, UnitSpec> _aiSpecs;

  double _meEnergy = BattleConfig.energyStart;
  double _aiEnergy = BattleConfig.energyStart;
  int _meCrowns = 0;
  int _aiCrowns = 0;
  int _tick = 0;
  int _nextId = 1;
  BattleResult? _result;

  BattleSim({
    required DeckSpec meDeck,
    required DeckSpec aiDeck,
    required int seed,
  })  : rng = BattleRng(seed),
        _meQueue = [for (final c in meDeck.cards) c.cardId],
        _aiQueue = [for (final c in aiDeck.cards) c.cardId],
        _meSpecs = {for (final c in meDeck.cards) c.cardId: c},
        _aiSpecs = {for (final c in aiDeck.cards) c.cardId: c} {
    for (final o in [Owner.me, Owner.ai]) {
      for (final t in BattleField.towersFor(o)) {
        _entities.add(Entity.structure(id: _nextId++, spec: t));
      }
    }
  }

  BattleResult? get result => _result;

  void applyInput(BattleInput input) => _pending.add(input);

  void tick() {
    if (_result != null) return;
    _tick++;
    _regenEnergy();
    _processInputs();
    // (Task 12) 타깃/이동/교전/사망
    // (Task 13) 승리 판정
  }

  void _regenEnergy() {
    _meEnergy =
        (_meEnergy + BattleConfig.energyRegenPerTick).clamp(0, BattleConfig.energyMax);
    _aiEnergy =
        (_aiEnergy + BattleConfig.energyRegenPerTick).clamp(0, BattleConfig.energyMax);
  }

  void _processInputs() {
    // FIFO 결정적 처리
    final inputs = List<BattleInput>.from(_pending);
    _pending.clear();
    for (final input in inputs) {
      if (input is DeployInput) _processDeploy(input);
    }
  }

  void _processDeploy(DeployInput d) {
    // 소유자 판별: 보류 입력에는 소유자 없음 → me 기본. AI는 _enqueueAiDeploy 사용.
    _deployFor(Owner.me, d, _meQueue, _meSpecs, () => _meEnergy,
        (v) => _meEnergy = v);
  }

  // AI 전용 배치(Runner가 호출). 사람/AI 동일 처리 경로.
  void deployAi(DeployInput d) {
    _deployFor(Owner.ai, d, _aiQueue, _aiSpecs, () => _aiEnergy,
        (v) => _aiEnergy = v);
  }

  void _deployFor(
    Owner owner,
    DeployInput d,
    List<String> queue,
    Map<String, UnitSpec> specs,
    double Function() getEnergy,
    void Function(double) setEnergy,
  ) {
    final handEnd =
        queue.length < BattleConfig.handSize ? queue.length : BattleConfig.handSize;
    final handIndex = queue.indexOf(d.cardId);
    if (handIndex < 0 || handIndex >= handEnd) return; // 핸드에 없음
    final spec = specs[d.cardId];
    if (spec == null) return;
    if (getEnergy() < spec.cost) return; // 에너지 부족
    final pos = BattleField.spawnPos(owner, d.lane, depthY: d.depthY);
    if (!BattleField.inDeployZone(owner, pos)) return; // 배치구역 밖
    // 스폰
    _entities.add(
        Entity.unit(id: _nextId++, owner: owner, spec: spec, lane: d.lane, pos: pos));
    setEnergy(getEnergy() - spec.cost);
    // 핸드 큐 순환: 낸 카드 뒤로
    queue.removeAt(handIndex);
    queue.add(d.cardId);
  }

  List<String> _handOf(List<String> queue) =>
      queue.take(BattleConfig.handSize).toList();

  BattleState get state => BattleState(
        tick: _tick,
        phase: _result == null ? BattlePhase.playing : BattlePhase.ended,
        result: _result,
        entities: [
          for (final e in _entities)
            EntitySnapshot(
              id: e.id,
              cardId: e.cardId,
              owner: e.owner,
              pos: e.pos,
              hp: e.hp,
              maxHp: e.maxHp,
              state: e.state.name,
              element: e.element,
              isStructure: e.isStructure,
              isKing: e.isKing,
              lane: e.lane,
              facing: e.facing,
            )
        ],
        meEnergy: _meEnergy,
        aiEnergy: _aiEnergy,
        meHand: _handOf(_meQueue),
        aiHand: _handOf(_aiQueue),
        meCrowns: _meCrowns,
        aiCrowns: _aiCrowns,
        timeRemainingTicks: BattleConfig.matchDurationTicks - _tick,
      );
}
```

> 참고: 사람(플레이어) 입력은 `applyInput(DeployInput)` → me로 처리. AI는 Runner가 `deployAi(DeployInput)` 호출(Task 14). 두 경로 모두 `_deployFor`로 동일 규칙 적용.

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_sim_deploy_test.dart`
Expected: PASS (4 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/battle_sim.dart test/battle/battle_sim_deploy_test.dart
git commit -m "feat(battle): BattleSim 초기화·에너지·배치·핸드 큐"
```

---

## Task 12: BattleSim — 타깃 · 이동 · 교전 · 사망 (시뮬 스텝)

tick()에 타깃팅→이동→교전→사망(crown) 단계를 id 오름차순으로 추가.

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/battle_sim.dart`
- Test: `apps/mobile/test/battle/battle_sim_combat_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_sim_combat_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/data/models/card_element.dart';

// 체력 200: 타워 사거리(80)에서 도달 전 죽지 않고 타워에 피해를 주도록(테스트 신뢰성).
DeckSpec _deck(int attack) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: attack,
            health: 200,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

void main() {
  test('배치한 유닛이 전진해 적 레인타워 HP를 깎는다', () {
    final sim =
        BattleSim(meDeck: _deck(40), aiDeck: _deck(40), seed: 1);
    sim.applyInput(
        DeployInput(cardId: sim.state.meHand.first, lane: Lane.left, tick: 1));
    final towerHp0 = sim.state.entities
        .firstWhere((e) => e.isStructure && !e.isKing &&
            e.owner == Owner.ai && e.lane == Lane.left)
        .hp;
    for (var i = 0; i < 600; i++) {
      sim.tick();
    }
    final tower = sim.state.entities.where((e) =>
        e.isStructure && !e.isKing && e.owner == Owner.ai &&
        e.lane == Lane.left);
    // 타워가 파괴됐거나(목록에서 사라짐) HP가 줄었다
    final damaged = tower.isEmpty || tower.first.hp < towerHp0;
    expect(damaged, isTrue);
  });
  test('구조물 파괴 시 공격측 crown 증가', () {
    // me 강공 유닛 다수 배치로 ai 좌타워 파괴 유도
    final sim =
        BattleSim(meDeck: _deck(60), aiDeck: _deck(5), seed: 1);
    for (var t = 0; t < 1200; t++) {
      if (t % 30 == 1) {
        sim.applyInput(DeployInput(
            cardId: sim.state.meHand.first, lane: Lane.left, tick: t));
      }
      sim.tick();
      if (sim.state.meCrowns > 0) break;
    }
    expect(sim.state.meCrowns, greaterThan(0));
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_sim_combat_test.dart`
Expected: FAIL — tick에 전투 단계 없어 타워 무손상.

- [ ] **Step 3: battle_sim.dart의 tick에 전투 단계 추가**

`battle_sim.dart` 상단 import에 추가:
```dart
import 'combat.dart';
import 'targeting.dart';
```

`tick()`의 `// (Task 12)` 주석 줄을 아래 호출로 교체:
```dart
    _stepEntities();
```

그리고 클래스에 메서드 추가(`_processInputs` 아래):
```dart
  void _stepEntities() {
    final ordered = [..._entities]..sort((a, b) => a.id.compareTo(b.id));

    // 1) 타깃 획득 + 이동(비구조). 구조물은 타깃만(이동 없음, attacking 상태).
    for (final e in ordered) {
      if (!e.isAlive) continue;
      final target = acquireTarget(e, _entities);
      e.targetId = target?.id;
      if (target == null) {
        if (!e.isStructure) e.state = EntityState.moving;
        continue;
      }
      if (e.isStructure) {
        e.state = EntityState.attacking;
      } else {
        stepToward(e, target);
      }
    }

    // 2) 교전(id 오름차순). cooldown>0이면 감소만, 0이면 공격 후 interval로 리셋.
    for (final e in ordered) {
      if (!e.isAlive || e.targetId == null) continue;
      Entity? target;
      for (final c in _entities) {
        if (c.id == e.targetId) {
          target = c;
          break;
        }
      }
      if (target == null || !target.isAlive) continue;
      if (e.pos.distanceTo(target.pos) > e.range) continue;
      if (e.attackCooldownTicks > 0) {
        e.attackCooldownTicks--;
        continue;
      }
      final died = applyAttack(e, target);
      e.attackCooldownTicks = e.attackIntervalTicks;
      if (died && target.isStructure) {
        if (e.owner == Owner.me) {
          _meCrowns++;
        } else {
          _aiCrowns++;
        }
      }
    }

    // 3) 사망 제거
    _entities.removeWhere((e) => !e.isAlive);
  }
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_sim_combat_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: analyze + 커밋**

```bash
cd apps/mobile
flutter analyze lib/features/battle/sim/battle_sim.dart
git add lib/features/battle/sim/battle_sim.dart test/battle/battle_sim_combat_test.dart
git commit -m "feat(battle): 타깃·이동·교전·사망(crown) 시뮬 스텝"
```

---

## Task 13: BattleSim — 승리 판정 (킹 파괴 / 타이머 / 크라운)

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/battle_sim.dart`
- Test: `apps/mobile/test/battle/battle_sim_victory_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_sim_victory_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(int attack, int health) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: attack,
            health: health,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

void main() {
  test('적 킹 파괴 → 즉시 승리(kingDestroyed)', () {
    // me 압도적 공격/체력, ai 무력 → me가 중앙으로 밀어 킹 파괴
    final sim = BattleSim(
        meDeck: _deck(200, 400), aiDeck: _deck(1, 10), seed: 1);
    for (var t = 0; t < 5400; t++) {
      if (t % 15 == 1) {
        sim.applyInput(DeployInput(
            cardId: sim.state.meHand.first, lane: Lane.center, tick: t));
      }
      sim.tick();
      if (sim.result != null) break;
    }
    expect(sim.result, isNotNull);
    expect(sim.result!.winner, BattleWinner.me);
    expect(sim.result!.reason, BattleEndReason.kingDestroyed);
  });

  test('타이머 만료 + 무교전 → 무승부(draw)', () {
    // 아무도 배치 안 함 → 5400틱 후 crown 0:0 → draw
    final sim = BattleSim(
        meDeck: _deck(20, 40), aiDeck: _deck(20, 40), seed: 1);
    for (var t = 0; t < 5400; t++) {
      sim.tick();
    }
    expect(sim.result, isNotNull);
    expect(sim.result!.winner, BattleWinner.draw);
    expect(sim.result!.reason, BattleEndReason.draw);
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_sim_victory_test.dart`
Expected: FAIL — 승리 판정 없어 result가 null 유지.

- [ ] **Step 3: tick에 승리 판정 추가**

`battle_sim.dart` `tick()`의 `// (Task 13) 승리 판정` 주석을 아래로 교체:
```dart
    _checkVictory();
```

클래스에 메서드 추가:
```dart
  void _checkVictory() {
    final meKingAlive =
        _entities.any((e) => e.isKing && e.owner == Owner.me && e.isAlive);
    final aiKingAlive =
        _entities.any((e) => e.isKing && e.owner == Owner.ai && e.isAlive);
    if (!aiKingAlive) {
      _result = BattleResult(
          BattleWinner.me, BattleEndReason.kingDestroyed, _tick);
      return;
    }
    if (!meKingAlive) {
      _result = BattleResult(
          BattleWinner.ai, BattleEndReason.kingDestroyed, _tick);
      return;
    }
    if (_tick >= BattleConfig.matchDurationTicks) {
      if (_meCrowns > _aiCrowns) {
        _result = BattleResult(
            BattleWinner.me, BattleEndReason.crownsOnTimeout, _tick);
      } else if (_aiCrowns > _meCrowns) {
        _result = BattleResult(
            BattleWinner.ai, BattleEndReason.crownsOnTimeout, _tick);
      } else {
        _result = BattleResult(BattleWinner.draw, BattleEndReason.draw, _tick);
      }
    }
  }
```

`battle_state.dart`의 import가 필요하면 이미 import됨(BattleResult/Winner/Reason은 battle_state.dart에 정의, battle_sim이 import 중).

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_sim_victory_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/battle_sim.dart test/battle/battle_sim_victory_test.dart
git commit -m "feat(battle): 승리 판정(킹 파괴/타이머 크라운/무승부)"
```

---

## Task 14: Commander + AiCommander + BattleRunner

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/commander.dart`
- Create: `apps/mobile/lib/features/battle/sim/ai_commander.dart`
- Create: `apps/mobile/lib/features/battle/sim/battle_runner.dart`
- Test: `apps/mobile/test/battle/battle_runner_test.dart`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/battle_runner_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_runner.dart';
import 'package:snapforge/features/battle/sim/ai_commander.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(int attack) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: attack,
            health: 40,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

void main() {
  test('AI vs AI 풀 매치가 결과로 종료(무한루프 아님)', () {
    final sim = BattleSim(meDeck: _deck(40), aiDeck: _deck(40), seed: 7);
    final runner = BattleRunner(
      sim: sim,
      meCommander: AiCommander(Owner.me, seed: 11),
      aiCommander: AiCommander(Owner.ai, seed: 22),
    );
    var guard = 0;
    while (sim.result == null && guard < 6000) {
      runner.step();
      guard++;
    }
    expect(sim.result, isNotNull); // 킹 파괴 또는 타이머로 종료
  });

  test('AI가 에너지 차면 유닛을 배치한다', () {
    final sim = BattleSim(meDeck: _deck(40), aiDeck: _deck(40), seed: 7);
    final runner = BattleRunner(
      sim: sim,
      meCommander: AiCommander(Owner.me, seed: 11),
      aiCommander: AiCommander(Owner.ai, seed: 22),
    );
    var sawUnit = false;
    for (var i = 0; i < 200; i++) {
      runner.step();
      if (sim.state.entities.any((e) => !e.isStructure)) sawUnit = true;
    }
    expect(sawUnit, isTrue); // 구동 중 어느 시점엔 유닛이 배치됨
  });
}
```

이 테스트는 `BattleSim`이 `Owner` 인자를 받는 commander와 연결됨을 전제로 한다. `AiCommander`는 자기 진영 핸드/에너지를 state에서 읽어 입력을 만든다.

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_runner_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: commander.dart 구현**

`apps/mobile/lib/features/battle/sim/commander.dart`:
```dart
import 'battle_state.dart';
import 'input.dart';

/// 입력 생성자(AI/사람/네트워크 공통). 매 틱 0개 이상의 입력을 낸다.
abstract class Commander {
  List<BattleInput> decide(BattleState state, int tick);
}
```

- [ ] **Step 4: ai_commander.dart 구현**

`apps/mobile/lib/features/battle/sim/ai_commander.dart`:
```dart
import 'battle_config.dart';
import 'battle_field.dart';
import 'battle_rng.dart';
import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';

/// 단순 AI: 배치 쿨다운마다 핸드에서 감당 가능한 첫 카드를 임의 레인에 배치.
/// 시드 RNG로 레인 선택 → 결정적. 핸드/에너지는 state에서 자기 진영 것 읽음.
class AiCommander extends Commander {
  final Owner owner;
  final BattleRng _rng;
  static const int _deployCooldownTicks = 30;
  int _lastDeployTick = -1000;

  AiCommander(this.owner, {required int seed}) : _rng = BattleRng(seed);

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (tick - _lastDeployTick < _deployCooldownTicks) return const [];
    final hand = owner == Owner.me ? state.meHand : state.aiHand;
    final energy = owner == Owner.me ? state.meEnergy : state.aiEnergy;
    if (hand.isEmpty) return const [];
    // 핸드 순서대로 감당 가능한 첫 카드(에너지 cost는 sim이 검증; 여기선 에너지>=1 충분 가정 후 sim이 거부 시 무효).
    // 보수적으로 에너지 >= 4면 어떤 코스트든 가능 → 첫 카드 시도.
    if (energy < 1) return const [];
    final lane = Lane.values[_rng.nextInt(3)];
    _lastDeployTick = tick;
    return [DeployInput(cardId: hand.first, lane: lane, tick: tick)];
  }
}
```

> 참고: AI는 핸드 첫 카드를 시도하고, 실제 에너지/핸드 검증·거부는 `BattleSim._deployFor`가 결정적으로 처리한다(과배치는 sim에서 흡수).

- [ ] **Step 5: battle_runner.dart 구현**

`apps/mobile/lib/features/battle/sim/battle_runner.dart`:
```dart
import 'battle_field.dart';
import 'battle_sim.dart';
import 'commander.dart';
import 'input.dart';

/// sim + 두 Commander를 묶어 매 틱 입력 수집 → 적용 → tick.
/// me 입력은 sim.applyInput, ai 입력은 sim.deployAi로 라우팅(동일 규칙).
class BattleRunner {
  final BattleSim sim;
  final Commander meCommander;
  final Commander aiCommander;

  BattleRunner({
    required this.sim,
    required this.meCommander,
    required this.aiCommander,
  });

  void step() {
    if (sim.result != null) return;
    final s = sim.state;
    final tick = s.tick;
    for (final input in meCommander.decide(s, tick)) {
      sim.applyInput(input);
    }
    for (final input in aiCommander.decide(s, tick)) {
      if (input is DeployInput) sim.deployAi(input);
    }
    sim.tick();
  }
}
```

- [ ] **Step 6: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_runner_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 7: analyze + 커밋**

```bash
cd apps/mobile
flutter analyze lib/features/battle/sim
git add lib/features/battle/sim/commander.dart lib/features/battle/sim/ai_commander.dart lib/features/battle/sim/battle_runner.dart test/battle/battle_runner_test.dart
git commit -m "feat(battle): Commander/AiCommander/BattleRunner(입력 인터페이스 공통)"
```

---

## Task 15: 골든 / 리플레이 결정성 테스트

스크립트 입력 + 시드 고정 시 결정적·재현. 매 틱 ASCII 덤프 수집으로 전개 검증.

**Files:**
- Test: `apps/mobile/test/battle/battle_golden_test.dart`

- [ ] **Step 1: 골든/리플레이 테스트 작성**

`apps/mobile/test/battle/battle_golden_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck() => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: 40,
            health: 60,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

/// 동일 시나리오를 구동해 매 틱 ASCII 덤프 문자열을 누적 반환.
String runScenario() {
  final sim = BattleSim(meDeck: _deck(), aiDeck: _deck(), seed: 99);
  final buf = StringBuffer();
  for (var t = 0; t < 300; t++) {
    if (t == 1) {
      sim.applyInput(
          DeployInput(cardId: sim.state.meHand.first, lane: Lane.center, tick: t));
    }
    if (t == 30) {
      sim.deployAi(
          DeployInput(cardId: sim.state.aiHand.first, lane: Lane.center, tick: t));
    }
    sim.tick();
    if (t % 60 == 0) buf.write(sim.state.debugAsciiField());
  }
  return buf.toString();
}

void main() {
  test('리플레이 결정성: 동일 입력/시드 → 동일 덤프', () {
    expect(runScenario(), runScenario());
  });

  test('전개 검증: 중앙 교전이 일어나고 덤프에 양측 유닛이 등장', () {
    final dump = runScenario();
    expect(dump, contains('O')); // me 유닛
    expect(dump, contains('o')); // ai 유닛
    expect(dump, contains('tick'));
    // 디버그 가시화: 실패 시 덤프 확인용
    // ignore: avoid_print
    // print(dump);
  });
}
```

- [ ] **Step 2: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_golden_test.dart`
Expected: PASS (2 tests). 동일 입력 2회가 바이트 동일.

- [ ] **Step 3: 커밋**

```bash
cd apps/mobile
git add test/battle/battle_golden_test.dart
git commit -m "test(battle): 골든/리플레이 결정성 + ASCII 전개 검증"
```

---

## Task 16: 순수성 가드 테스트

`sim/` 폴더의 모든 `.dart`가 `package:flutter`를 import하지 않음을 강제.

**Files:**
- Test: `apps/mobile/test/battle/sim_purity_test.dart`

- [ ] **Step 1: 가드 테스트 작성**

`apps/mobile/test/battle/sim_purity_test.dart`:
```dart
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('sim/ 전체가 package:flutter를 import하지 않는다(순수 Dart)', () {
    final dir = Directory('lib/features/battle/sim');
    expect(dir.existsSync(), isTrue,
        reason: 'sim 디렉터리가 있어야 함(작업 디렉터리=apps/mobile)');
    final offenders = <String>[];
    for (final f in dir.listSync(recursive: true).whereType<File>()) {
      if (!f.path.endsWith('.dart')) continue;
      final src = f.readAsStringSync();
      if (src.contains('package:flutter/') ||
          src.contains("import 'dart:ui'")) {
        offenders.add(f.path);
      }
    }
    expect(offenders, isEmpty,
        reason: '순수성 위반(시뮬은 flutter/dart:ui 금지): $offenders');
  });
}
```

- [ ] **Step 2: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/sim_purity_test.dart`
Expected: PASS (1 test). 위반 시 파일 경로가 출력됨.

- [ ] **Step 3: 커밋**

```bash
cd apps/mobile
git add test/battle/sim_purity_test.dart
git commit -m "test(battle): sim 순수성 가드(flutter import 금지)"
```

---

## Task 17: 전체 검증 + CLAUDE.md 갱신

**Files:**
- Modify: `CLAUDE.md`

- [ ] **Step 1: 전체 테스트 통과 확인**

Run: `cd apps/mobile && flutter test`
Expected: All tests pass (덱 빌더 + 전투 시뮬 사이클 A 전부).

- [ ] **Step 2: 분석 확인**

Run: `cd apps/mobile && flutter analyze lib/features/battle lib/data/models`
Expected: No issues found.

- [ ] **Step 3: CLAUDE.md 갱신**

`CLAUDE.md`의 "현재 진행 상황" Flutter 섹션에 전투 시뮬 사이클 A 완료 한 줄 추가, "다음 작업"에서 2.5D 전투 보드를 **사이클 B(렌더+통합)**로 구체화. 예시 편집:
- Flutter 섹션에 추가: `- features/battle/sim/ — 순수 Dart 전투 시뮬 코어(BattleSim·결정적 틱·레인 타깃팅·에너지/핸드 큐·AI·골든/리플레이). 렌더·효과 미구현.`
- "다음 작업" 1번을 `2.5D 전투 보드 → 사이클 B: Flame 렌더(플레이스홀더)+HUD+홈 "전투 시작" 연동+결과 화면(시뮬 BattleState 소비). 이후 사이클 C: 효과 ability.`로 갱신.
- card_element 추출 메모: `CardElement/elementMultiplier는 lib/data/models/card_element.dart(순수)로 분리, game_models가 re-export.`

- [ ] **Step 4: 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md
git commit -m "docs: 전투 시뮬 사이클 A 완료 반영(CLAUDE.md)"
```

---

## Self-Review 메모

- **스펙 커버리지(사이클 A=스펙 1–6단계 + 설계 문서)**:
  - 필드·엔티티·틱·BattleState(설계 §4·5·8·9) → Task 5·6·7·10·11.
  - 이동+타깃팅+교전+사망(§6) → Task 9·12. 레인 스코프 [필수1]·킹 수렴 [필수2]는 targeting의 같은-레인 필터 + 구조물 타깃 순서로 실현(Task 9).
  - 타입 배수(§3) → Task 2·8.
  - 타워+승리판정(§5·9) → Task 6·13. 킹 처음부터 활성·동점 무승부.
  - 에너지·핸드 큐·DeployInput(§7·9 [보강]) → Task 10·11. 핸드 RNG-free 큐, FIFO 다중 배치.
  - 단순 AI(§10) → Task 14. 공통 BattleInput.
  - card_element 추출(§3) → Task 2. 순수성 가드 → Task 16. 골든/리플레이+ASCII [보강] → Task 15.
  - aggroRadius vs attackRange 분리(§7) → Task 5 불변식 + Task 9.
- **플레이스홀더 스캔**: 코드 블록은 모두 실제 구현. Task 12 Step 3b에서 임시 쿨다운 루프 제거를 명시(중간 단계 정리). placeholder 없음.
- **타입 일관성**: `Owner`/`Lane`(battle_field) · `UnitSpec`/`DeckSpec`(unit_spec) · `Entity.unit/structure`(entity) · `acquireTarget`/`stepToward`(targeting) · `damageFor`/`applyAttack`(combat) · `BattleState`/`EntitySnapshot`/`BattleResult`(battle_state) · `BattleSim(meDeck,aiDeck,seed)`·`applyInput`·`deployAi`·`tick`·`state`·`result`(battle_sim) · `Commander.decide`·`AiCommander(owner,seed)`·`BattleRunner(sim,meCommander,aiCommander).step`(commander/runner) — 정의처와 사용처(테스트·상호 호출) 시그니처 일치.
- **범위**: 사이클 A만. 렌더·HUD·홈 통합·효과 ability 제외(사이클 B·C).
