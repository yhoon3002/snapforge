# 전투 사이클 D (이동/배치 모델 교체 + 최소 모션) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 레인 레일 이동 모델을 CR식 자유 배치 + 강/다리2 + 근접 타깃 + 다리 라우팅으로 교체하고, 공격 lunge·피격 flash만 기존 평면 렌더에 얹어 이동/배치 손맛을 검증한다.

**Architecture:** `Lane`을 sim에서 완전 제거(킹/타워는 `isKing`, 좌우는 스폰 위치). `DeployInput`은 lane→`Vec2 pos`. 이동은 강 반대편이면 최근접 다리로 우회 후 직행(강 구간 x를 다리 폭에 하드 클램프 → 코너 컷 금지). 교전은 same-side일 때만. 틱 파이프라인·에너지/핸드·승리·Commander 메커니즘·결정성·`battle_config`는 불변.

**Tech Stack:** 순수 Dart 시뮬, Flutter/Flame 렌더, `flutter_test`.

설계: `docs/superpowers/specs/2026-06-18-battle-movement-cycle-d-design.md`.

작업 디렉터리: 경로는 `apps/mobile/` 기준. 명령은 `cd apps/mobile`. 브랜치: Task 1에서 `feat/battle-movement-cycle-d`.

> **실행 주의:** Task 2는 `Lane` 제거가 여러 파일에 동시 파급되는 **원자적 교체**다(중간 상태는 컴파일 불가). 한 태스크로 끝까지 적용하고 마지막에 전체 그린을 확인한다. 큰 태스크이므로 inline 실행 또는 단일 유능 모델 권장.

---

## File Structure

- sim 교체: `battle_field.dart`(강·다리·헬퍼, Lane 제거), `entity.dart`(lane 제거), `input.dart`(DeployInput pos), `battle_state.dart`(snapshot lane 제거), `battle_sim.dart`(pos 스폰·snapshot·same-side 교전·분리 호출), `targeting.dart`(근접+라우팅), `ai_commander.dart`(pos), `human_commander.dart`(pos).
- sim 신규: `collision.dart`(`separateEntities` 결정적 분리) + `battle_config.dart` 충돌 상수 3개(명시적 예외).
- render: `battle_screen.dart`(탭→pos), `battle_controller.dart`(prevState/damagedThisStep), `render/battle_game.dart`(강·다리·lunge·flash).
- 테스트: 모델 변경에 맞춰 `test/battle/*` 갱신.

---

## Task 1: 브랜치 생성

- [ ] **Step 1**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git checkout -b feat/battle-movement-cycle-d
git branch --show-current
```
Expected: `feat/battle-movement-cycle-d`

---

## Task 2: 이동/배치 모델 원자적 교체 (sim + 입력 + 화면 + 테스트)

`Lane` 제거 + `DeployInput` pos + 근접 타깃 + 다리 라우팅을 한 번에 적용. 끝에서 전체 스위트 그린.

**Files:** Modify (lib) `sim/battle_field.dart`, `sim/entity.dart`, `sim/input.dart`, `sim/battle_state.dart`, `sim/battle_sim.dart`, `sim/targeting.dart`, `sim/ai_commander.dart`, `sim/human_commander.dart`, `battle_screen.dart`. Modify (test) `battle_field_test.dart`, `entity_test.dart`, `targeting_test.dart`, `battle_state_test.dart`, `battle_sim_deploy_test.dart`, `battle_sim_combat_test.dart`, `battle_sim_victory_test.dart`, `battle_golden_test.dart`, `battle_controller_test.dart`, `human_commander_test.dart`.

### Step 1 — battle_field.dart (전체 교체)

`apps/mobile/lib/features/battle/sim/battle_field.dart`:
```dart
import 'battle_config.dart';
import 'vec2.dart';

enum Owner { me, ai }

/// 타워 스폰 명세(BattleSim 초기화 시 구조물 엔티티 생성). 좌/우는 위치(pos)일 뿐.
class TowerSpec {
  final Owner owner;
  final bool isKing;
  final Vec2 pos;
  final double hp;
  final double attack;
  final double range;
  final int attackIntervalTicks;
  const TowerSpec({
    required this.owner,
    required this.isKing,
    required this.pos,
    required this.hp,
    required this.attack,
    required this.range,
    required this.attackIntervalTicks,
  });
}

/// 필드 기하·강·다리 helper. 순수 정적 함수. (config 불변 — 강/다리 상수는 여기 const)
class BattleField {
  // 강 띠 반높이 / 다리 반폭 / 다리 중심 x (좌·우, 타워 x와 정렬)
  static const double riverHalf = 24;
  static const double bridgeHalfWidth = 28;
  static const List<double> bridgesX = [72, 288];

  static Owner enemyOf(Owner o) => o == Owner.me ? Owner.ai : Owner.me;

  /// me는 강 이남(y>river), ai는 강 이북(y<river). x는 자유(필드 범위는 호출측 클램프).
  static bool inDeployZone(Owner o, Vec2 pos) => o == Owner.me
      ? pos.y > BattleConfig.riverY
      : pos.y < BattleConfig.riverY;

  /// 강 같은 편인가(둘 다 강 위 또는 둘 다 아래). y==river는 위쪽(ai) 편으로 취급.
  static bool sameSide(Vec2 a, Vec2 b) =>
      (a.y < BattleConfig.riverY) == (b.y < BattleConfig.riverY);

  /// 강 띠 안인가.
  static bool inRiverBand(Vec2 p) =>
      (p.y - BattleConfig.riverY).abs() <= riverHalf;

  /// 가장 가까운 다리 중심 x(동률은 작은 x=왼쪽).
  static double nearestBridgeX(double x) {
    var best = bridgesX.first;
    var bestD = (x - best).abs();
    for (final b in bridgesX) {
      final d = (x - b).abs();
      if (d < bestD) {
        bestD = d;
        best = b;
      }
    }
    return best;
  }

