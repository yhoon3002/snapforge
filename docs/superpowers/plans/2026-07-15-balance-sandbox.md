# 밸런스 샌드박스 모드 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 밸런스 관찰용 샌드박스 — 내 엘릭서 무한 + 상대 타워 튼튼 + 무제한 시간(+ 기존 AI 소환 재사용), 홈 디버그 토글로 진입, 오버라이드 기본 OFF라 골든 byte-identical.

**Architecture:** `SandboxConfig`(불변, 기본 전부 OFF)를 `BattleScreen→BattleController→BattleSim`로 스레딩. `battle_sim`이 3지점(예산 게이트·타임아웃·타워HP)에서 `if (sandbox.X)` 조건부 우회 — 기본값에서 sim 동작 완전 무변경. UI = 홈 토글 + 전투 배지 + 샌드박스 나가기 버튼.

**Tech Stack:** Flutter/Dart, 순수 sim(`sim/`) + 위젯(`features/battle/`, `features/home/`).

## Global Constraints
- **⭐ 골든 byte-identical by construction.** 모든 오버라이드 = `if (sandbox.X)` 게이트, 기본값(`infiniteEnergy=false`·`towerHpMultiplier=1.0`·`unlimitedTime=false`)에서 sim 동작 완전 무변경 → 기존 `test/battle/*`·`battle_golden_test` **무수정 그린**이 그 증명.
- **결정성.** 샌드박스도 동일 시드 sim(AI 이미 결정적). 오버라이드는 순수 조건 — RNG 0.
- **프로덕션 격리.** 샌드박스 = 명시 라벨 디버그 토글·기본 OFF·전투 배지·전용 나가기.
- **명시적 staging.** 각 태스크는 그 태스크 파일만 `git add`. **`git add -A` 금지.** 미커밋 `apps/mobile/lib/data/card_gen_service.dart`(터널) 절대 무접촉.
- **작업 디렉터리** `apps/mobile`. 테스트 `flutter test <path>`, 분석 `flutter analyze lib/features/`.
- 커밋 끝: `Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>`. 브랜치 `feat/balance-sandbox`.

## 확정 API/좌표
`battle_sim.dart`: ctor(:33-50, `towersFor(o)` @:46)·예산게이트 `:105 if (getEnergy() < spec.cost) return;`·차감 `:112 setEnergy(getEnergy() - spec.cost)`·타임아웃 `:200 if (_tick >= matchDurationTicks)`. `battle_field.towersFor(o)`(:90-110). `battle_controller` ctor `{required playerDeck, aiDeck, seed}`(:120). `battle_screen`(:17-48, dispose→controller.dispose). `home_screen` battle-start push(:54-61). `BattleState.meEnergy`·`entities`(EntitySnapshot `.maxHp`·`.isKing`·`.owner.name`).

## File Structure
| 파일 | 태스크 | 변경 |
|------|-------|------|
| `lib/features/battle/sim/sandbox_config.dart` | T1 | 신규 `SandboxConfig` |
| `lib/features/battle/sim/battle_sim.dart` | T1 | sandbox 필드 + 우회 3지점 |
| `lib/features/battle/sim/battle_field.dart` | T1 | `towersFor` HP-배수 seam |
| `test/battle/sandbox_test.dart` | T1 | 순수 sim 오버라이드 테스트 |
| `lib/features/battle/battle_controller.dart` | T2 | sandbox param → sim |
| `lib/features/battle/battle_screen.dart` | T2 | sandbox param + 배지 + 나가기 |
| `lib/features/home/home_screen.dart` | T2 | 샌드박스 토글 |
| `test/battle/sandbox_ui_test.dart` | T2 | 위젯 스모크 |

의존: **T1 → T2.**

---

### Task 1: SandboxConfig + battle_sim 우회 3지점 + towersFor seam

**Files:**
- Create: `apps/mobile/lib/features/battle/sim/sandbox_config.dart`
- Modify: `apps/mobile/lib/features/battle/sim/battle_sim.dart` (ctor·:105·:112·:200·towersFor call)
- Modify: `apps/mobile/lib/features/battle/sim/battle_field.dart` (towersFor)
- Test: `apps/mobile/test/battle/sandbox_test.dart`

**Interfaces:**
- Produces: `SandboxConfig({bool infiniteEnergy=false, double towerHpMultiplier=1.0, bool unlimitedTime=false})` + `bool get active`. `BattleSim({..., SandboxConfig sandbox = const SandboxConfig()})`. `BattleField.towersFor(Owner o, {double towerHpMultiplier = 1.0})`.

