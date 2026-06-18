# 전투 사이클 F (전투 VFX·공격 가독성) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. 본 사이클은 **inline 실행**. F1은 TDD(순수 신호 함수 + 결정성 가드). F2~F4는 빌드+`flutter run` 수동 튜닝(렌더 VFX). Steps use checkbox (`- [ ]`).

**Goal:** "누가 누구를 때리는지" 한눈에 — 날아가는 투사체 + 근접 windup→strike→recoil + 임팩트 스파크 + 떠오르는 데미지 숫자. sim·결정성 무변경(읽기 계약 +2필드만).

**Architecture:** sim이 이미 계산하는 `targetId`·`attackCooldownTicks`를 `EntitySnapshot`에 **읽기전용 노출**. 컨트롤러가 **순수 자유함수**로 "실제 발사한 공격자→타깃"(`attacksBetween`, 쿨다운 점프 판정 = 과발사 없음)과 피해량(`damageAmountsBetween`)을 파생. `battle_game`이 이 신호로 **렌더 전용** VFX(투사체·스파크·strike·데미지 숫자)를 구동.

**Tech Stack:** Flutter/Flame 렌더, 순수 Dart 신호 함수, `flutter_test`.

설계: `docs/superpowers/specs/2026-06-18-battle-vfx-cycle-f-design.md`. 경로 `apps/mobile/` 기준. 브랜치: F1 전 `feat/battle-vfx-cycle-f`(현재 main).

---

## File Structure
- `sim/battle_state.dart` — `EntitySnapshot`에 `int? targetId`·`int attackCooldownTicks`(읽기전용, optional/default).
- `sim/battle_sim.dart` — state 빌더에서 두 필드 전달.
- `battle_controller.dart` — `AttackEvent` + 순수 `attacksBetween`/`damageAmountsBetween` + 컨트롤러 위임 메서드 `attacksThisStep()`/`damageAmountsThisStep()`.
- `render/battle_game.dart` — 렌더 전용 VFX: 투사체·스파크·근접 strike·데미지 숫자(+lunge 폐기).
- 테스트: `test/battle/battle_vfx_signals_test.dart`(순수 신호), `test/battle/battle_controller_test.dart`(targetId 노출).

---

## Task 1: 브랜치 생성

- [ ] **Step 1**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git checkout -b feat/battle-vfx-cycle-f
git branch --show-current
```
Expected: `feat/battle-vfx-cycle-f`

---

## Task 2 (F1): 신호 seam — targetId·attackCooldownTicks 노출 + 순수 파생 (TDD + 결정성 가드)

**Files:** Modify `lib/features/battle/sim/battle_state.dart`, `lib/features/battle/sim/battle_sim.dart`, `lib/features/battle/battle_controller.dart`. Create `test/battle/battle_vfx_signals_test.dart`. Modify `test/battle/battle_controller_test.dart`.

- [ ] **Step 1: EntitySnapshot에 두 읽기전용 필드 추가**

`battle_state.dart`의 `EntitySnapshot`을 교체(필드 + 생성자):
```dart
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
  final Vec2 facing;
  final int? targetId; // VFX: 현재 타깃(읽기전용, sim이 이미 계산)
  final int attackCooldownTicks; // VFX: 발사 검출(쿨다운 점프=발사)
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
    required this.facing,
    this.targetId,
    this.attackCooldownTicks = 0,
  });
}
```

- [ ] **Step 2: sim 빌더에서 두 필드 전달**

`battle_sim.dart`의 `state` getter 안 `EntitySnapshot(...)` 생성에 두 줄 추가(`facing: e.facing,` 다음):
```dart
              facing: e.facing,
              targetId: e.targetId,
              attackCooldownTicks: e.attackCooldownTicks,
