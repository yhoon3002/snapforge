# 소프트 앵커 + 접선 슬라이드 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 근접이 앵커된 원거리 뒤에 완전히 막히는 문제를 CR식으로 — 앵커가 소량 밀리고(A), 막힌 mover가 목표 향해 앵커를 접선으로 돌아 흐르게(B) 한다.

**Architecture:** `collision.separateEntities`의 유닛-유닛 asymmetric(정확히 한쪽만 `attacking`) 분기에 소프트 앵커 + 접선 슬라이드를 넣는다. 슬라이드 방향은 이미 있는 `Entity.facing`(이동 의도)로 결정 — **facing 자체는 무변경(변위만 접선)**. 결정적(순수 조건·id tie-break·RNG 0).

**Tech Stack:** Dart 순수 sim, `flutter test`.

## Global Constraints
- **순수 sim·결정성.** 변위/방향 전부 좌표·state·facing 순수 조건 + id tie-break. RNG 0, id순 유지. 골든 `runScenario()==runScenario()` + 시나리오 `run()==run()` 불변.
- **⭐ facing 불변.** `separateEntities`는 `pos`만 씀, **`facing`(및 pos 외 필드)은 무변경**. (안 그러면 다음 틱 stepToward 접선 드리프트 + 2회 반복 내 오염.)
- **스코프 국소.** asymmetric(한쪽만 attacking)만 변경. **symmetric(둘 다 moving/attacking)·타워 분리·강 코리도 클램프·개활지/다리 게이트(canEngage) 무변경.**
- **명시적 staging.** 각 태스크는 그 태스크 파일만 `git add`. **`git add -A` 금지.** 미커밋 `apps/mobile/lib/data/card_gen_service.dart`(터널) 절대 무접촉.
- **작업 디렉터리** `apps/mobile`. 테스트 `flutter test <path>`, 분석 `flutter analyze lib/features/battle/`.
- 커밋 끝: `Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>`. 브랜치 `fix/bridge-and-separation`(이어 붙임).

## 확정 상수/API
`unitCollisionRadius=10`(uu=20) · `unitAttackRange=22`(melee) · `rangedAttackRange=55` · ai 타워 y≈192(lane)·x∈{72,288). `Vec2`: `+ - scale(s) length normalized()` (dot 없음 → `t.x*f.x+t.y*f.y` 수동). `Entity.facing`(Vec2, stepToward가 매틱 목표 방향으로 세팅) · `Entity.id`(int, `.isEven`).

## File Structure
| 파일 | 태스크 | 변경 |
|------|-------|------|
| `lib/features/battle/sim/battle_config.dart` | T1 | 상수 2 (kAnchorSoftRatio·kSlideStrength) |
| `lib/features/battle/sim/collision.dart` | T1 | asymmetric 분기 → `_slideYield` |
| `test/battle/collision_test.dart` | T1 | facing불변·소프트앵커·접선방향·symmetric회귀 |
| `test/battle/bridge_separation_scenario_test.dart` | T2 | S5(crossing 가드)+2melee+조합성 덤프 |

의존: **T1 → T2.**

---