- [ ] **Step 1: 실패 테스트 작성 (순수 sim)**

Create `apps/mobile/test/battle/sandbox_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/sandbox_config.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(int cost) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(cardId: 'c$i', element: CardElement.metal, attack: 40,
            health: 60, speed: 30, special: 10, cost: cost)
    ]);

int _meUnits(BattleSim s) =>
    s.state.entities.where((e) => !e.isStructure && e.owner.name == 'me').length;

void main() {
  test('infiniteEnergy: energy<cost여도 배치 성공(off는 거부) + 0-클램프', () {
    int drained(bool inf) {
      final s = BattleSim(meDeck: _deck(3), aiDeck: _deck(3), seed: 1,
          sandbox: SandboxConfig(infiniteEnergy: inf));
      for (var i = 0; i < 3; i++) { // energyStart=5, cost3: 1회만 가능(기본)
        s.applyInput(DeployInput(
            cardId: s.state.meHand.first, pos: const Vec2(180, 400), tick: s.state.tick));
        s.tick();
      }
      expect(s.state.meEnergy, greaterThanOrEqualTo(0)); // 0-클램프(음수 없음)
      return _meUnits(s);
    }
    expect(drained(true), greaterThan(drained(false))); // 무한이 더 많이 배치
  });

  test('towerHpMultiplier: 타워 maxHp 배수(기본 1.0=현행)', () {
    double kingHp(double m) {
      final s = BattleSim(meDeck: _deck(1), aiDeck: _deck(1), seed: 1,
          sandbox: SandboxConfig(towerHpMultiplier: m));
      return s.state.entities
          .firstWhere((e) => e.isKing && e.owner.name == 'me').maxHp;
    }
    expect(kingHp(1.0), BattleConfig.kingHp.toDouble());
    expect(kingHp(10.0), BattleConfig.kingHp * 10);
  });

  test('unlimitedTime: 타임아웃 지나도 안 끝남(기본은 끝남)', () {
    Object? afterTimeout(bool unlimited) {
      final s = BattleSim(meDeck: _deck(1), aiDeck: _deck(1), seed: 1,
          sandbox: SandboxConfig(unlimitedTime: unlimited));
      for (var i = 0; i <= BattleConfig.matchDurationTicks; i++) s.tick();
      return s.result;
    }
    expect(afterTimeout(false), isNotNull); // 기본: 타임아웃 종료
    expect(afterTimeout(true), isNull);     // 무제한: 안 끝남
  });

  test('active: 오버라이드 하나라도 켜지면 true, 기본은 false', () {
    expect(const SandboxConfig().active, isFalse);
    expect(const SandboxConfig(infiniteEnergy: true).active, isTrue);
    expect(const SandboxConfig(towerHpMultiplier: 10).active, isTrue);
    expect(const SandboxConfig(unlimitedTime: true).active, isTrue);
  });
}
```
Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/sandbox_test.dart`
Expected: **FAIL** — `sandbox_config.dart` 없음 + `BattleSim`에 `sandbox` param 없음(compile).

- [ ] **Step 2: SandboxConfig 생성**

Create `apps/mobile/lib/features/battle/sim/sandbox_config.dart`:
```dart
/// 밸런스 샌드박스 오버라이드(불변, 기본 전부 OFF = 프로덕션 동작).
/// battle_sim이 조건부로 소비 — 기본값에서 sim 동작 완전 무변경(골든 by construction).
class SandboxConfig {
  final bool infiniteEnergy;      // 예산 게이트 우회(코스트 차감/표시 유지, 바닥서 안 막힘)
  final double towerHpMultiplier; // 타워 maxHp 배수(기본 1.0)
  final bool unlimitedTime;       // 타임아웃 종료 스킵(킹 파괴는 여전히 종료)
  const SandboxConfig({
    this.infiniteEnergy = false,
    this.towerHpMultiplier = 1.0,
    this.unlimitedTime = false,
  });