```

- [ ] **Step 3: 컴파일 + 결정성 가드(1차)**

Run: `cd apps/mobile && flutter analyze lib/features/battle/sim && flutter test`
Expected: analyze No issues; **전체 PASS**(골든·리플레이·순수성 포함 — 두 필드는 어떤 결정에도 미분기라 덤프·결정성 불변).

- [ ] **Step 4: 순수 신호 함수 실패 테스트 작성**

`apps/mobile/test/battle/battle_vfx_signals_test.dart` 생성:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

EntitySnapshot _snap(int id,
        {required int cd, int? target, double hp = 100, bool structure = true}) =>
    EntitySnapshot(
      id: id,
      cardId: 't',
      owner: Owner.me,
      pos: const Vec2(0, 0),
      hp: hp,
      maxHp: 100,
      state: 'attacking',
      element: CardElement.metal,
      isStructure: structure,
      isKing: false,
      facing: const Vec2(0, 0),
      targetId: target,
      attackCooldownTicks: cd,
    );

void main() {
  test('attacksBetween: 실제 발사(쿨다운 점프)한 공격자만 — 포커스파이어 과발사 없음', () {
    // A(10),B(20) 둘 다 victim(99) 타깃. A만 0→30 점프(발사), B는 15→14(감소=발사 아님).
    final prev = [_snap(10, cd: 0, target: 99), _snap(20, cd: 15, target: 99)];
    final cur = [_snap(10, cd: 30, target: 99), _snap(20, cd: 14, target: 99)];
    expect(attacksBetween(prev: prev, current: cur),
        [const AttackEvent(10, 99)]); // B 제외
  });

  test('attacksBetween: 이번 틱 스폰(prev 없음)·타깃 없음은 발사 아님', () {
    final prev = [_snap(10, cd: 0, target: 99)];
    final cur = [
      _snap(10, cd: 30, target: null), // 타깃 없음 → 제외
      _snap(77, cd: 30, target: 99), // prev 없음(스폰) → 제외
    ];
    expect(attacksBetween(prev: prev, current: cur), isEmpty);
  });

  test('damageAmountsBetween: hp 하락분만 양수로', () {
    final prev = [_snap(1, cd: 0, hp: 100), _snap(2, cd: 0, hp: 50)];
    final cur = [_snap(1, cd: 0, hp: 80), _snap(2, cd: 0, hp: 50)];
    final d = damageAmountsBetween(prev: prev, current: cur);
    expect(d[1], closeTo(20, 1e-9));
    expect(d.containsKey(2), isFalse); // 무피해 제외
  });
}
```

- [ ] **Step 5: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_vfx_signals_test.dart`
Expected: FAIL (`AttackEvent`·`attacksBetween`·`damageAmountsBetween` 미정의).

- [ ] **Step 6: 순수 함수 + 컨트롤러 위임 구현**

`battle_controller.dart` 상단(클래스 밖, `interpolateEntities` 근처)에 추가:
```dart
/// 렌더 VFX: 한 발사 이벤트(공격자→타깃).
class AttackEvent {
  final int attackerId;
  final int targetId;
  const AttackEvent(this.attackerId, this.targetId);

  @override
  bool operator ==(Object o) =>
      o is AttackEvent && o.attackerId == attackerId && o.targetId == targetId;
  @override
  int get hashCode => Object.hash(attackerId, targetId);
  @override
  String toString() => 'AttackEvent($attackerId→$targetId)';
}

/// 순수: 이번 스텝 **실제 발사**(쿨다운이 리셋되어 점프 up)한 공격자→타깃 짝.
/// 쿨다운은 sim에서 발사 시에만 증가(=interval 리셋)하므로 current>prev = 발사.
/// prev에 없는(스폰) 엔티티·타깃 없음은 제외 → 포커스파이어 과발사 없음.
List<AttackEvent> attacksBetween({
  required List<EntitySnapshot> prev,
  required List<EntitySnapshot> current,
}) {
  final prevCd = {for (final e in prev) e.id: e.attackCooldownTicks};
  final out = <AttackEvent>[];
  for (final e in current) {
    final pc = prevCd[e.id];
    if (pc == null) continue;
    if (e.attackCooldownTicks > pc && e.targetId != null) {
      out.add(AttackEvent(e.id, e.targetId!));
    }
  }
  return out;
}

/// 순수: 이번 스텝 hp 하락분({victimId: delta}). HP바 동기 데미지 숫자용.
Map<int, double> damageAmountsBetween({
  required List<EntitySnapshot> prev,
  required List<EntitySnapshot> current,
}) {
  final prevHp = {for (final e in prev) e.id: e.hp};
  final out = <int, double>{};
  for (final e in current) {
    final ph = prevHp[e.id];
    if (ph != null && ph > e.hp) out[e.id] = ph - e.hp;
  }
  return out;
}
```
`battle_state.dart` import가 controller에 이미 있음(BattleState). 컨트롤러 클래스 안 `removedThisStep()` 아래에 위임 메서드 추가:
```dart
  /// 이번 스텝 실제 발사한 (공격자→타깃) — 렌더 투사체/strike용(sim 무변경).
  List<AttackEvent> attacksThisStep() =>
      attacksBetween(prev: _prev.entities, current: _current.entities);

  /// 이번 스텝 피해량({victimId: delta}) — 렌더 데미지 숫자용.
  Map<int, double> damageAmountsThisStep() =>
      damageAmountsBetween(prev: _prev.entities, current: _current.entities);