### Task 1: 소프트 앵커 + 접선 슬라이드 (collision.dart)

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/battle_config.dart` (상수 2)
- Modify: `apps/mobile/lib/features/battle/sim/collision.dart` (asymmetric 분기 + `_slideYield`)
- Test: `apps/mobile/test/battle/collision_test.dart`

**Interfaces:**
- Produces: 파일-프라이빗 `_slideYield(Entity anchor, Entity mover, double total)`. `BattleConfig.kAnchorSoftRatio`·`kSlideStrength`.

- [ ] **Step 1: 실패 테스트 — facing불변·소프트앵커·접선·symmetric회귀**

`collision_test.dart`에 추가(상단에 `import '.../vec2.dart'`, `EntityState` 이미 import됨):
```dart
  test('facing 불변: separate는 변위만, mover.facing 무변경', () {
    final anchor = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final mover = _u(2, const Vec2(180, 405))..facing = const Vec2(0, -1); // 목표 북
    separateEntities([anchor, mover]);
    expect(mover.facing, const Vec2(0, -1)); // 의도 불변(변위만 접선)
  });

  test('소프트 앵커: 앵커가 소량 밀림(0<Δ<mover Δ), 완전벽 아님', () {
    final anchor = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final mover = _u(2, const Vec2(180, 405))..facing = const Vec2(0, -1);
    final aY0 = anchor.pos.y; final mP0 = mover.pos;
    separateEntities([anchor, mover]);
    final aMoved = (anchor.pos.y - aY0).abs();
    final mMoved = mover.pos.distanceTo(mP0);
    expect(aMoved, greaterThan(0));            // 0% 벽 아님(소량 밀림)
    expect(aMoved, lessThan(mMoved));          // 앵커는 mover보다 덜 밀림
  });

  test('접선 슬라이드: facing⊥radial일 때 mover 변위에 x(접선) 성분', () {
    // radial(mover-anchor)=+x축, facing=+y(수직) → mover는 x 아닌 y(접선)로 슬라이드.
    final anchor = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final mover = _u(2, const Vec2(188, 400))..facing = const Vec2(0, -1); // 겹침(dist8<20), 목표 북
    final mP0 = mover.pos;
    separateEntities([anchor, mover]);
    expect((mover.pos.y - mP0.y).abs(), greaterThan(0)); // 접선(y) 성분 존재 = 순수 x분리 아님
  });

  test('symmetric 무변경: 둘 다 moving → y-대칭(회귀)', () {
    final a = _u(1, const Vec2(180, 400));
    final b = _u(2, const Vec2(180, 405)); // 둘 다 moving 기본
    separateEntities([a, b]);
    expect((a.pos.y - b.pos.y).abs(), greaterThan((a.pos.x - b.pos.x).abs())); // y축 분리
    expect(a.pos.x, 180); expect(b.pos.x, 180); // x 드리프트 없음
  });

  test('결정성: asymmetric 슬라이드 2회 동일', () {
    List<Vec2> run() {
      final an = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
      final mv = _u(2, const Vec2(186, 402))..facing = const Vec2(0, -1);
      separateEntities([an, mv]);
      return [an.pos, mv.pos];
    }
    expect(run(), run());
  });
```

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/collision_test.dart`
Expected: **FAIL** — 현행 asymmetric은 앵커 0% 밀림(소프트 테스트 fail) + 순수 y(접선 테스트 fail). facing불변/symmetric은 이미 그린일 수 있음.

- [ ] **Step 2: 상수 + `_slideYield` 구현 + asymmetric 분기 교체**