  /// 어떤 다리의 폭(±bridgeHalfWidth) 안인가.
  static bool nearBridgeX(double x) {
    for (final b in bridgesX) {
      if ((x - b).abs() <= bridgeHalfWidth) return true;
    }
    return false;
  }

  /// x를 가장 가까운 다리 폭으로 클램프.
  static double clampToNearestBridge(double x) {
    final b = nearestBridgeX(x);
    return x.clamp(b - bridgeHalfWidth, b + bridgeHalfWidth);
  }

  static double _kingY(Owner o) =>
      o == Owner.ai ? 48 : BattleConfig.fieldH - 48;
  static double _towerY(Owner o) =>
      o == Owner.ai ? 192 : BattleConfig.fieldH - 192;

  static Vec2 kingPos(Owner o) => Vec2(BattleConfig.fieldW / 2, _kingY(o));

  static List<TowerSpec> towersFor(Owner o) => [
        TowerSpec(
          owner: o,
          isKing: true,
          pos: kingPos(o),
          hp: BattleConfig.kingHp,
          attack: BattleConfig.kingAttack,
          range: BattleConfig.kingRange,
          attackIntervalTicks: BattleConfig.kingAttackIntervalTicks,
        ),
        for (final bx in bridgesX)
          TowerSpec(
            owner: o,
            isKing: false,
            pos: Vec2(bx, _towerY(o)),
            hp: BattleConfig.laneTowerHp,
            attack: BattleConfig.laneTowerAttack,
            range: BattleConfig.laneTowerRange,
            attackIntervalTicks: BattleConfig.laneTowerAttackIntervalTicks,
          ),
      ];
}
```

### Step 2 — entity.dart (lane 제거)

`apps/mobile/lib/features/battle/sim/entity.dart`: 다음 4곳을 수정.
- `final Lane lane;` 줄 삭제.
- private 생성자 `Entity._({ ... required this.lane, ... })`에서 `required this.lane,` 삭제.
- `factory Entity.unit({... required Lane lane, ...})`에서 `required Lane lane,` 파라미터 삭제, 본문 `lane: lane,` 삭제.
- `factory Entity.structure`: `cardId: spec.isKing ? 'king' : 'tower-${spec.lane!.name}',` → `cardId: spec.isKing ? 'king' : 'tower',`, 그리고 본문 `lane: spec.lane ?? Lane.center,` 삭제.

(`import 'battle_field.dart';`는 `Owner`/`TowerSpec` 때문에 유지.)

### Step 3 — input.dart (DeployInput pos)

`apps/mobile/lib/features/battle/sim/input.dart` 전체 교체:
```dart
import 'vec2.dart';

/// AI/사람/네트워크 공통 전투 입력.
sealed class BattleInput {
  final int tick;
  const BattleInput(this.tick);
}

/// 카드 배치 입력. pos = 논리 좌표(자유 배치). 검증/클램프는 BattleSim.
class DeployInput extends BattleInput {
  final String cardId;
  final Vec2 pos;
  const DeployInput({
    required this.cardId,
    required this.pos,
    required int tick,
  }) : super(tick);
}
```

### Step 4 — battle_state.dart (snapshot lane 제거)

`apps/mobile/lib/features/battle/sim/battle_state.dart`의 `class EntitySnapshot`에서 `final Lane lane;` 필드와 생성자의 `required this.lane,`를 삭제. (`import 'battle_field.dart';`는 `Owner` 때문에 유지.)

### Step 5 — battle_sim.dart (pos 스폰 · snapshot · same-side 교전)

`apps/mobile/lib/features/battle/sim/battle_sim.dart`:

(a) `_deployFor`의 스폰부 — 아래 두 줄
```dart
    final pos = BattleField.spawnPos(owner, d.lane, depthY: d.depthY);
    if (!BattleField.inDeployZone(owner, pos)) return; // 배치구역 밖
    _entities.add(
        Entity.unit(id: _nextId++, owner: owner, spec: spec, lane: d.lane, pos: pos));
```
을 다음으로 교체:
```dart
    final pos = Vec2(d.pos.x.clamp(0.0, BattleConfig.fieldW), d.pos.y);
    if (!BattleField.inDeployZone(owner, pos)) return; // 배치구역 밖
    _entities.add(
        Entity.unit(id: _nextId++, owner: owner, spec: spec, pos: pos));
```
(`import 'vec2.dart';`가 battle_sim에 없으면 추가.)

(b) 스냅샷 생성의 `lane: e.lane,` 줄 삭제(`EntitySnapshot(...)` 내부).

(c) `_stepEntities`의 교전 단계 — 사거리 검사 줄
```dart
      if (e.pos.distanceTo(target.pos) > e.range) continue;
```
다음 줄에 same-side 게이트 추가(바로 아래에 삽입):
```dart
      if (!BattleField.sameSide(e.pos, target.pos)) continue; // 강 건너 공격 불가(v1: 구조물 포함)
```

### Step 6 — targeting.dart (전체 교체: 근접 + 다리 라우팅)

`apps/mobile/lib/features/battle/sim/targeting.dart` 전체 교체:
```dart
import 'battle_config.dart';
import 'battle_field.dart';
import 'entity.dart';
import 'vec2.dart';