```

- [ ] **Step 7: 순수 테스트 통과**

Run: `cd apps/mobile && flutter test test/battle/battle_vfx_signals_test.dart`
Expected: 3 PASS.

- [ ] **Step 8: targetId 노출 테스트(실제 sim 경유)**

`test/battle/battle_controller_test.dart`의 `removedThisStep` 테스트 위에 추가:
```dart
  test('EntitySnapshot.targetId: 교전 시 공격자가 타깃 id 노출', () {
    final c = _ctrl();
    var sawTarget = false;
    for (var i = 0; i < 2000 && !sawTarget; i++) {
      if (i % 90 == 0 && c.state.meHand.isNotEmpty) {
        c.enqueueDeploy(c.state.meHand.first, const Vec2(72, 340));
      }
      c.advance(1 / 30);
      // 내 유닛이 적 엔티티를 타깃으로 잡으면 노출됨
      final ids = {for (final e in c.state.entities) e.id};
      sawTarget = c.state.entities.any((e) =>
          e.owner == Owner.me &&
          !e.isStructure &&
          e.targetId != null &&
          ids.contains(e.targetId));
    }
    expect(sawTarget, isTrue);
  });
```

- [ ] **Step 9: 전체 통과 + 결정성 가드(2차)**

Run: `cd apps/mobile && flutter test && flutter analyze lib/features/battle`
Expected: All PASS(골든·리플레이·순수성 가드 포함 — sim/ 무 flutter import 유지); analyze No issues.

- [ ] **Step 10: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/sim/battle_state.dart lib/features/battle/sim/battle_sim.dart lib/features/battle/battle_controller.dart test/battle/battle_vfx_signals_test.dart test/battle/battle_controller_test.dart
git commit -m "feat(battle): VFX 신호 seam — targetId·attackCooldownTicks 노출 + attacksThisStep(과발사 없음)/damageAmountsThisStep"
```

---

## Task 3 (F2): 날아가는 투사체 + 임팩트 스파크 (렌더 전용)

**Files:** Modify `lib/features/battle/render/battle_game.dart`

- [ ] **Step 1: 렌더 전용 VFX 상태 클래스 추가**

`battle_game.dart` 파일 끝(`_Ghost` 아래)에 추가:
```dart
/// 렌더 전용 투사체(구조물 발사). 머즐→타깃 비행 후 도착 스파크.
class _Projectile {
  static const double travel = 0.16; // 초
  final double sx, sy, tx, ty;
  final Color color;
  double age = 0;
  _Projectile(this.sx, this.sy, this.tx, this.ty, this.color);
  double get t => (age / travel).clamp(0.0, 1.0);
  bool get done => age >= travel;
}

/// 렌더 전용 임팩트 스파크(확장·페이드).
class _Spark {
  static const double duration = 0.22;
  final double x, y;
  final Color color;
  double age = 0;
  _Spark(this.x, this.y, this.color);
}
```

- [ ] **Step 2: BattleGame에 VFX 리스트 필드 추가**

`final Map<int, _Ghost> _ghosts = {};` 아래에:
```dart
  final List<_Projectile> _projectiles = [];
  final List<_Spark> _sparks = [];
```

- [ ] **Step 3: update()에 발사 이벤트 소비 + 에이징 추가**

`update`의 ghost 만료 정리(`_ghosts.removeWhere(...)`) **다음**에:
```dart
    // VFX: 실제 발사 이벤트 → 구조물 투사체(유닛 strike는 F3).
    final snap = {for (final e in controller.state.entities) e.id: e};
    final prevSnap = {for (final e in controller.prevState.entities) e.id: e};
    for (final ev in controller.attacksThisStep()) {
      final atk = snap[ev.attackerId] ?? prevSnap[ev.attackerId];
      if (atk == null || !atk.isStructure) continue;
      final tgt = snap[ev.targetId] ?? prevSnap[ev.targetId];
      if (tgt == null) continue;
      _projectiles.add(_Projectile(
          atk.pos.x, atk.pos.y, tgt.pos.x, tgt.pos.y, colorForElement(atk.element)));
    }
    // 투사체 에이징 + 도착 시 임팩트 스파크
    for (final p in _projectiles) {
      p.age += dt;
      if (p.done) _sparks.add(_Spark(p.tx, p.ty, p.color));
    }
    _projectiles.removeWhere((p) => p.done);
    for (final s in _sparks) {
      s.age += dt;
    }
    _sparks.removeWhere((s) => s.age >= _Spark.duration);
```