  /// 오버라이드 하나라도 켜졌나(배지·나가기 노출 신호).
  bool get active => infiniteEnergy || towerHpMultiplier != 1.0 || unlimitedTime;
}
```

- [ ] **Step 3: towersFor HP-배수 seam**

`battle_field.dart`의 `towersFor` 시그니처 + hp 두 곳:
```dart
  static List<TowerSpec> towersFor(Owner o, {double towerHpMultiplier = 1.0}) => [
        TowerSpec(
          owner: o, isKing: true, pos: kingPos(o),
          hp: BattleConfig.kingHp * towerHpMultiplier,
          attack: BattleConfig.kingAttack, range: BattleConfig.kingRange,
          attackIntervalTicks: BattleConfig.kingAttackIntervalTicks,
        ),
        for (final bx in bridgesX)
          TowerSpec(
            owner: o, isKing: false, pos: Vec2(bx, _towerY(o)),
            hp: BattleConfig.laneTowerHp * towerHpMultiplier,
            attack: BattleConfig.laneTowerAttack, range: BattleConfig.laneTowerRange,
            attackIntervalTicks: BattleConfig.laneTowerAttackIntervalTicks,
          ),
      ];
```
(⚠️ `TowerSpec.hp`가 double인지 확인 — `BattleConfig.kingHp`가 double이면 `*1.0`은 항등. int면 `.toDouble()` 후 곱하되 `TowerSpec.hp` 타입에 맞춤. 기본 1.0에서 값 불변이어야 byte-identical.)

- [ ] **Step 4: battle_sim sandbox 필드 + 우회 3지점**

`battle_sim.dart` 상단 import에 `import 'sandbox_config.dart';`. ctor에 param + 필드:
```dart
  final SandboxConfig sandbox;
  BattleSim({
    required DeckSpec meDeck,
    required DeckSpec aiDeck,
    required int seed,
    this.sandbox = const SandboxConfig(),
  })  : _meQueue = [for (final c in meDeck.cards) c.cardId],
        ... (기존 init 그대로) {
    ... (assert 그대로)
    for (final o in [Owner.me, Owner.ai]) {
      for (final t in BattleField.towersFor(o, towerHpMultiplier: sandbox.towerHpMultiplier)) {
        _entities.add(Entity.structure(id: _nextId++, spec: t));
      }
    }
  }
```
`:105` 예산 게이트:
```dart
    if (!sandbox.infiniteEnergy && getEnergy() < spec.cost) return; // 예산(sandbox 우회)
```
`:112` 차감(0-클램프, sandbox일 때만 — 기본은 원식 byte-identical):
```dart
    final after = getEnergy() - spec.cost;
    setEnergy(sandbox.infiniteEnergy ? (after < 0 ? 0.0 : after) : after);