/// 비구조 유닛 타깃: aggro 내 2D 최근접 적 유닛, 없으면 최근접 적 구조물. id 타이브레이크.
Entity? acquireTarget(Entity unit, List<Entity> all) {
  if (unit.isStructure) return _structureTarget(unit, all);
  final enemy = BattleField.enemyOf(unit.owner);
  Entity? bestUnit;
  var bu = double.infinity;
  Entity? bestStruct;
  var bs = double.infinity;
  for (final e in all) {
    if (e.owner != enemy || !e.isAlive) continue;
    final d = unit.pos.distanceTo(e.pos);
    if (e.isStructure) {
      if (d < bs || (d == bs && (bestStruct == null || e.id < bestStruct.id))) {
        bs = d;
        bestStruct = e;
      }
    } else {
      if (d <= BattleConfig.aggroRadius &&
          (d < bu || (d == bu && (bestUnit == null || e.id < bestUnit.id)))) {
        bu = d;
        bestUnit = e;
      }
    }
  }
  return bestUnit ?? bestStruct;
}

/// 구조물 타깃: 사거리 내 2D 최근접 적.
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

/// 이동 목표(다리 라우팅, 코너 컷 금지). 같은 편=직행 / 미건넘·다리밖=다리입구 / 미건넘·다리안=x고정 y전진.
Vec2 moveGoal(Entity unit, Entity target) {
  if (BattleField.sameSide(unit.pos, target.pos)) return target.pos;
  if (!BattleField.nearBridgeX(unit.pos.x)) {
    return Vec2(BattleField.nearestBridgeX(unit.pos.x), BattleConfig.riverY);
  }
  return Vec2(BattleField.nearestBridgeX(unit.pos.x), target.pos.y);
}

/// 타깃을 향해 한 틱 이동/공격. 같은 편+사거리 내면 attacking(정지), 아니면 라우팅 이동.
/// 강 구간에서는 x를 다리 폭으로 하드 클램프(코너 컷 방지).
void stepToward(Entity unit, Entity target) {
  final sameSide = BattleField.sameSide(unit.pos, target.pos);
  if (sameSide && unit.pos.distanceTo(target.pos) <= unit.range) {
    unit.state = EntityState.attacking;
    return;
  }
  unit.state = EntityState.moving;
  if (unit.moveSpeedPerTick <= 0) return;
  final goal = moveGoal(unit, target);
  final dir = (goal - unit.pos).normalized();
  unit.facing = dir;
  var next = unit.pos + dir.scale(unit.moveSpeedPerTick);
  // 건너는 중(목표와 반대편)이고 강 띠 안이면 x를 다리 폭으로 클램프
  if (!BattleField.sameSide(next, target.pos) && BattleField.inRiverBand(next)) {
    next = Vec2(BattleField.clampToNearestBridge(next.x), next.y);
  }
  unit.pos = next;
}
```

### Step 7 — ai_commander.dart (pos)

`apps/mobile/lib/features/battle/sim/ai_commander.dart` 전체 교체:
```dart
import 'battle_config.dart';
import 'battle_field.dart';
import 'battle_rng.dart';
import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';
import 'vec2.dart';

/// 단순 AI: 쿨다운마다 핸드 첫 카드를 내 절반 임의 x·고정 깊이에 배치 시도.
/// 시드 RNG → 결정적. 검증/거부는 BattleSim.
class AiCommander extends Commander {
  final Owner owner;
  final BattleRng _rng;
  static const int _deployCooldownTicks = 30;
  static const double _margin = 40;
  int _lastDeployTick = -1000;

  AiCommander(this.owner, {required int seed}) : _rng = BattleRng(seed);

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (tick - _lastDeployTick < _deployCooldownTicks) return const [];
    final hand = owner == Owner.me ? state.meHand : state.aiHand;
    final energy = owner == Owner.me ? state.meEnergy : state.aiEnergy;
    if (hand.isEmpty || energy < 1) return const [];
    final span = BattleConfig.fieldW - 2 * _margin;
    final x = _margin + _rng.nextInt(span.toInt()).toDouble();
    final y = owner == Owner.me ? BattleConfig.meSpawnY : BattleConfig.aiSpawnY;
    _lastDeployTick = tick;
    return [DeployInput(cardId: hand.first, pos: Vec2(x, y), tick: tick)];
  }
}
```

### Step 8 — human_commander.dart (pos)

`apps/mobile/lib/features/battle/sim/human_commander.dart` 전체 교체:
```dart
import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';
import 'vec2.dart';

/// 플레이어 입력 Commander. UI가 enqueueDeploy(cardId, pos)로 의도 적재 →
/// decide()가 적용 시점 틱으로 스탬프해 비운다. 러너/시뮬 무변경(meCommander).
class HumanCommander extends Commander {
  final List<_DeployIntent> _queued = [];

  void enqueueDeploy(String cardId, Vec2 pos) =>
      _queued.add(_DeployIntent(cardId, pos));

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (_queued.isEmpty) return const [];
    final out = <BattleInput>[
      for (final q in _queued)
        DeployInput(cardId: q.cardId, pos: q.pos, tick: tick)
    ];
    _queued.clear();
    return out;
  }
}

class _DeployIntent {
  final String cardId;
  final Vec2 pos;
  _DeployIntent(this.cardId, this.pos);
}
```

### Step 9 — battle_screen.dart (탭→pos)

`apps/mobile/lib/features/battle/battle_screen.dart`:
- `import 'sim/battle_field.dart';`는 유지(Owner). `Lane` 미사용.
- `_onFieldTapUp`의
```dart
    final lane = _laneForX(logical.x);
    controller.enqueueDeploy(cardId, lane, logical.y);
```
를
```dart
    controller.enqueueDeploy(cardId, logical);