- [ ] **Step 4: render()에 투사체·스파크 그리기 호출**

`_drawGhosts(canvas, vp);` 다음에:
```dart
    _drawProjectiles(canvas, vp);
    _drawSparks(canvas, vp);
```

- [ ] **Step 5: 그리기 메서드 추가**

`_drawGhosts(...)` 아래에:
```dart
  void _drawProjectiles(Canvas canvas, BattleViewport vp) {
    for (final p in _projectiles) {
      final x = p.sx + (p.tx - p.sx) * p.t;
      final y = p.sy + (p.ty - p.sy) * p.t;
      final sc = vp.scaleAt(y);
      final ground = vp.logicalToScreen(Vec2(x, y));
      final c = Offset(ground.dx, ground.dy - 14 * sc); // 빌보드 높이 근사
      canvas.drawCircle(
          c, 5 * sc, Paint()..color = p.color.withValues(alpha: 0.35)); // 글로우
      canvas.drawCircle(c, 2.6 * sc, Paint()..color = p.color);
    }
  }

  void _drawSparks(Canvas canvas, BattleViewport vp) {
    for (final s in _sparks) {
      final prog = s.age / _Spark.duration;
      final a = (1 - prog).clamp(0.0, 1.0);
      final sc = vp.scaleAt(s.y);
      final ground = vp.logicalToScreen(Vec2(s.x, s.y));
      final c = Offset(ground.dx, ground.dy - 14 * sc);
      final rad = (5 + 16 * prog) * sc; // 확장
      canvas.drawCircle(
          c,
          rad,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * sc
            ..color = s.color.withValues(alpha: a));
    }
  }
```

- [ ] **Step 6: 분석 + 스모크**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test test/battle/battle_screen_test.dart`
Expected: No issues; 스모크 통과.

- [ ] **Step 7: 수동 확인(시뮬레이터)** — `flutter run`: 타워/킹이 사격 시 색 볼트가 타깃으로 날아가 도착 시 링 스파크. **발사 빈도가 실제 공격 주기와 일치(과발사 없음)**. 어색하면 `_Projectile.travel`·볼트 크기·`_Spark.duration`·확장반경 핫리로드 튠.

- [ ] **Step 8: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/render/battle_game.dart
git commit -m "feat(battle): 날아가는 투사체 + 임팩트 스파크(구조물 발사, 렌더 전용)"
```

---

## Task 4 (F3): 근접 windup→strike→recoil (약한 lunge 대체) + 근접 스파크

**Files:** Modify `lib/features/battle/render/battle_game.dart`

- [ ] **Step 1: strike 상태 클래스 추가**

`_Spark` 아래에:
```dart
/// 렌더 전용 근접 잽 모션(windup→strike→recoil), 발사 시 트리거.
class _Strike {
  static const double duration = 0.26;
  double age = 0;
}
```

- [ ] **Step 2: BattleGame에 strike 맵 필드 추가**

`final List<_Spark> _sparks = [];` 아래:
```dart
  final Map<int, _Strike> _strikes = {};
```

- [ ] **Step 3: update()의 발사 루프에 유닛 strike·근접 스파크 추가**

Step F2-3의 발사 루프에서 `if (atk == null || !atk.isStructure) continue;` 분기를 **구조물/유닛 분기**로 교체:
```dart
    for (final ev in controller.attacksThisStep()) {
      final atk = snap[ev.attackerId] ?? prevSnap[ev.attackerId];
      if (atk == null) continue;
      final tgt = snap[ev.targetId] ?? prevSnap[ev.targetId];
      if (atk.isStructure) {
        if (tgt != null) {
          _projectiles.add(_Projectile(atk.pos.x, atk.pos.y, tgt.pos.x,
              tgt.pos.y, colorForElement(atk.element)));
        }
      } else {
        _strikes[ev.attackerId] = _Strike(); // 근접 잽 트리거
        if (tgt != null) {
          _sparks.add(_Spark(tgt.pos.x, tgt.pos.y, Colors.white)); // 근접 즉시 임팩트
        }
      }
    }
```
그리고 `_sparks.removeWhere(...)` 아래에 strike 에이징:
```dart
    _strikes.removeWhere((_, st) {
      st.age += dt;
      return st.age >= _Strike.duration;
    });
```