`battle_config.dart` 충돌·분리 섹션에 추가:
```dart
  static const double kAnchorSoftRatio = 0.2; // 소프트 앵커: 앵커 흡수 push 비율(0=완전벽,0.5=대칭). S2-바운드.
  static const double kSlideStrength = 0.5;   // 접선 슬라이드: mover 변위의 접선 성분 가중(0=순수분리,1=최대).
```
`collision.dart` 파일 끝(`separateEntities` 밖)에 헬퍼 추가:
```dart
/// 소프트 앵커 + 접선 슬라이드. 앵커=소량(radial back), mover=목표 향해 앵커를 돌아가는
/// 접선으로 전량. total=겹침 해소량(uu-dist, 완전겹침이면 uu).
/// ⚠️ mover.facing 무변경(변위만 접선, 의도 불변) — pos만 씀.
void _slideYield(Entity anchor, Entity mover, double total) {
  final r = BattleConfig.kAnchorSoftRatio;
  final k = BattleConfig.kSlideStrength;
  var radial = mover.pos - anchor.pos;                       // anchor→mover(밀어내기)
  radial = radial.length < 1e-6 ? const Vec2(0, 1) : radial.normalized();
  final t1 = Vec2(-radial.y, radial.x);
  final t2 = Vec2(radial.y, -radial.x);
  final f = mover.facing;
  final dot = t1.x * f.x + t1.y * f.y;                       // Vec2에 dot 없음 — 수동
  final tangent = dot.abs() < 1e-9
      ? (mover.id.isEven ? t1 : t2)                          // facing⊥radial → id tie-break(결정적)
      : (dot > 0 ? t1 : t2);                                 // facing 쪽으로 돎
  var dir = radial.scale(1 - k) + tangent.scale(k);
  dir = dir.length < 1e-6 ? radial : dir.normalized();
  anchor.pos = anchor.pos + radial.scale(-r * total);        // 앵커 소량(mover 반대편)
  mover.pos = mover.pos + dir.scale((1 - r) * total);        // mover 전량(분리+슬라이드 blend)
}
```
`separateEntities` 유닛-유닛 루프에서 `if (dist >= uu) continue;` 다음(현 aAnchor/bAnchor 계산 이후)의 **완전겹침 분기 + push 분기 전체**를 교체:
```dart
        final aAnchor = a.state == EntityState.attacking;
        final bAnchor = b.state == EntityState.attacking;
        final total = dist < 1e-6 ? uu : (uu - dist); // 겹침 해소 총량
        if (aAnchor != bAnchor) {
          // 정확히 한쪽만 attacking → 소프트 앵커 + 접선 슬라이드
          _slideYield(aAnchor ? a : b, aAnchor ? b : a, total);
          continue;
        }
        // 둘 다 moving 또는 둘 다 attacking → 현행 y-축 대칭(무변경)
        if (dist < 1e-6) {
          final s = a.owner == Owner.me ? 1.0 : -1.0;
          a.pos = Vec2(a.pos.x, a.pos.y + s * uu / 2);
          b.pos = Vec2(b.pos.x, b.pos.y - s * uu / 2);
        } else {
          final push = (uu - dist) / 2;
          final bDir = a.pos.y <= b.pos.y ? 1.0 : -1.0;
          a.pos = Vec2(a.pos.x, a.pos.y - bDir * push);
          b.pos = Vec2(b.pos.x, b.pos.y + bDir * push);
        }
```

- [ ] **Step 3: 그린 + 기존 asymmetric 테스트 갱신(의도 변경) + 전 스위트**

T2(이전) asymmetric 테스트(`asymmetric yield: attacking 앵커 → moving만 밀림`, `완전겹침 asymmetric`)는 **앵커 0% 밀림**을 단언 → 소프트 앵커로 **의도 변경**. 두 테스트를 갱신: `expect(anchor.pos, unchanged)` → `expect(앵커 소량 밀림 0<Δ<mover Δ)` (before/after를 테스트 주석+커밋에). `둘 다 attacking → 대칭`은 무변경(그린).
Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/`
Expected: **PASS 전부** — 신규 facing불변·소프트·접선·결정성 + 갱신된 asymmetric + **symmetric/골든/결정성 무변경 그린.**

- [ ] **Step 4: Commit**
```bash
git add apps/mobile/lib/features/battle/sim/battle_config.dart \
        apps/mobile/lib/features/battle/sim/collision.dart \
        apps/mobile/test/battle/collision_test.dart
git commit -m "fix(battle): 소프트 앵커 + 접선 슬라이드 — 근접이 앵커된 원거리를 빗겨 지나감