```
로 교체. (`controller.enqueueDeploy`는 Task 3에서 `(cardId, Vec2 pos)` 시그니처가 됨 — 아래 주의. 본 Task에서는 BattleController.enqueueDeploy도 함께 pos로 바꿔야 컴파일됨.)
- `Lane _laneForX(...) { ... }` 메서드 전체 삭제.

> ⚠️ `BattleController.enqueueDeploy`도 이 Task에서 함께 `(String cardId, Vec2 pos)`로 바꿔야 화면이 컴파일된다. battle_controller.dart의
> `void enqueueDeploy(String cardId, Lane lane, double? depthY) => human.enqueueDeploy(cardId, lane, depthY);`
> 를 `void enqueueDeploy(String cardId, Vec2 pos) => human.enqueueDeploy(cardId, pos);`로 교체하고, battle_controller.dart 상단에 `import 'sim/vec2.dart';` 추가, `import 'sim/battle_field.dart';`에서 Lane은 더 이상 안 쓰지만 Owner는 씀(유지). (battle_controller의 나머지 보간/timestep은 Task 3에서 다룸 — 여기선 enqueueDeploy 시그니처만.)

### Step 10 — 테스트 갱신 (모델 변경 반영)

아래 테스트들을 새 API로 갱신한다. 핵심 변환:
- `DeployInput(cardId: ..., lane: Lane.X, tick: t)` → `DeployInput(cardId: ..., pos: Vec2(x, y), tick: t)`.
- `c.enqueueDeploy(cardId, Lane.center, null)` → `c.enqueueDeploy(cardId, Vec2(x, y))`.
- `h.enqueueDeploy('a', Lane.left, 400)` → `h.enqueueDeploy('a', const Vec2(72, 400))`.
- `EntitySnapshot(... lane: Lane.X ...)` → lane 인자 삭제.
- `Entity.unit(... lane: Lane.X ...)` → lane 인자 삭제.
- `import '.../battle_field.dart'`로 들어오던 `Lane`/`laneCenterX` 등은 제거.
- 헬퍼에서 me 배치는 `y = 400`(강 이남, me 진영)·적당 x, ai는 `y = 200`.

구체 파일별:

**`test/battle/battle_field_test.dart`** — Lane 의존 테스트 전체를 새 헬퍼 기준으로 교체:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

void main() {
  test('enemyOf', () {
    expect(BattleField.enemyOf(Owner.me), Owner.ai);
    expect(BattleField.enemyOf(Owner.ai), Owner.me);
  });
  test('배치구역: me는 강 이남, ai는 이북 (x 자유)', () {
    expect(BattleField.inDeployZone(Owner.me, const Vec2(10, 400)), isTrue);
    expect(BattleField.inDeployZone(Owner.me, const Vec2(350, 400)), isTrue);
    expect(BattleField.inDeployZone(Owner.me, const Vec2(180, 100)), isFalse);
  });
  test('타워: 진영당 킹1 + 타워2', () {
    final t = BattleField.towersFor(Owner.ai);
    expect(t.length, 3);
    expect(t.where((s) => s.isKing).length, 1);
    expect(BattleField.kingPos(Owner.ai), const Vec2(180, 48));
  });
  test('다리/강 헬퍼', () {
    expect(BattleField.bridgesX, [72, 288]);
    expect(BattleField.nearestBridgeX(70), 72);
    expect(BattleField.nearestBridgeX(300), 288);
    expect(BattleField.nearestBridgeX(180), 72); // 동률 → 왼쪽
    expect(BattleField.nearBridgeX(72), isTrue);
    expect(BattleField.nearBridgeX(180), isFalse);
    expect(BattleField.clampToNearestBridge(180), closeTo(100, 1e-9)); // 72+28
    expect(BattleField.sameSide(const Vec2(0, 400), const Vec2(0, 410)), isTrue);
    expect(BattleField.sameSide(const Vec2(0, 400), const Vec2(0, 100)), isFalse);
    expect(BattleField.inRiverBand(const Vec2(0, 320)), isTrue);
    expect(BattleField.inRiverBand(const Vec2(0, 400)), isFalse);
  });
}
```

**`test/battle/targeting_test.dart`** — 전체 교체(근접·라우팅):
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/targeting.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _u(int id, Owner o, Vec2 pos, {int speed = 20}) => Entity.unit(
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
      pos: pos,
    );

List<Entity> _aiTowers() {
  final s = BattleField.towersFor(Owner.ai);
  return [for (var i = 0; i < s.length; i++) Entity.structure(id: 100 + i, spec: s[i])];
}