- [ ] **Step 4: 약한 lunge 폐기 → strike 오프셋 적용**

`_drawEntities`의 lunge 블록
```dart
      var lx = p.x, ly = p.y;
      if (e.state == 'attacking') {
        lx += e.facing.x * 4;
        ly += e.facing.y * 4;
      }
```
를 교체:
```dart
      var lx = p.x, ly = p.y;
      // 근접 잽: 실제 발사 시 트리거된 strike만(쿨다운 사이 idle엔 정지). 약한 상시 lunge 폐기.
      final strike = _strikes[e.id];
      if (strike != null) {
        final off = _strikeCurve(strike.age / _Strike.duration);
        lx += e.facing.x * off * 9; // 잽 크기(px, 논리)
        ly += e.facing.y * off * 9;
      }
```

- [ ] **Step 5: strike 곡선 헬퍼 추가**

`_drawIcon(...)` 아래(클래스 안)에:
```dart
  /// windup(살짝 뒤로)→strike(앞 잽 +1.0)→recoil(복귀). t∈[0,1].
  double _strikeCurve(double t) {
    if (t < 0.25) return -0.3 * (t / 0.25); // 앤티시페이션
    if (t < 0.5) return -0.3 + 1.3 * ((t - 0.25) / 0.25); // 전진 잽 → +1.0
    return 1.0 * (1 - (t - 0.5) / 0.5); // 복귀
  }
```

- [ ] **Step 6: 분석 + 스모크**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test test/battle/battle_screen_test.dart`
Expected: No issues; 스모크 통과.

- [ ] **Step 7: 수동 확인** — `flutter run`: 근접 유닛이 칠 때마다 뒤로 살짝→앞으로 잽→복귀하고 타깃에 흰 스파크. 상시 떨림 없이 **타격 순간에만** 모션. 잽 크기 9·`_Strike.duration`·곡선 핫리로드 튠.

- [ ] **Step 8: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/render/battle_game.dart
git commit -m "feat(battle): 근접 windup→strike→recoil(발사 동기) + 근접 임팩트 스파크"
```

---

## Task 5 (F4): 떠오르는 데미지 숫자 (-X)

**Files:** Modify `lib/features/battle/render/battle_game.dart`

- [ ] **Step 1: 데미지 숫자 상태 클래스 추가**

`_Strike` 아래:
```dart
/// 렌더 전용 떠오르는 데미지 숫자.
class _DamageNumber {
  static const double duration = 0.8;
  final double x, y;
  final int amount;
  double age = 0;
  _DamageNumber(this.x, this.y, this.amount);
}
```

- [ ] **Step 2: BattleGame에 리스트 필드 추가**

`final Map<int, _Strike> _strikes = {};` 아래:
```dart
  final List<_DamageNumber> _damageNumbers = [];
```

- [ ] **Step 3: update()에 데미지 숫자 스폰 + 에이징**

strike 에이징(`_strikes.removeWhere`) 아래:
```dart
    // 데미지 숫자: 피격 즉시(HP바 동기) victim 위치에.
    controller.damageAmountsThisStep().forEach((id, amt) {
      final e = snap[id] ?? prevSnap[id];
      if (e != null && amt >= 1) {
        _damageNumbers.add(_DamageNumber(e.pos.x, e.pos.y, amt.round()));
      }
    });
    for (final n in _damageNumbers) {
      n.age += dt;
    }
    _damageNumbers.removeWhere((n) => n.age >= _DamageNumber.duration);
```

- [ ] **Step 4: render()에 그리기 호출**

`_drawSparks(canvas, vp);` 다음:
```dart
    _drawDamageNumbers(canvas, vp);
```

- [ ] **Step 5: 그리기 메서드 추가**