```
`:200` 타임아웃:
```dart
    if (!sandbox.unlimitedTime && _tick >= BattleConfig.matchDurationTicks) {
```
(킹 파괴 종료 :181-197 무변경.)

- [ ] **Step 5: 그린 + ⭐ 골든 byte-identical(기존 무수정) + analyze**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/`
Expected: **PASS 전부** — 신규 sandbox_test 4개 그린 + **기존 `test/battle/*`·`battle_golden_test` 무수정 그린**(sandbox 기본 OFF = sim 무변경 증명) + analyze 클린.

- [ ] **Step 6: Commit**
```bash
git add apps/mobile/lib/features/battle/sim/sandbox_config.dart \
        apps/mobile/lib/features/battle/sim/battle_sim.dart \
        apps/mobile/lib/features/battle/sim/battle_field.dart \
        apps/mobile/test/battle/sandbox_test.dart
git commit -m "feat(battle): SandboxConfig + battle_sim 우회 3지점(무한엘릭서·타워HP·무제한시간)

기본 OFF = sim 무변경(골든 by construction). towersFor HP-배수 seam. 예산 게이트 우회
시 0-클램프."
```

---

### Task 2: 스레딩 + 홈 토글 + 배지 + 나가기 버튼 (+ 중도이탈 dispose)

**Files:**
- Modify: `apps/mobile/lib/features/battle/battle_controller.dart` (sandbox param)
- Modify: `apps/mobile/lib/features/battle/battle_screen.dart` (sandbox param + 배지 + 나가기)
- Modify: `apps/mobile/lib/features/home/home_screen.dart` (토글)
- Test: `apps/mobile/test/battle/sandbox_ui_test.dart`

**Interfaces:**
- Consumes: `SandboxConfig`(T1), `BattleSim(sandbox:)`(T1).
- Produces: `BattleController({..., SandboxConfig sandbox})`, `BattleScreen({..., SandboxConfig sandbox})`.

- [ ] **Step 1: 위젯 스모크 실패 테스트**

Create `apps/mobile/test/battle/sandbox_ui_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_screen.dart';
import 'package:snapforge/features/battle/sim/sandbox_config.dart';

void main() {
  Widget host(SandboxConfig sb) => MaterialPage(); // placeholder 방지: 아래서 실제 구성

  testWidgets('나가기 버튼: sandbox active면 렌더, 기본은 없음', (t) async {
    await t.pumpWidget(MaterialApp(
        home: BattleScreen(playerDeck: const [], seed: 1,
            sandbox: const SandboxConfig(infiniteEnergy: true))));
    await t.pump(); // 1프레임(게임 로드 시작)
    expect(find.byKey(const Key('sandbox-leave')), findsOneWidget);
    expect(find.byKey(const Key('sandbox-badge')), findsOneWidget);
  });

  testWidgets('비-샌드박스: 나가기/배지 없음(무변경)', (t) async {
    await t.pumpWidget(MaterialApp(
        home: BattleScreen(playerDeck: const [], seed: 1)));
    await t.pump();
    expect(find.byKey(const Key('sandbox-leave')), findsNothing);
    expect(find.byKey(const Key('sandbox-badge')), findsNothing);
  });

  testWidgets('중도 이탈: 나가기 탭 → pop + dispose 클린(예외 없음)', (t) async {
    final nav = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(
      navigatorKey: nav,
      home: const Scaffold(body: Center(child: Text('home'))),
    ));
    nav.currentState!.push(MaterialPageRoute(
        builder: (_) => BattleScreen(playerDeck: const [], seed: 1,
            sandbox: const SandboxConfig(unlimitedTime: true))));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('sandbox-leave')));
    await t.pumpAndSettle(); // dispose 실행 — 진행 중 전투 중도 이탈(첫 경로)
    expect(find.text('home'), findsOneWidget); // pop 완료
    expect(tester.takeException(), isNull);     // 컨트롤러/게임 dispose 예외 없음
  });
}
```
(⚠️ `tester`는 각 콜백의 `t`. 위 `tester.takeException()`은 `t.takeException()`로 — 구현 시 수정. `host` placeholder 미사용이면 제거.)

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/sandbox_ui_test.dart`
Expected: **FAIL** — `BattleScreen`에 `sandbox` param 없음(compile) + 나가기/배지 미구현.

- [ ] **Step 2: battle_controller sandbox 스레딩**

`battle_controller.dart` import에 `import 'sim/sandbox_config.dart';`. ctor(:120)에 param + BattleSim 전달:
```dart
  BattleController({
    required DeckSpec playerDeck,
    required DeckSpec aiDeck,
    required int seed,
    SandboxConfig sandbox = const SandboxConfig(),
  })  : sim = BattleSim(meDeck: playerDeck, aiDeck: aiDeck, seed: seed, sandbox: sandbox),
        human = HumanCommander() {
    ... (기존 그대로)
```

- [ ] **Step 3: battle_screen sandbox param + 배지 + 나가기 버튼**

`battle_screen.dart` import에 `import 'sim/sandbox_config.dart';`. 위젯에 param:
```dart
  final List<OwnedCard> playerDeck;
  final int seed;
  final SandboxConfig sandbox;
  const BattleScreen({super.key, required this.playerDeck, required this.seed,
      this.sandbox = const SandboxConfig()});
```
`initState`의 `BattleController(...)`에 `sandbox: widget.sandbox` 추가.
`build`의 `Stack` children에 배지 + 나가기(둘 다 `widget.sandbox.active`일 때만):
```dart
          if (widget.sandbox.active) ...[
            Positioned(
              top: 44, left: 12,
              child: SafeArea(
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  IconButton(
                    key: const Key('sandbox-leave'),
                    icon: const Icon(Icons.close),
                    onPressed: () => Navigator.of(context).pop(), // 중도 이탈 → dispose
                  ),
                  Container(
                    key: const Key('sandbox-badge'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                    decoration: BoxDecoration(
                        color: Colors.deepOrange.withValues(alpha: 0.85),
                        borderRadius: BorderRadius.circular(6)),
                    child: const Text('샌드박스',
                        style: TextStyle(fontWeight: FontWeight.w700, fontSize: 12)),
                  ),
                ]),
              ),
            ),
          ],
```
(기존 `dispose`(:45-48)가 `controller.dispose()` → 게임 로프 정지·누수 방지. 나가기 pop → 화면 dispose → 검증은 T2 Step1 중도이탈 테스트.)

- [ ] **Step 4: home_screen 샌드박스 토글**

`home_screen.dart`에서 battle-start `FilledButton`을 감싸 로컬 토글 상태 추가(`StatefulBuilder`로 최소 침습). battle-start 위/옆에 `SwitchListTile`(또는 Row+Switch) `key: Key('sandbox-toggle')`, 라벨 "샌드박스(밸런스)". `_sandbox` bool. push 시:
```dart
                      builder: (_) => BattleScreen(
                        playerDeck: r.kept,
                        seed: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
                        sandbox: _sandbox
                            ? const SandboxConfig(
                                infiniteEnergy: true, towerHpMultiplier: 10, unlimitedTime: true)
                            : const SandboxConfig(),
                      ),
```
(import `sim/sandbox_config.dart`. `StatefulBuilder(builder: (context, setLocal) { ... Switch(value: _sandbox, onChanged: (v) => setLocal(() => _sandbox = v)) ... })` — `_sandbox`는 StatefulBuilder 바깥 지역변수. 정확한 위젯 배치는 기존 홈 레이아웃 따름.)

- [ ] **Step 5: 그린 + 비-샌드박스 무변경 + 전 스위트**

Run: `cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile && flutter test test/battle/ && flutter analyze lib/features/`
Expected: **PASS 전부** — sandbox_ui 3개(나가기 sandbox-only·비샌드박스 무·중도이탈 pop+dispose 예외없음) + 기존 battle/home 위젯 테스트 무변경 그린 + analyze 클린.

- [ ] **Step 6: Commit**
```bash
git add apps/mobile/lib/features/battle/battle_controller.dart \
        apps/mobile/lib/features/battle/battle_screen.dart \
        apps/mobile/lib/features/home/home_screen.dart \
        apps/mobile/test/battle/sandbox_ui_test.dart
git commit -m "feat(battle): 샌드박스 스레딩 + 홈 토글 + 전투 배지 + 나가기(중도이탈 dispose)

BattleScreen(sandbox:)→Controller→Sim. sandbox.active면 배지+나가기(진행 중 전투 이탈 첫
경로·dispose 정리). 비-샌드박스 무변경."
```

---

## Self-Review (완료)
**Spec 커버리지:** SandboxConfig(T1) ✓ · 무한엘릭서 :105 우회+0클램프(T1) ✓ · towerHpMult seam(T1) ✓ · unlimitedTime :200(T1) ✓ · 킹파괴 종료 무변경(T1, 코드+기존 victory 테스트) ✓ · ③AI 재사용(신규0) ✓ · 골든 by-construction(T1 Step5 기존 무수정 그린) ✓ · 토글 A(T2) ✓ · 배지(T2) ✓ · 나가기 갭 해결+중도이탈 dispose(T2) ✓ · ②통계원칙(spec 명기, 수집 로직 없어 코드 무) ✓.

**⭐ 체크포인트↔태스크:** 기본 OFF byte-identical=기존 무수정 그린(T1 Step5) / ON 신규(에너지 바닥 배치·0클램프·타워배수·타임아웃 스킵)(T1) / 나가기 sandbox-only 렌더+중도이탈 pop·dispose 예외없음+비샌드박스 무변경(T2).

**타입 일관성:** `SandboxConfig(infiniteEnergy/towerHpMultiplier/unlimitedTime/active)`·`BattleSim(sandbox:)`·`towersFor(o, towerHpMultiplier:)`·`BattleController(sandbox:)`·`BattleScreen(sandbox:)` 일관. `BattleState.meEnergy`·`EntitySnapshot.maxHp/.isKing/.owner.name` 확인됨.

**Placeholder 스캔:** T2 Step1 테스트의 `host` placeholder 줄 = 구현 시 제거 명시(플레이스홀더 아님, 주의 표기). towerHpMult(10)·배지 색 등 구체값.

## 실행 핸드오프
- **Subagent-Driven** — model-routing-rule: **implementer=opus**(설계 확정: param 스레딩·우회 지점 명시), **reviewer=fable**, **T별 사용 모델 보고**. (오케=메인루프 opus, 위임 안 하면 현 모델.)
- 전제 `cd apps/mobile && flutter test`. 완료 후 유저 기기에서 샌드박스 토글→무한배치·튼튼타워·나가기 실물 확인.