void main() {
  test('근접: aggro 내 최근접 적 유닛 선택, 원거리 적 무시→구조물 폴백', () {
    final me = _u(1, Owner.me, const Vec2(180, 360));
    final near = _u(2, Owner.ai, Vec2(180, 360 - BattleConfig.aggroRadius + 5));
    final far = _u(3, Owner.ai, Vec2(180, 360 - BattleConfig.aggroRadius - 50));
    expect(acquireTarget(me, [me, near, far, ..._aiTowers()])!.id, 2);
    // near 제거 시 far는 aggro 밖 → 구조물 폴백
    expect(acquireTarget(me, [me, far, ..._aiTowers()])!.isStructure, isTrue);
  });

  test('다리 라우팅: 반대편 목표로 갈 때 강 구간 모든 틱 x∈다리폭, 건넌 뒤 접근', () {
    // me 유닛(중앙, 강 이남) → 적 킹(중앙, 강 이북). 중앙은 다리 아님 → 다리로 우회.
    // 이 테스트는 stepToward만 직접 구동(전투 없음) — 유닛은 죽지 않고 끝까지 이동.
    final unit = _u(1, Owner.me, const Vec2(180, 460), speed: 60);
    final king = _aiTowers().firstWhere((e) => e.isKing);
    var crossedBandTicks = 0;
    for (var i = 0; i < 600; i++) {
      stepToward(unit, king);
      if (BattleField.inRiverBand(unit.pos) &&
          !BattleField.sameSide(unit.pos, king.pos)) {
        // 강 띠에서 건너는 중이면 x는 어떤 다리 폭 안이어야(코너 컷 금지)
        expect(BattleField.nearBridgeX(unit.pos.x), isTrue,
            reason: 'tick $i pos=${unit.pos}');
        crossedBandTicks++;
      }
      if (unit.state == EntityState.attacking) break;
    }
    expect(crossedBandTicks, greaterThan(0)); // 실제로 강을 건넜다
    expect(unit.state, EntityState.attacking); // 최종 같은 편 + 사거리 도달
  });

  test('사거리 안이라도 강 건너편이면 공격 안 하고 이동(same-side 게이트)', () {
    // 강 띠 양쪽, 거리 17 < range(22) 이지만 반대편 → attacking 아님
    final unit = _u(1, Owner.me, const Vec2(72, 335), speed: 40);
    final enemyAcross = _u(2, Owner.ai, const Vec2(72, 318));
    expect(unit.pos.distanceTo(enemyAcross.pos), lessThan(unit.range));
    stepToward(unit, enemyAcross);
    expect(unit.state, EntityState.moving);
  });
}
```

**`test/battle/entity_test.dart`** — `Entity.unit(...)`에서 `lane:` 인자 삭제; 구조물 테스트는 `cardId`가 `'king'`/`'tower'`임을 반영(직접 cardId 단언이 없으면 그대로). `import battle_field`의 `Lane` 미사용. 기존 파생값 단언은 유지.

**`test/battle/battle_state_test.dart`** — `EntitySnapshot(...)` 두 곳에서 `lane: Lane.X,` 인자 삭제, `import`의 Lane 제거. `DeployInput` 테스트는 `DeployInput(cardId: 'c1', pos: const Vec2(72, 400), tick: 5)`로 바꾸고 `expect(d.pos, const Vec2(72,400))`로.

**`test/battle/battle_sim_deploy_test.dart`** — 모든 `DeployInput(cardId: ..., lane: Lane.X, tick: t)` → `DeployInput(cardId: ..., pos: Vec2(x, 400), tick: t)` (me 배치=강 이남 y=400; 좌=Vec2(72,400), 우=Vec2(288,400), 중앙=Vec2(180,400)). 에너지 부족 테스트의 두 입력은 서로 다른 x(예: 72,288)로.

**`test/battle/battle_sim_combat_test.dart`** — `DeployInput(... lane: Lane.left ...)` → `pos: const Vec2(72, 400)`. 나머지 단언(타워 피해·crown)은 유지(유닛이 좌측 다리로 라우팅해 적 좌타워 도달).

**`test/battle/battle_sim_victory_test.dart`** — 킹 파괴 테스트의 `lane: Lane.center` → `pos: const Vec2(180, 400)`. 무승부 테스트는 배치 없음(변경 없음).

**`test/battle/battle_golden_test.dart`** — `DeployInput(... lane: Lane.center ...)`(me)·`deployAi(DeployInput(... lane: Lane.center ...))` → 각각 `pos: const Vec2(180, 400)`(me), `pos: const Vec2(180, 240)`(ai, 강 이북). 리플레이 결정성·ASCII 단언은 유지.

**`test/battle/battle_controller_test.dart`** — `c.enqueueDeploy(cardId, Lane.center, null)` → `c.enqueueDeploy(cardId, const Vec2(180, 400))`. `import battle_field`의 Lane 제거(Owner는 유지). Vec2 import 추가.

**`test/battle/human_commander_test.dart`** — `h.enqueueDeploy('a', Lane.left, 400)` → `h.enqueueDeploy('a', const Vec2(72, 400))`; 단언 `d.lane`/`d.depthY` → `expect(d.pos, const Vec2(72, 400))`; import의 Lane 제거, Vec2 추가.

### Step 11 — 전체 그린 + 분석

Run: `cd apps/mobile && flutter analyze lib test && flutter test`
Expected: analyze No issues(사전존재 capture_screen 경고 제외), **전체 통과**. (battle_runner_test·battle_hud_test·battle_screen_test·unit_adapter_test 등은 시그니처 변경 영향 없거나 위 변환으로 통과.) 순수성 가드 통과.

> 만약 `battle_sim_combat_test`/`golden`이 라우팅 변경으로 미세하게 깨지면(예: 좌측 유닛이 좌 다리로 라우팅해도 타워 도달 틱이 달라짐), 단언을 "타워 HP 감소 or 파괴"처럼 완화하지 말고 **틱 수를 늘려**(예 600→900) 도달을 보장하라. 결정성·근접 도달은 유지되어야 한다.

### Step 12 — 커밋
```bash
cd apps/mobile
git add lib/features/battle/sim lib/features/battle/battle_screen.dart lib/features/battle/battle_controller.dart test/battle
git commit -m "feat(battle): 이동/배치 모델 교체(자유배치·강/다리·근접·다리 라우팅, Lane 제거)"
```

---

## Task 3: 충돌·분리 패스 (collision.dart) — 겹침 방지 [추가 필수]

모델 교체(Task 2)가 컴파일·그린된 뒤 추가. 결정적 분리 패스(순수). 강은 통과 불가 구역이라 분리도 다리 코리도로 클램프(물 진입·낙하 없음).

**Files:** Modify `sim/battle_config.dart`, `sim/battle_sim.dart`. Create `sim/collision.dart`, `test/battle/collision_test.dart`.

### Step 1 — battle_config에 충돌 상수 추가

`apps/mobile/lib/features/battle/sim/battle_config.dart`의 `BattleConfig` 클래스 끝(마지막 상수 뒤, 닫는 `}` 직전)에 추가:
```dart

  // 충돌·분리 (사이클 D — 겹침 방지). 에너지/스탯 페이싱과 무관한 신규 튜닝값.
  static const double unitCollisionRadius = 10;
  static const double towerObstacleRadius = 24;
  static const int separationIterations = 2;