`_drawSparks(...)` 아래:
```dart
  void _drawDamageNumbers(Canvas canvas, BattleViewport vp) {
    for (final n in _damageNumbers) {
      final prog = n.age / _DamageNumber.duration;
      final a = (1 - prog).clamp(0.0, 1.0);
      final sc = vp.scaleAt(n.y);
      final ground = vp.logicalToScreen(Vec2(n.x, n.y));
      final c = Offset(ground.dx, ground.dy - 22 * sc - 26 * prog * sc); // 상승
      final tp = TextPainter(
        text: TextSpan(
          text: '-${n.amount}',
          style: TextStyle(
            fontSize: 13 * sc,
            fontWeight: FontWeight.bold,
            color: Colors.white.withValues(alpha: a),
            shadows: const [Shadow(color: Colors.black, blurRadius: 2)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }
```

- [ ] **Step 6: 분석 + 스모크**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test test/battle/battle_screen_test.dart`
Expected: No issues; 스모크 통과.

- [ ] **Step 7: 수동 확인** — `flutter run`: 피격 시 victim 위로 `-X`가 떠오르며 페이드, HP바 하락과 동기. 혼전에서 너무 어수선하면 폰트·`duration`·상승량 튠(필요 시 짧은 윈도 병합은 후속).

- [ ] **Step 8: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/render/battle_game.dart
git commit -m "feat(battle): 떠오르는 데미지 숫자(-X, HP바 동기, 렌더 전용)"
```

---

## Task 6 (F5): 전체 검증 + 수동 + CLAUDE.md

- [ ] **Step 1: 전체 테스트 + 분석**
Run: `cd apps/mobile && flutter test && flutter analyze lib/features/battle lib/data`
Expected: All pass; battle No issues. (순수성 가드·골든·리플레이 포함 — VFX는 렌더 전용, 신호 2필드는 미분기.)

- [ ] **Step 2: 수동 플레이(시뮬레이터)** — `flutter run`: 투사체·근접 strike·스파크·데미지 숫자 종합. **"누가 누구를 때리는지" 즉시 읽히는지**, 과발사 없는지, lunge/flash/2.5D 보존 확인. 수치 핫리로드 튠.

- [ ] **Step 3: CLAUDE.md 갱신** — `features/battle/` 설명에 VFX(투사체·임팩트 스파크·근접 windup→strike→recoil·데미지 숫자, 신호 `attacksThisStep`[발사=쿨다운 점프, 과발사 없음]·`damageAmountsThisStep`, 스냅샷 읽기전용 `targetId`·`attackCooldownTicks`) 추가. "다음 작업"에서 VFX 제거(완료), 사이클 C·생성아트 유지. 커밋:
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md
git commit -m "docs: 전투 사이클 F(전투 VFX) 완료 반영 (CLAUDE.md)"
```

---

## Self-Review 메모
- **스펙 커버리지:** §1 불변/예외→F1(2필드 optional 노출, 결정성 가드 Step3·9) / §2 신호·과발사 수정→F1(`attacksBetween` 쿨다운 점프 + 과발사 테스트 Step4) / §3 투사체→F2·근접 strike→F3·스파크→F2+F3·데미지 숫자→F4 / §4 타이밍(숫자 즉시·스파크 도착)→F4 Step3·F2 Step3 / §5 테스트→F1(순수+targetId+결정성 가드) / §6 파일·§7 순서 일치.
- **과발사 수정(필수):** `attacksBetween`이 `current.attackCooldownTicks > prev` 인 공격자만 → 포커스파이어 과발사 제거. 전용 테스트(Step4 첫 케이스) A만 통과·B 제외 단언.
- **타입 일관성:** `EntitySnapshot.targetId/attackCooldownTicks` · `AttackEvent(attackerId,targetId)` · 자유함수 `attacksBetween`/`damageAmountsBetween`(named prev/current) · 컨트롤러 `attacksThisStep()`/`damageAmountsThisStep()` · 렌더 `_Projectile`/`_Spark`/`_Strike`/`_DamageNumber` + `_drawProjectiles`/`_drawSparks`/`_drawDamageNumbers`/`_strikeCurve`. 정의·사용 일치.
- **불변:** sim tick 로직·결정성·Commander·config 무변경. 신호는 read-only 파생(순수 함수). VFX 전부 렌더 전용 상태(`removedThisStep`/bob/fade와 동류). 다중틱 프레임 마지막 틱만 발사 검출 — 설계 수용.
- **플레이스홀더 스캔:** F1 완전 TDD. F2~F4는 실제 렌더 코드 + 수동 튠(시각 검증은 사용자). 빈 항목 없음.
- **범위:** F만. 효과(C)·생성아트·셰이크/사운드 제외.