앵커 0%밀림(완전벽)→kAnchorSoftRatio(~0.2) 소량. mover 변위를 facing-접선으로(kSlideStrength
~0.5) 앵커를 돌아 흐름. facing 무변경(변위만 접선). 결정적(id tie-break·RNG0). asymmetric
테스트 의도변경(앵커 소량밀림), symmetric 무변경."
```

---

### Task 2: S5 시나리오 (crossing 가드 + 2melee + 조합성 덤프)

**Files:**
- Modify: `apps/mobile/test/battle/bridge_separation_scenario_test.dart` (S5 추가)

**Interfaces:**
- Consumes: `BattleSim`, `DeckSpec`/`UnitSpec(attackType)`, `DeployInput`, `sim.state.entities`(`.state`·`.pos`·`.owner.name`·`.isStructure`·`.id`·`.hp`·`.maxHp`), `debugAsciiField()`.

> **⭐ 가드 = crossing(y-전진 아님):** 근접의 y가 원거리의 y를 *넘어선* 틱이 존재(빗겨 지나감) + 이후 근접 교전. "옆에 나란히 멈춤(반쯤)" 배제. **정성 대형 = 유저 기기 육안.**

- [ ] **Step 1: S5 단일 근접 (crossing 가드) 작성**

`bridge_separation_scenario_test.dart` `main()`에 추가:
```dart
  test('S5 타워앞 원거리+근접후속: 근접이 원거리를 빗겨 지나가 교전(막힘 아님)', () {
    // me 원거리가 적 타워(ai lane y≈192) 사거리서 사격(anchored) + me 근접 후속.
    ({String dump, bool crossed, bool meleeEngaged}) run() {
      final sim = BattleSim(meDeck: _deck(AttackType.ranged),
          aiDeck: _deck(AttackType.melee), seed: 7);
      sim.applyInput(DeployInput(cardId: sim.state.meHand.first,
          pos: const Vec2(72, 360), tick: 1)); // 원거리: 다리 x, me 남
      final buf = StringBuffer();
      var crossed = false; var meleeEngaged = false; int? rangedId; int? meleeId;
      for (var t = 0; t < 420; t++) {
        if (t == 150) { // 원거리가 전진해 타워 사격 진입한 뒤 근접 후속
          sim.applyInput(DeployInput(cardId: sim.state.meHand.first,
              pos: const Vec2(72, 360), tick: t));
        }
        sim.tick();
        final me = sim.state.entities
            .where((e) => !e.isStructure && e.owner.name == 'me').toList();
        // 원거리=먼저 소환(작은 id)·attacking / 근접=나중(큰 id).
        for (final e in me) {
          if (e.attackType.name == 'ranged') rangedId ??= e.id;
          if (e.attackType.name == 'melee') meleeId ??= e.id;
        }
        final ranged = me.where((e) => e.id == rangedId);
        final melee = me.where((e) => e.id == meleeId);
        if (ranged.isNotEmpty && melee.isNotEmpty) {
          // crossing: 근접 y가 원거리 y보다 작아짐(북으로 지나침; me는 북진=y감소).
          if (melee.first.pos.y < ranged.first.pos.y) crossed = true;
          if (crossed && melee.first.state == 'attacking') meleeEngaged = true;
        }
        if (t % 60 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
      }
      return (dump: buf.toString(), crossed: crossed, meleeEngaged: meleeEngaged);
    }
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    expect(r.crossed, isTrue, reason: '근접이 원거리를 빗겨 *지나쳐야*(옆 정체 아님)');
    expect(r.meleeEngaged, isTrue, reason: '지나친 뒤 근접이 교전(제 일을 함)');
    expect(run().dump, r.dump); // 결정성
  });
```
(⚠️ 트리거 검증: 원거리가 실제 타워 사거리서 `attacking`에 드는지·근접이 뒤에 붙는지 덤프로 확인, 안 되면 좌표/틱 조정하되 가드(crossed+engaged) 유지. `EntitySnapshot`이 `attackType` 노출하는지 확인 — 없으면 원거리/근접을 배치 순서(id)로 구분.)

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/bridge_separation_scenario_test.dart -r expanded`
Expected: **PASS**(fix가 T1에 있어 근접이 슬라이드로 지나감). crossed=false면 = 슬라이드 부족 → **STOP·보고**(kSlideStrength 상향 or 조합성 정련).

- [ ] **Step 2: S5 2-melee 변형 (조합성 첫 관문)**

같은 파일에 추가 — 근접 2기 후속, **둘 다 crossing**:
```dart
  test('S5-2 근접 2기: 둘 다 원거리를 지나침(조합성 첫 관문)', () {
    ({String dump, int crossedCount}) run() {
      final sim = BattleSim(meDeck: _deck(AttackType.ranged),
          aiDeck: _deck(AttackType.melee), seed: 7);
      sim.applyInput(DeployInput(cardId: sim.state.meHand.first,
          pos: const Vec2(72, 360), tick: 1));
      final buf = StringBuffer(); int? rangedId; final meleeIds = <int>{};
      final crossedIds = <int>{};
      for (var t = 0; t < 460; t++) {
        if (t == 150) sim.applyInput(DeployInput(cardId: sim.state.meHand.first, pos: const Vec2(66, 360), tick: t));
        if (t == 160) sim.applyInput(DeployInput(cardId: sim.state.meHand.first, pos: const Vec2(78, 360), tick: t));
        sim.tick();
        final me = sim.state.entities.where((e) => !e.isStructure && e.owner.name == 'me').toList();
        for (final e in me) {
          if (e.attackType.name == 'ranged') { rangedId ??= e.id; }
          else { meleeIds.add(e.id); }
        }
        final ranged = me.where((e) => e.id == rangedId);
        if (ranged.isNotEmpty) {
          for (final e in me) {
            if (meleeIds.contains(e.id) && e.pos.y < ranged.first.pos.y) crossedIds.add(e.id);
          }
        }
        if (t % 60 == 0) buf.write('t$t\n${sim.state.debugAsciiField()}\n');
      }
      return (dump: buf.toString(), crossedCount: crossedIds.length);
    }
    final r = run();
    // ignore: avoid_print
    print(r.dump);
    expect(r.crossedCount, greaterThanOrEqualTo(2), reason: '근접 2기 모두 지나쳐야(조합성 정체 없음)');
    expect(run().dump, r.dump);
  });
```
Run: `flutter test test/battle/bridge_separation_scenario_test.dart -r expanded`
Expected: **PASS**(둘 다 crossing). `crossedCount<2`면 = **조합성 리스크 실재**(반복 슬라이드 상쇄/정체) → **STOP·보고**(dump + 몇 기가 막혔나) → "가장 가까운 blocking anchor 1개 국한" 정련 논의. **가드 약화 금지.**

- [ ] **Step 3: 전 스위트 + 결정성 + analyze**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/ test/battle/bridge_separation_scenario_test.dart`
Expected: **PASS 전부** — S5·S5-2 + **S1~S4 무수정 그린(특히 S2 원거리 변위≤10 = A 상한 검증)** + 골든 결정성 + analyze 클린.

- [ ] **Step 4: Commit**
```bash
git add apps/mobile/test/battle/bridge_separation_scenario_test.dart
git commit -m "test(battle): S5 타워앞 원거리+근접후속 crossing 가드 + 2melee 조합성 관문"
```

---

## Self-Review (완료)
**Spec 커버리지:** A 소프트앵커(T1) ✓ · B 접선슬라이드 facing활용(T1) ✓ · facing 불변(T1 test) ✓ · 상수 2(T1) ✓ · 결정성 id tie-break(T1) ✓ · S5 crossing 가드(T2) ✓ · 2melee 조합성 관문(T2) ✓ · S1~S4/S2 상한(T2 Step3) ✓ · 조합성 실행·관찰+STOP(T2 Step2) ✓.

**⭐ 체크포인트↔태스크:** facing불변 단언(T1) / 소프트앵커 0<Δ<mover(T1) / 접선 x성분(T1) / symmetric 무변경(T1) / S5 crossing(옆정체 아님)+2melee(T2) / 조합성 STOP(T2) / S2 상한(T2).

**타입 일관성:** `_slideYield(Entity,Entity,double)`·`kAnchorSoftRatio`·`kSlideStrength` 일관. `Vec2` 연산(+/-/scale/normalized, dot 수동)·`Entity.facing`·`.id.isEven` 확인됨. `EntitySnapshot.attackType.name`(원거리/근접 구분) — T2 Step1 트리거검증에서 미노출 시 id-순서 폴백 명시.

**Placeholder 스캔:** 없음. 상수 기본값·시나리오 좌표는 구체값 + "트리거 검증(가드 불변)" 명시.

## 실행 핸드오프
- **Subagent-Driven** — 모델 라우팅(model-routing-rule): **implementer=opus**(설계 확정: 접선계산·분기위치·상수 명시), **reviewer 2인=fable**, **판정=fable**(오케=메인루프 opus, 위임 안 하면 현 모델). **T별 사용 모델 보고 포함.**
- **STOP 조건**: T2에서 S5 crossed=false 또는 2melee crossedCount<2 = 슬라이드/조합성 실재 → 서브에이전트 STOP·유저 보고(가드 약화 금지).
- 완료 후 유저 기기에서 근접 흐름 육안 판정 → 통과 시 (bridge-and-separation 전체) 머지.