```

### Step 2 — 실패 테스트 작성

`apps/mobile/test/battle/collision_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/collision.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _u(int id, Vec2 pos) => Entity.unit(
      id: id,
      owner: Owner.me,
      spec: const UnitSpec(
          cardId: 'u',
          element: CardElement.metal,
          attack: 20,
          health: 50,
          speed: 20,
          special: 10,
          cost: 2),
      pos: pos,
    );

void main() {
  test('겹쳐 배치 두 유닛 → 분리(거리 ≥ 두 반경합)', () {
    final a = _u(1, const Vec2(180, 400));
    final b = _u(2, const Vec2(180, 400)); // 완전 겹침
    separateEntities([a, b]);
    expect(a.pos.distanceTo(b.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6));
  });

  test('타워에 밀착한 유닛 → 타워 반경 밖 유지(타워 고정)', () {
    final spec = BattleField.towersFor(Owner.ai).firstWhere((s) => s.isKing);
    final tower = Entity.structure(id: 100, spec: spec);
    final u = _u(1, spec.pos); // 타워와 같은 위치
    separateEntities([u, tower]);
    expect(
        u.pos.distanceTo(tower.pos),
        greaterThanOrEqualTo(BattleConfig.unitCollisionRadius +
            BattleConfig.towerObstacleRadius -
            1e-6));
    expect(tower.pos, spec.pos); // 타워 안 밀림
  });

  test('다리 위 두 유닛 → y축으로 반경 합 이상 분리(Δy>Δx) + 코리도 유지', () {
    final a = _u(1, const Vec2(72, 315)); // 다리(강 띠) 위 겹침
    final b = _u(2, const Vec2(72, 325));
    separateEntities([a, b]);
    expect(a.pos.distanceTo(b.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6));
    expect((a.pos.y - b.pos.y).abs(),
        greaterThan((a.pos.x - b.pos.x).abs())); // y축 분리
    expect(BattleField.nearBridgeX(a.pos.x), isTrue);
    expect(BattleField.nearBridgeX(b.pos.x), isTrue);
  });

  test('강 띠 다수 유닛 → 다리 코리도 안 유지', () {
    final units = [for (var i = 0; i < 5; i++) _u(i + 1, Vec2(72.0 + i, 320))];
    separateEntities(units);
    for (final u in units) {
      expect(BattleField.nearBridgeX(u.pos.x), isTrue, reason: '${u.pos}');
    }
  });

  test('결정성: 동일 입력 2회 → 동일 위치', () {
    List<Vec2> run() {
      final us = [
        for (var i = 0; i < 6; i++) _u(i + 1, Vec2(180.0 + (i % 2), 400.0))
      ];
      separateEntities(us);
      return [for (final u in us) u.pos];
    }
    expect(run(), run());
  });
}
```

### Step 3 — 실패 확인

Run: `cd apps/mobile && flutter test test/battle/collision_test.dart`
Expected: FAIL — `collision.dart` 없음.

### Step 4 — collision.dart 구현

`apps/mobile/lib/features/battle/sim/collision.dart`:
```dart
import 'battle_config.dart';
import 'battle_field.dart';
import 'entity.dart';
import 'vec2.dart';

/// 결정적 분리 패스(겹침 방지). 이동 후 호출. RNG 없음, id 순.
/// 유닛–유닛 대칭 밀기, 유닛–타워(타워 고정) 밀기, 강 코리도·필드 경계 클램프(물 진입 금지).
void separateEntities(List<Entity> all) {
  final units = [
    for (final e in all)
      if (!e.isStructure && e.isAlive) e
  ]..sort((a, b) => a.id.compareTo(b.id));
  final towers = [
    for (final e in all)
      if (e.isStructure && e.isAlive) e
  ];
  const ur = BattleConfig.unitCollisionRadius;
  const uu = 2 * ur;
  const ut = ur + BattleConfig.towerObstacleRadius;

  for (var iter = 0; iter < BattleConfig.separationIterations; iter++) {
    // 유닛–유닛 (id 오름차순 쌍)
    for (var i = 0; i < units.length; i++) {
      for (var j = i + 1; j < units.length; j++) {
        final a = units[i];
        final b = units[j];
        final delta = b.pos - a.pos;
        final dist = delta.length;
        if (dist >= uu) continue;
        // 다리 코리도 안(둘 다 강 띠)이면 y축 분리(x는 코리도에 막힘 → 스태킹 방지)
        final onBridge =
            BattleField.inRiverBand(a.pos) && BattleField.inRiverBand(b.pos);
        if (dist < 1e-6) {
          if (onBridge) {
            final s = a.owner == Owner.me ? 1.0 : -1.0; // 작은 id 자기 편 쪽 y
            a.pos = Vec2(a.pos.x, a.pos.y + s * uu / 2);
            b.pos = Vec2(b.pos.x, b.pos.y - s * uu / 2);
          } else {
            a.pos = Vec2(a.pos.x - uu / 2, a.pos.y); // 작은 id ‑x
            b.pos = Vec2(b.pos.x + uu / 2, b.pos.y); // 큰 id +x
          }
          continue;
        }
        final push = (uu - dist) / 2;
        if (onBridge) {
          // y 작은 쪽 ‑y, 큰 쪽 +y (다리 긴 방향으로 줄 세움)
          if (a.pos.y <= b.pos.y) {
            a.pos = Vec2(a.pos.x, a.pos.y - push);
            b.pos = Vec2(b.pos.x, b.pos.y + push);
          } else {
            a.pos = Vec2(a.pos.x, a.pos.y + push);
            b.pos = Vec2(b.pos.x, b.pos.y - push);
          }
        } else {
          final dir = delta.scale(1 / dist);
          a.pos = a.pos - dir.scale(push);
          b.pos = b.pos + dir.scale(push);
        }
      }
    }
    // 유닛–타워 (타워 고정 — 유닛만 밀림)
    for (final u in units) {
      for (final t in towers) {
        final delta = u.pos - t.pos;
        final dist = delta.length;
        if (dist >= ut) continue;
        if (dist < 1e-6) {
          u.pos = Vec2(t.pos.x + ut, t.pos.y);
          continue;
        }
        u.pos = t.pos + delta.scale(ut / dist);
      }
    }
    // 강 코리도 + 필드 경계 클램프 (물 진입 금지, 코너컷 일관)
    for (final u in units) {
      var p = u.pos;
      if (BattleField.inRiverBand(p)) {
        p = Vec2(BattleField.clampToNearestBridge(p.x), p.y);
      }
      p = Vec2(p.x.clamp(0.0, BattleConfig.fieldW),
          p.y.clamp(0.0, BattleConfig.fieldH));
      u.pos = p;
    }
  }
}
```

### Step 5 — 통과 확인

Run: `cd apps/mobile && flutter test test/battle/collision_test.dart`
Expected: PASS (5 tests).

### Step 6 — battle_sim에 분리 패스 연결

`apps/mobile/lib/features/battle/sim/battle_sim.dart`:
- 상단 import에 `import 'collision.dart';` 추가.
- `_stepEntities`에서 이동(1단계) 직후·교전(2단계) 직전에 분리 호출. `// 2) 교전(id 오름차순)...` 주석 줄 바로 앞에 삽입:
```dart
    // 1.5) 분리(겹침 방지) — 이동 후, 교전 전
    separateEntities(_entities);

```

