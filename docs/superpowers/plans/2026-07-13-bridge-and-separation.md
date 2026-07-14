# 다리 교전 갭 + 근접→원거리 밀림 수정 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 두 이동/교전 sim 버그 수정 — #1 다리 위 유닛이 강 라인 양쪽에 걸려 못 싸우는 교착, #2 정지 사격 원거리가 전진 근접에 밀려나는 것.

**Architecture:** 순수 sim 변경 3파일 — `battle_field.onBridge` predicate 추가, `targeting.stepToward` 교전 게이트에 다리-우회, `collision.separateEntities`에 state-앵커 비대칭 yield. 결정성(순수 조건·id순·RNG 0) 보존. frozen 골든 값이 없어 골든 재생성 불필요.

**Tech Stack:** Dart 순수 sim(`lib/features/battle/sim/`), `flutter test`.

## Global Constraints
- **순수 sim·결정성 보존.** 변경은 좌표/state 순수 조건만. RNG 0, id-정렬 순회 유지. `runScenario()==runScenario()` 불변.
- **다리 국소(#1)·state 국소(#2).** 개활지 강-건너 규칙(sameSide 게이트)·moving-moving 대칭 분리는 무변경 — 기존 collision 테스트 무수정 그린이 그 증명.
- **골든 재생성 불필요.** `battle_golden_test`는 frozen 문자열 없이 결정성(`runScenario()==runScenario()`)+존재(`contains('O'/'o'/'tick')`)만 → 결정적 수정이라 그린.
- **명시적 staging.** 각 태스크는 그 태스크 파일만 `git add`. **`git add -A` 금지.** 미커밋 `apps/mobile/lib/data/card_gen_service.dart`(로컬 튜널 URL)는 **절대 건드리거나 스테이지하지 말 것.**
- **작업 디렉터리** `apps/mobile`. 테스트 `flutter test <path>`, 정적분석 `flutter analyze lib/features/battle/`.
- 커밋 메시지 끝: `Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>`
- 브랜치 `fix/bridge-and-separation`(이미 체크아웃).

## 확정 상수(신규 정의 불필요)
`riverY=320` · `riverHalf=24`(band 296–344) · `bridgeHalfWidth=28`(x±28 @72·288) · `unitCollisionRadius=10`(uu=20) · `unitAttackRange=22`(melee, **uu 20 ≤ 22**) · `rangedAttackRange=55`.

## File Structure
| 파일 | 태스크 | 변경 |
|------|-------|------|
| `lib/features/battle/sim/battle_field.dart` | T1 | `onBridge(Vec2)` predicate 추가 |
| `lib/features/battle/sim/targeting.dart` | T1 | `stepToward` 교전 게이트 다리-우회 |
| `lib/features/battle/sim/collision.dart` | T2 | `separateEntities` state-앵커 yield |
| `test/battle/battle_field_test.dart` | T1 | onBridge 경계 |
| `test/battle/targeting_test.dart` | T1 | :64 뒤집기 + 개활지 신규 |
| `test/battle/collision_test.dart` | T2 | asymmetric 신규 |
| `test/battle/bridge_separation_scenario_test.dart` | T3 | 시나리오 S1–S4 (신규) |

의존 순서: **T1 → T2 → T3.**

---

### Task 1: 교착 재현 + fix #1 (다리 국소 교전 존)

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/battle_field.dart` (onBridge 추가)
- Modify: `apps/mobile/lib/features/battle/sim/targeting.dart:61-66` (stepToward 게이트)
- Test: `apps/mobile/test/battle/battle_field_test.dart`, `apps/mobile/test/battle/targeting_test.dart`

**Interfaces:**
- Produces: `BattleField.onBridge(Vec2 p) -> bool` (= inRiverBand ∩ nearBridgeX).

- [ ] **Step 1: ⭐ 버그 재현 확인 — 현 코드에서 targeting_test:64가 moving(버그)인지 먼저 확인**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/targeting_test.dart`
Expected: **PASS** (현 코드는 다리 위 강 양쪽 유닛을 `moving`으로 둠 = 교착 버그가 현 동작). 이 통과가 버그 재현 확인.

- [ ] **Step 2: onBridge 경계 실패 테스트 + targeting :64 뒤집기(red)**

`apps/mobile/test/battle/battle_field_test.dart`에 추가:
```dart
  test('onBridge: 다리 위 true, x/y 경계, 개활지 강변 false', () {
    expect(BattleField.onBridge(const Vec2(72, 320)), isTrue);   // 다리 중앙
    expect(BattleField.onBridge(const Vec2(100, 320)), isTrue);  // x경계(+28)
    expect(BattleField.onBridge(const Vec2(101, 320)), isFalse); // x경계 밖
    expect(BattleField.onBridge(const Vec2(72, 344)), isTrue);   // y경계(+24)
    expect(BattleField.onBridge(const Vec2(72, 345)), isFalse);  // y band 밖
    expect(BattleField.onBridge(const Vec2(180, 320)), isFalse); // 개활지 강변
  });
```
`apps/mobile/test/battle/targeting_test.dart:64`의 테스트를 **의도 변경 문서화와 함께 교체**:
```dart
  // ⚠️ before/after(의도 변경): fix#1 전 이 케이스는 same-side 게이트가 다리 위에서도
  // 막아 moving(교착 버그)였다. fix#1: 둘 다 onBridge → sameSide 우회 → attacking.
  test('다리 위 강 양쪽 + 사거리 내 → 교전(다리 국소 우회)', () {
    final unit = _u(1, Owner.me, const Vec2(72, 335), speed: 40);   // 다리(x=72) 위, 강 남
    final enemyAcross = _u(2, Owner.ai, const Vec2(72, 318));       // 다리 위, 강 북
    expect(unit.pos.distanceTo(enemyAcross.pos), lessThan(unit.range)); // 17 < 22
    stepToward(unit, enemyAcross);
    expect(unit.state, EntityState.attacking);
  });

  test('개활지 강 양쪽 + 사거리 내 → 공격 안 함(강-건너 규칙 보존; 다리 밖)', () {
    final unit = _u(1, Owner.me, const Vec2(180, 335), speed: 40);  // x=180=다리 밖
    final enemyAcross = _u(2, Owner.ai, const Vec2(180, 318));
    expect(unit.pos.distanceTo(enemyAcross.pos), lessThan(unit.range));
    stepToward(unit, enemyAcross);
    expect(unit.state, EntityState.moving);
  });
```

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/battle_field_test.dart test/battle/targeting_test.dart`
Expected: **FAIL** — `onBridge` 미정의(compile) + 다리-위 테스트가 `attacking` 기대인데 현 코드는 `moving`.

- [ ] **Step 3: onBridge 구현 + stepToward 게이트 다리-우회**

`battle_field.dart`의 `inRiverBand`/`nearBridgeX` 근처에 추가:
```dart
  /// 다리 위(강 띠 ∩ 다리 폭). 교전-존 우회 판정(다리 국소).
  static bool onBridge(Vec2 p) => inRiverBand(p) && nearBridgeX(p.x);
```
`targeting.dart`의 `stepToward` 게이트(현 62-66)를 교체:
```dart
void stepToward(Entity unit, Entity target) {
  // 교전 허용: 같은 편 또는 둘 다 다리 위(다리 국소 우회 — 개활지 강-건너 규칙 보존).
  final canEngage = BattleField.sameSide(unit.pos, target.pos) ||
      (BattleField.onBridge(unit.pos) && BattleField.onBridge(target.pos));
  if (canEngage && unit.pos.distanceTo(target.pos) <= unit.range) {
    unit.state = EntityState.attacking;
    return;
  }
  unit.state = EntityState.moving;
  if (unit.moveSpeedPerTick <= 0) return;
  final goal = moveGoal(unit, target);
  final dir = (goal - unit.pos).normalized();
  unit.facing = dir;
  var next = unit.pos + dir.scale(unit.moveSpeedPerTick);
  if (!BattleField.sameSide(next, target.pos) && BattleField.inRiverBand(next)) {
    next = Vec2(BattleField.clampToNearestBridge(next.x), next.y);
  }
  unit.pos = next;
}
```
(⚠️ `moveGoal`는 무변경 — 교전 시 조기 return이라 미도달.)

- [ ] **Step 4: 그린 + 전 battle 스위트 회귀**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/`
Expected: **PASS 전부** — 신규 onBridge·다리-위 교전·개활지 보존 그린 + **골든/기존 targeting/collision 무수정 그린**(다리 국소라 개활지·moving 경로 무변경).

- [ ] **Step 5: Commit**
```bash
git add apps/mobile/lib/features/battle/sim/battle_field.dart \
        apps/mobile/lib/features/battle/sim/targeting.dart \
        apps/mobile/test/battle/battle_field_test.dart \
        apps/mobile/test/battle/targeting_test.dart
git commit -m "fix(battle): 다리 국소 교전 존 — 강 라인 양쪽 다리 위 유닛 교착 해소

의도 변경(문서화): targeting_test 다리-위 강-양쪽 케이스가 before=moving(교착 버그)
→ after=attacking. onBridge&&onBridge면 sameSide 우회. 개활지 강-건너 규칙은 보존."
```

---

### Task 2: 밀림 재현 + fix #2 (state-앵커 비대칭 yield)

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/collision.dart:22-49` (unit-unit 분리 분기)
- Test: `apps/mobile/test/battle/collision_test.dart`

**Interfaces:**
- Consumes: `EntityState.attacking`(entity.dart, collision.dart에 이미 import됨).

- [ ] **Step 1: asymmetric 실패 테스트(red) + 대칭 회귀 테스트**

`apps/mobile/test/battle/collision_test.dart`에 추가(상단 import에 `entity.dart`의 `EntityState`는 이미 있음):
```dart
  test('asymmetric yield: attacking 앵커 → moving만 밀림(원거리 밀림 고정)', () {
    final anchor = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final mover = _u(2, const Vec2(180, 405)); // 겹침(dist 5 < uu 20), moving 기본
    final y0 = anchor.pos.y;
    separateEntities([anchor, mover]);
    expect(anchor.pos.y, y0);                                          // 앵커 불변
    expect(anchor.pos.distanceTo(mover.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6)); // 겹침 해소
  });

  test('완전겹침 asymmetric: attacking 앵커 불변, moving 전량', () {
    final anchor = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final mover = _u(2, const Vec2(180, 400)); // 완전 겹침
    final p0 = anchor.pos;
    separateEntities([anchor, mover]);
    expect(anchor.pos, p0);                                            // 앵커 불변
    expect(anchor.pos.distanceTo(mover.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6));
  });

  test('둘 다 attacking → 대칭(양쪽 밀림, 앵커 안 함)', () {
    final a = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final b = _u(2, const Vec2(180, 405))..state = EntityState.attacking;
    separateEntities([a, b]);
    expect(a.pos.y, lessThan(400)); // a는 위로 밀림(대칭)
    expect(b.pos.y, greaterThan(405)); // b는 아래로
  });
```

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/collision_test.dart`
Expected: **FAIL** — 현 대칭 분리는 anchor도 밀어 `anchor.pos.y != y0`.

- [ ] **Step 2: state-앵커 yield 구현**

`collision.dart` 유닛-유닛 루프(현 23-49) 안에서, `if (dist >= uu) continue;` 다음부터 교체:
```dart
        if (dist >= uu) continue;
        final aAnchor = a.state == EntityState.attacking;
        final bAnchor = b.state == EntityState.attacking;
        if (dist < 1e-6) {
          // 완전 겹침: y축 분리(me=+y 후방). 한쪽만 attacking이면 그쪽 앵커·상대 전량.
          final s = a.owner == Owner.me ? 1.0 : -1.0;
          if (aAnchor && !bAnchor) {
            b.pos = Vec2(b.pos.x, b.pos.y - s * uu);
          } else if (bAnchor && !aAnchor) {
            a.pos = Vec2(a.pos.x, a.pos.y + s * uu);
          } else {
            a.pos = Vec2(a.pos.x, a.pos.y + s * uu / 2);
            b.pos = Vec2(b.pos.x, b.pos.y - s * uu / 2);
          }
          continue;
        }
        final push = (uu - dist) / 2;
        // b가 밀리는 y 방향(현 대칭과 동일): a가 더 북(작은 y)이면 b는 +y(남)로.
        final bDir = a.pos.y <= b.pos.y ? 1.0 : -1.0;
        if (aAnchor && !bAnchor) {
          b.pos = Vec2(b.pos.x, b.pos.y + bDir * 2 * push);   // a 앵커, b 전량
        } else if (bAnchor && !aAnchor) {
          a.pos = Vec2(a.pos.x, a.pos.y - bDir * 2 * push);   // b 앵커, a 전량
        } else {
          a.pos = Vec2(a.pos.x, a.pos.y - bDir * push);       // 대칭(현행)
          b.pos = Vec2(b.pos.x, b.pos.y + bDir * push);
        }
```

- [ ] **Step 3: 그린 + 기존 collision 무수정 그린(대칭 경로 증명) + 전 스위트**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/`
Expected: **PASS 전부** — 신규 asymmetric·완전겹침·둘다-attacking 그린 + **기존 collision 5테스트 무수정 그린**(전부 moving 기본 = 대칭 경로 무변경) + 골든/결정성 그린.

- [ ] **Step 4: Commit**
```bash
git add apps/mobile/lib/features/battle/sim/collision.dart \
        apps/mobile/test/battle/collision_test.dart
git commit -m "fix(battle): 분리 state-앵커 비대칭 yield — 정지 사격 원거리가 전진 근접에 안 밀림

정확히 한쪽만 attacking이면 그쪽 앵커·상대 전량 변위. 둘 다 attacking/moving은 기존
대칭. 순수 state 조건·id순·RNG 0 = 결정성 보존."
```

---

### Task 3: 시나리오 4종 (S1–S4 자동 가드 + 대형 덤프)

**Files:**
- Create: `apps/mobile/test/battle/bridge_separation_scenario_test.dart`

**Interfaces:**
- Consumes: `BattleSim`, `DeckSpec`/`UnitSpec`(attackType), `DeployInput`, `sim.state.entities`(EntitySnapshot: `.state`(String "moving"/"attacking"/"dying"), `.pos`, `.owner`, `.isStructure`), `sim.state.debugAsciiField()`.

> **⭐ 목적:** 자동 가드 = **영구 교착/밀림 회귀 방지**(핵심 버그 재발 감지). 정성적 대형 판정은 유저 기기/육안(§검증-판정). 각 시나리오는 **결정적**(`run()==run()`)이고, `debugAsciiField()` 스냅샷·id별 좌표 추이를 **`print`로 방출**해 유저가 `flutter test <file> -r expanded`로 대형을 읽는다.
> **트리거 검증:** deploy 좌표·틱 수는 시작값이다. 각 시나리오가 실제로 조건을 트리거하는지(예: S1 두 유닛이 실제로 다리에서 조우) 구현자가 확인하고, **안 되면 트리거(좌표/틱)를 조정하되 가드 불변식은 유지**한다.

- [ ] **Step 1: 시나리오 하네스 + S1(다리 교착 해소) 작성**

`apps/mobile/test/battle/bridge_separation_scenario_test.dart` 생성:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/attack_type.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(AttackType t) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(cardId: '${t.name}$i', element: CardElement.metal,
            attack: 40, health: 60, speed: 30, special: 10, cost: 1,
            attackType: t)
    ]);

/// 시나리오 실행 결과(육안+가드).
class _Run {
  final String dump;                 // ASCII 스냅샷 누적
  final bool opposingEngaged;        // 양 진영 비구조 유닛이 서로 attacking(교전)한 적 있나
  final int? engageTick;             // 최초 교전 틱
  _Run(this.dump, this.opposingEngaged, this.engageTick);
}

/// me/ai 덱 + 배치(owner,pos,tick) 목록으로 sim 구동. every 30틱 ASCII 덤프.
_Run _run(DeckSpec me, DeckSpec ai,
    List<(bool /*isMe*/, Vec2, int)> deploys, int ticks) {
  final sim = BattleSim(meDeck: me, aiDeck: ai, seed: 7);
  final buf = StringBuffer();
  var engaged = false;
  int? engageTick;
  for (var t = 0; t < ticks; t++) {
    for (final (isMe, pos, dt) in deploys) {
      if (dt == t) {
        final hand = isMe ? sim.state.meHand : sim.state.aiHand;
        if (hand.isNotEmpty) {
          final inp = DeployInput(cardId: hand.first, pos: pos, tick: t);
          isMe ? sim.applyInput(inp) : sim.deployAi(inp);
        }
      }
    }
    sim.tick();
    final es = sim.state.entities.where((e) => !e.isStructure).toList();
    final meAtk = es.any((e) => e.owner.name == 'me' && e.state == 'attacking');
    final aiAtk = es.any((e) => e.owner.name == 'ai' && e.state == 'attacking');
    if (!engaged && meAtk && aiAtk) { engaged = true; engageTick = t; }
    if (t % 30 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
  }
  return _Run(buf.toString(), engaged, engageTick);
}

void main() {
  test('S1 다리 교착 해소: 같은 다리 역방향 크로스 → 교전 발생(영구 moving 아님)', () {
    // me·ai를 다리 x=72 라인 양쪽에 배치 → 서로 향해 크로스 → 다리에서 조우.
    _Run run() => _run(_deck(AttackType.melee), _deck(AttackType.melee),
        [(true, const Vec2(72, 400), 1), (false, const Vec2(72, 240), 1)], 220);
    final r = run();
    // 육안(유저): 대형 덤프
    // ignore: avoid_print
    print(r.dump);
    expect(r.opposingEngaged, isTrue,
        reason: '다리에서 양측 교전이 일어나야(교착 아님). engageTick=${r.engageTick}');
    expect(run().dump, r.dump); // 결정성
  });
}
```

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/bridge_separation_scenario_test.dart`
Expected: **PASS**(fix#1이 T1에서 들어가 있어 교전 발생). 만약 `opposingEngaged=false`면 트리거 조정(배치 x/y·틱·ticks 상향) 후 가드 유지.

- [ ] **Step 2: S2(원거리 밀림 고정) 추가**

같은 파일 `main()`에 추가:
```dart
  test('S2 원거리 밀림 고정: 정지 사격 원거리 pos가 전진 근접에 밀리지 않음', () {
    // me 원거리 1기 + me 근접 여럿(뒤에서 밀착). ai 근접이 앞에서 접근(원거리 타깃 제공).
    _Run run() {
      final sim = BattleSim(meDeck: _deck(AttackType.ranged),
          aiDeck: _deck(AttackType.melee), seed: 7);
      // me 원거리를 강 남 깊숙이, ai 근접이 크로스해 접근하면 원거리가 사거리 교전(정지).
      sim.applyInput(DeployInput(cardId: sim.state.meHand.first,
          pos: const Vec2(180, 470), tick: 0));
      sim.deployAi(DeployInput(cardId: sim.state.aiHand.first,
          pos: const Vec2(180, 240), tick: 0));
      final buf = StringBuffer();
      // ⭐ 측정 시작점 = 각 유닛이 attacking으로 바뀐 "첫 틱의 위치"(id별 고정).
      // 사거리까지 걸어가는 정상 이동은 제외 — 앵커 후 밀림만 변위로 잡는다(시나리오
      // 시작점 대비면 정상 이동이 변위로 잡혀 오탐).
      final firstAtkPos = <int, Vec2>{}; var maxDrift = 0.0; var anyAtk = false;
      for (var t = 0; t < 400; t++) {
        sim.tick();
        for (final e in sim.state.entities) {
          if (e.isStructure || e.owner.name != 'me' || e.state != 'attacking') continue;
          anyAtk = true;
          final anchor = firstAtkPos.putIfAbsent(e.id, () => e.pos); // 첫 attacking pos 고정
          final d = (e.pos - anchor).length;
          if (d > maxDrift) maxDrift = d;
        }
        if (t % 60 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
      }
      return _Run(buf.toString(), anyAtk, maxDrift.round());
    }
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    expect(r.opposingEngaged, isTrue, reason: '원거리가 정지 사격 상태에 진입해야 검증 가능');
    // engageTick 필드를 maxDrift로 재사용: 앵커면 변위 작음(≤ unitCollisionRadius).
    expect(r.engageTick!, lessThanOrEqualTo(10),
        reason: '정지 사격 원거리 변위(px)가 작아야(앵커). drift=${r.engageTick}');
  });
```
(⚠️ 트리거 검증: 원거리가 실제 `attacking`에 드는지, 근접이 접근해 겹치는지 구현자가 덤프로 확인·좌표 조정. 핵심 가드 = **attacking 진입 후 원거리 변위 ≤ unitCollisionRadius(10)**.)

Run: `flutter test test/battle/bridge_separation_scenario_test.dart`
Expected: **PASS**(fix#2가 원거리를 앵커).

- [ ] **Step 3: S3(혼성 chokepoint) + S4(다리 끝 삼각교착) 추가**

같은 파일에 추가:
```dart
  test('S3 혼성 chokepoint: 근접+원거리 전진 시 뒤 유닛 정체 없음(영구 stall 아님)', () {
    // 혼성 덱, me 다수 배치(근접 앞·원거리 뒤). 다리 병목 통과 관찰.
    final me = DeckSpec([
      const UnitSpec(cardId: 'm0', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1),
      const UnitSpec(cardId: 'r0', element: CardElement.metal, attack: 40,
          health: 60, speed: 30, special: 10, cost: 1, attackType: AttackType.ranged),
    ]);
    _Run run() => _run(me, _deck(AttackType.melee), [
          (true, const Vec2(72, 420), 1),
          (true, const Vec2(72, 450), 8),
          (false, const Vec2(72, 240), 1),
        ], 300);
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    // 가드: 최종적으로 교전이 일어남(모든 유닛이 다리 앞에서 영구 정체하지 않음).
    expect(r.opposingEngaged, isTrue, reason: '병목이 영구 정체가 아니어야(누군가 교전 도달)');
    expect(run().dump, r.dump); // 결정성
  });

  test('S4 다리 끝 삼각교착: 다리 위 유닛이 band 밖 적에게 걸어가 교전(제2 교착 없음)', () {
    // me를 다리 위, ai를 다리 끝 바로 밖(band 밖, 반대편)에 근접 배치.
    _Run run() => _run(_deck(AttackType.melee), _deck(AttackType.melee), [
          (true, const Vec2(72, 340), 1),   // 다리 위(band 안, x=72), 강 남
          (false, const Vec2(72, 290), 1),  // 다리 끝 밖(|290-320|=30>24=band 밖), 강 북
        ], 220);
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    expect(r.opposingEngaged, isTrue,
        reason: '다리 끝에서 A가 band 벗어나 B편으로 걸어가 교전해야(제2 교착 없음)');
    expect(run().dump, r.dump); // 결정성
  });
```

Run: `flutter test test/battle/bridge_separation_scenario_test.dart`
Expected: **PASS**(4 시나리오 가드 그린). S3/S4가 `opposingEngaged=false`면 = 병목/삼각 제2교착 실재 → **STOP·유저에게 보고**(yield 규칙 정련 = 교전-상대-한정 앵커 재설계 필요).

- [ ] **Step 4: 전 스위트 + analyze + 결정성 최종**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/ test/battle/bridge_separation_scenario_test.dart`
Expected: **PASS 전부**(114+신규, 골든 `runScenario()==runScenario()` 포함) · analyze 클린.

- [ ] **Step 5: Commit**
```bash
git add apps/mobile/test/battle/bridge_separation_scenario_test.dart
git commit -m "test(battle): 다리/분리 시나리오 4종(S1 교착해소·S2 원거리앵커·S3 병목·S4 다리끝) 가드+대형덤프"
```

---

### Task 4: fix#1 완성 — 전투 게이트 다리-우회 + 공유 canEngage + 가드 강화 (corrective)

**배경(T3 finding A):** fix#1(T1)은 `stepToward` **교전 상태** 게이트만 다리-우회했으나, `battle_sim.dart:154` **전투/데미지** 스텝에 별도 `sameSide` 게이트가 있어 다리 유닛이 `attacking`은 되지만 **데미지 0**(불가시 교착). 리터럴 중복이 반쪽-fix의 구조적 원인 → **공유 함수로 단일화.**

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/battle_field.dart` (canEngage 추가)
- Modify: `apps/mobile/lib/features/battle/sim/targeting.dart` (stepToward → canEngage)
- Modify: `apps/mobile/lib/features/battle/sim/battle_sim.dart:154` (전투 게이트 → canEngage)
- Modify: `apps/mobile/test/battle/bridge_separation_scenario_test.dart` (S1/S4 가드 HP-기반 + S3 좌표)

**Interfaces:**
- Produces: `BattleField.canEngage(Vec2 a, Vec2 b) -> bool` (= sameSide || (onBridge&&onBridge)). targeting·battle_sim 공유.

- [ ] **Step 1: Finding A 재현(강화 가드가 red) — S1 HP-기반 가드 추가**

`bridge_separation_scenario_test.dart`의 `_Run`에 `anyDamage` 필드 추가, `_run` 루프에 기록:
```dart
        if (sim.state.entities.any((e) => !e.isStructure && e.hp < e.maxHp)) {
          anyDamage = true;
        }
```
(`_Run` 생성자·`_run` 반환에 `anyDamage` 배선.) S1 테스트에 가드 추가:
```dart
    expect(r.anyDamage, isTrue, reason: '다리 교전이 실제 데미지를 교환해야(attacking-무데미지 아님)');
```
Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/bridge_separation_scenario_test.dart`
Expected: **FAIL** — S1의 `anyDamage=false`(다리 유닛이 attacking이나 :154 게이트가 데미지 차단 = Finding A 재현).

- [ ] **Step 2: canEngage 추출 + 두 게이트 단일화**

`battle_field.dart`의 `onBridge` 아래 추가:
```dart
  /// 교전 가능: 같은 편 또는 둘 다 다리 위. stepToward(교전 상태)와 battle_sim(데미지 적용)이
  /// 공유 — 두 게이트 조건을 단일화(리터럴 중복 = 반쪽-fix 구조적 원인 제거).
  static bool canEngage(Vec2 a, Vec2 b) => sameSide(a, b) || (onBridge(a) && onBridge(b));
```
`targeting.dart` `stepToward`의 T1 인라인 조건을 공유 함수로:
```dart
  final canEngage = BattleField.canEngage(unit.pos, target.pos);
  if (canEngage && unit.pos.distanceTo(target.pos) <= unit.range) {
    unit.state = EntityState.attacking;
    return;
  }
```
`battle_sim.dart:154`를 교체:
```dart
      if (!BattleField.canEngage(e.pos, target.pos)) continue; // 강 건너 공격 불가(다리 위는 예외)
```
(⚠️ 구조물은 onBridge=false라 타워 교전은 sameSide 그대로 = 무변경. 유닛-유닛 다리 교전만 열림.)

- [ ] **Step 3: S3 좌표 수정 + S1/S4 HP 가드**

S3 deploy `(72, 450)`는 아군 타워와 겹쳐 obstacle-lock(finding C). `BattleField.towersFor(Owner.me)` 위치를 확인해 **towerObstacleRadius(24) 밖**의 좌표로 이동(예: 다리 x=72 유지하되 타워 y에서 충분히 떨어진 y, 또는 x를 타워 x에서 오프셋). S4 테스트에도 `expect(r.anyDamage, isTrue)` 추가(다리 끝에서 걸어가 실제 교전).

- [ ] **Step 4: 재실행 — A 해소 확인 / B·C 관찰 / 결정성 / 전 스위트**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/bridge_separation_scenario_test.dart -r expanded`
- **A 해소**: S1/S4 `anyDamage=true`(다리 유닛 데미지 교환) + 최종 사망 발생.
- **B 재판정**: S3에서 A 수정 후 **뒤 유닛이 영구 정체하는지 관찰**(front 사망→rear 전진 = 해소 예상). 여전히 비트-동일 pos로 수백 틱 정체면 → **STOP·보고**(B 실재, 라우팅 논의). 보고서에 S3 dump + 정체 여부/틱 명시.
- **C 해소**: S3 배치가 타워 obstacle-lock 안 됨.
Run(전체): `flutter test test/battle/ && flutter analyze lib/features/battle/ test/battle/bridge_separation_scenario_test.dart`
Expected: 전부 PASS(골든 결정성 `runScenario()==runScenario()` 포함) · analyze 클린. **B가 정체로 판정되면 그 시나리오만 STOP·보고**(가드 약화 금지).

- [ ] **Step 5: Commit**
```bash
git add apps/mobile/lib/features/battle/sim/battle_field.dart \
        apps/mobile/lib/features/battle/sim/targeting.dart \
        apps/mobile/lib/features/battle/sim/battle_sim.dart \
        apps/mobile/test/battle/bridge_separation_scenario_test.dart
git commit -m "fix(battle): 전투 게이트도 다리-우회 — canEngage 공유로 반쪽-fix 완성(다리 유닛 실제 교전)

T3 finding A: stepToward 교전게이트만 우회했고 battle_sim:154 데미지게이트는 sameSide라
다리 유닛이 attacking-무데미지 교착. sameSide||(onBridge&&onBridge)를 canEngage로 추출해
targeting/battle_sim 단일화. 시나리오 가드를 HP-기반으로 강화(state-only가 A를 놓쳤음)."
```

---

## Self-Review (완료)
**Spec 커버리지:** #1 onBridge 교전존(T1) ✓ · #2 state앵커 yield(T2) ✓ · targeting:64 뒤집기+before/after(T1) ✓ · 개활지 보존(T1) ✓ · asymmetric+기존 collision 그린(T2) ✓ · 시나리오 S1–S4 가드+덤프(T3) ✓ · chokepoint/삼각교착 실행·관찰(T3, 가드+유저 육안) ✓ · 골든 재생성 불필요(§Global) ✓ · 결정성(각 시나리오 run()==run())✓.

**⭐ 체크포인트↔태스크:** 교착 재현(T1 Step1 현-코드 moving 확인)→뒤집기 red→green(T1) / 개활지 x=180 moving 보존(T1) / asymmetric red→green + 기존 collision 무수정 그린(T2) / 시나리오 자동 가드 + `print(dump)` 대형 방출(T3) / 결정성 run()==run()(T3 각 시나리오).

**타입 일관성:** `onBridge(Vec2)->bool`(T1 정의↔targeting 소비). `EntityState.attacking`(T2, entity.dart). 시나리오 가드 `e.state=='attacking'`(문자열, `e.state.name`). `UnitSpec(attackType:)`·`DeployInput(cardId,pos,tick)` 확인됨.

**Placeholder 스캔:** 없음. 시나리오 deploy 좌표/틱은 구체 시작값 + "트리거 검증(가드 불변)" 명시(플레이스홀더 아님, 시나리오 테스트 표준 관행).

## 실행 핸드오프
- **권장: Subagent-Driven** — T당 fresh 서브에이전트 + 2단계 리뷰. ⭐ 체크포인트를 리뷰 게이트로. **T3에서 S3/S4 가드 실패 = 병목/삼각 실재 → STOP·유저 보고**(yield 정련).
- 전제: `cd apps/mobile && flutter test`(Flutter 3.32.5). 완료 후 유저가 기기에서 S3/S4 대형 육안 판정 → 통과 시 머지.