### Step 7 — 전체 그린 + 분석

Run: `cd apps/mobile && flutter test && flutter analyze lib/features/battle`
Expected: 전체 통과; analyze No issues; 순수성 가드 통과(collision.dart 순수).
> 분리로 위치가 미세 변동해 `battle_sim_combat`/`golden`의 타이밍이 흔들리면, 단언을 완화하지 말고 **틱 수를 늘려** 도달을 보장하라(결정성·근접 도달 유지).

### Step 8 — 커밋
```bash
cd apps/mobile
git add lib/features/battle/sim/collision.dart lib/features/battle/sim/battle_config.dart lib/features/battle/sim/battle_sim.dart test/battle/collision_test.dart
git commit -m "feat(battle): 결정적 충돌·분리 패스(겹침 방지, 타워 장애물, 다리 코리도)"
```

---

## Task 4: 렌더 모션 — prevState/피해감지 + 강·다리 그리기 + lunge·flash

**Files:** Modify `battle_controller.dart`, `render/battle_game.dart`. Test `test/battle/battle_controller_test.dart`(damagedThisStep 추가).

### Step 1 — battle_controller: prevState + damagedThisStep (실패 테스트)

`test/battle/battle_controller_test.dart`에 추가(기존 import에 맞춰):
```dart
  test('damagedThisStep: 직전 틱 hp 하락 엔티티 id 집합', () {
    final c = _ctrl();
    // 양측 유닛을 가깝게 배치해 교전 유도 후 여러 틱 진행
    c.enqueueDeploy(c.state.meHand.first, const Vec2(180, 340));
    c.advance(1 / 30);
    // prevState 접근 가능
    expect(c.prevState, isNotNull);
    // 충분히 진행하면 어느 시점엔 피해 발생(타워 사격 등)
    var sawDamage = false;
    for (var i = 0; i < 300; i++) {
      c.advance(1 / 30);
      if (c.damagedThisStep().isNotEmpty) sawDamage = true;
    }
    expect(sawDamage, isTrue);
  });
```

### Step 2 — 실패 확인

Run: `cd apps/mobile && flutter test test/battle/battle_controller_test.dart`
Expected: FAIL — `prevState`/`damagedThisStep` 없음.

### Step 3 — battle_controller에 추가

`apps/mobile/lib/features/battle/battle_controller.dart`의 `BattleController` 클래스에 추가(예: `state` getter 근처):
```dart
  BattleState get prevState => _prev;

  /// 직전 스텝에서 hp가 감소한(피격) 엔티티 id 집합. 렌더 flash용(sim 무변경).
  Set<int> damagedThisStep() {
    final prevHp = {for (final e in _prev.entities) e.id: e.hp};
    final out = <int>{};
    for (final e in _current.entities) {
      final ph = prevHp[e.id];
      if (ph != null && e.hp < ph) out.add(e.id);
    }
    return out;
  }
```

### Step 4 — 통과 확인

Run: `cd apps/mobile && flutter test test/battle/battle_controller_test.dart`
Expected: PASS.

### Step 5 — battle_game: 강·다리 그리기 + lunge + flash

`apps/mobile/lib/features/battle/render/battle_game.dart`:

(a) import에 추가:
```dart
import '../sim/entity.dart';
```

(b) `_drawField`의 레인 선 루프
```dart
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (final x in BattleConfig.laneX) {
      canvas.drawLine(vp.logicalToScreen(Vec2(x, 0)),
          vp.logicalToScreen(Vec2(x, BattleConfig.fieldH)), linePaint);
    }
```
를 다리 2칸 그리기로 교체:
```dart
    final bridgePaint = Paint()..color = const Color(0xFF6B5836);
    for (final bx in BattleField.bridgesX) {
      final tl = vp.logicalToScreen(
          Vec2(bx - BattleField.bridgeHalfWidth, BattleConfig.riverY - 14));
      final br = vp.logicalToScreen(
          Vec2(bx + BattleField.bridgeHalfWidth, BattleConfig.riverY + 14));
      canvas.drawRect(Rect.fromLTRB(tl.dx, tl.dy, br.dx, br.dy), bridgePaint);
    }
```

(c) `_drawEntities`에서 중심 계산 직후에 lunge + flash 반영. 기존
```dart
      final center = vp.logicalToScreen(Vec2(p.x, p.y));
      final color = colorForElement(e.element);
```
을 다음으로 교체:
```dart
      // 공격 lunge: attacking이면 facing 방향으로 약간 돌출
      var lx = p.x, ly = p.y;
      if (e.state == 'attacking') {
        lx += e.facing.x * 4;
        ly += e.facing.y * 4;
      }
      final center = vp.logicalToScreen(Vec2(lx, ly));
      // 피격 flash: 직전 스텝 피해 입은 엔티티는 흰색 틴트
      final flash = _damaged.contains(e.id);
      final color =
          flash ? Colors.white : colorForElement(e.element);
```
그리고 `_drawEntities` 시작부에 `final _damaged = controller.damagedThisStep();`를 추가(루프 전):
```dart
  void _drawEntities(Canvas canvas, BattleViewport vp) {
    final positions = {for (final r in controller.renderEntities()) r.id: r};
    final _damaged = controller.damagedThisStep();
    for (final e in controller.state.entities) {
```
(`EntitySnapshot.state`는 문자열, `facing`은 Vec2 — 기존 스냅샷 필드 사용. lane 제거와 무관.)

### Step 6 — 분석 + 스모크 + 커밋

Run: `cd apps/mobile && flutter analyze lib/features/battle && flutter test test/battle/battle_screen_test.dart test/battle/battle_hud_test.dart`
Expected: No issues; 스모크 통과.
```bash
cd apps/mobile
git add lib/features/battle/battle_controller.dart lib/features/battle/render/battle_game.dart test/battle/battle_controller_test.dart
git commit -m "feat(battle): 렌더 — 강/다리 그리기 + 공격 lunge + 피격 flash(prev/current hp)"
```

---

## Task 5: 전체 검증 + 수동 플레이 + CLAUDE.md

**Files:** Modify `CLAUDE.md`

- [ ] **Step 1: 전체 테스트 + 분석**

Run: `cd apps/mobile && flutter test && flutter analyze lib/features/battle lib/data`
Expected: All pass; battle/data analyze No issues. 순수성 가드 포함.

- [ ] **Step 2: 수동 플레이(시뮬레이터, config 핫리로드 — 사용자)**

Run: `cd apps/mobile && flutter run`. 확인:
- 홈 "전투 시작" → 전투. **내 절반 아무 곳이나** 탭 배치(레인 없음). 강에 다리 2칸 보임.
- 유닛이 **최근접 다리로 우회해 강을 건너** 적 타워/킹으로 근접. **다리 병목**에서 교전.
- 공격 시 **lunge**, 피격 시 **flash** 가독성.
- **원칙 5 손맛**: 자유 배치·다리 병목·근접 교전이 자연스러운지. **WATCH(§5)**: 타워가 강 건너 유닛을 못 쏴 수동적이면 메모(구조물 same-side 예외는 후속).
- **원칙 6**: 에너지/스탯/길이 손맛 → `battle_config.dart` 시작값 직접 튜닝(이번 범위 외, 사용자 핫리로드).

- [ ] **Step 3: CLAUDE.md 갱신**

`features/battle/sim/` 설명을 업데이트: 레인 폐기 → **CR식 자유 배치 + 강/다리2 + 근접 타깃 + 다리 라우팅(코너컷 방지)**, `DeployInput`은 위치(Vec2), `Lane` 제거. 렌더에 공격 lunge·피격 flash 추가(풀 2.5D는 사이클 E). "다음 작업"에 **사이클 E(풀 2.5D 비주얼)**와 사이클 C(효과)를 명시. 커밋:
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md
git commit -m "docs: 전투 사이클 D(이동/배치 모델 교체) 완료 반영 (CLAUDE.md)"
```

---

## Self-Review 메모

- **스펙 커버리지**: Lane 제거 §2→Task2 Step1-9 / 필드·다리·강(통과불가·낙하없음) §3→Step1 / DeployInput pos §4→Step3,5 / 근접·라우팅·same-side §5→Step5,6 / 충돌·분리 §5-2→Task3 / 최소 모션 §6→Task4 / 테스트 §8→Step10·Task3·Task4 / 수동 §8→Task5.
- **[필수] 코너컷**: targeting `moveGoal` 3-케이스 + `stepToward` 강구간 x 하드 클램프(Step6). 라우팅 테스트가 **강 구간 매 틱 x∈다리폭** 단언(Step10 targeting_test).
- **[권장] Lane 완전 제거**: enum/필드/스냅샷/DeployInput 전부 제거, 킹/타워는 isKing(Step1,2,3,4).
- **flash**: 컨트롤러 prev/current hp 비교(sim 무변경, Task3 Step3).
- **WATCH**: 타워 same-side v1 유지(Step5c) + 수동 관찰 메모(Task4).
- **불변**: 틱 파이프라인·에너지/핸드·승리·Commander 메커니즘·config 미변경. battle_sim 변경은 deploy(pos)·snapshot(lane제거)·교전 same-side 1줄뿐.
- **플레이스홀더 스캔**: 모든 코드 블록 실제 구현. Task2는 원자적이라 한 태스크(중간 컴파일 불가 명시).
- **타입 일관성**: `DeployInput(cardId,pos,tick)` · `Entity.unit({id,owner,spec,pos})` · `acquireTarget/moveGoal/stepToward` · `BattleField.sameSide/inRiverBand/nearestBridgeX/nearBridgeX/clampToNearestBridge/bridgesX` · `HumanCommander.enqueueDeploy(cardId,pos)` · `BattleController.enqueueDeploy(cardId,pos)`·`prevState`·`damagedThisStep` — 정의처/사용처 일치.
- **범위**: 사이클 D만. 풀 2.5D(E)·효과(C) 제외.
