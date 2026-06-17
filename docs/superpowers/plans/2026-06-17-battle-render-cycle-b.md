# 전투 사이클 B (렌더 + HUD + 통합) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 사이클 A 순수 시뮬을 소비해 실제 플레이 가능한 전투를 만든다 — Flame 플레이스홀더 렌더, HUD, 홈 "전투 시작" 연동, 결과 화면, `OwnedCard→UnitSpec` 어댑터, `HumanCommander`. (효과는 사이클 C)

**Architecture:** `sim/`은 불변(HumanCommander 순수 추가만). 통합 글루 `BattleController`가 고정 timestep으로 `BattleRunner`를 구동하고 prev/current 스냅샷을 보간(스폰즉시·사망드롭). 렌더는 `BattleViewport`로 논리↔화면 단일 변환. 플레이어 입력은 `HumanCommander`(meCommander)로 주입. 카드 식별은 새 `OwnedCard.id`(name 키잉 폐기).

**Tech Stack:** Flutter, Flame(신규), 순수 Dart 시뮬, `flutter_test`.

설계: `docs/superpowers/specs/2026-06-17-battle-render-cycle-b-design.md`. 사이클 A 설계: `docs/superpowers/specs/2026-06-17-battle-sim-cycle-a-design.md`.

작업 디렉터리: 경로는 `apps/mobile/` 기준. 명령은 `cd apps/mobile` 후. 브랜치: Task 1에서 `feat/battle-render-cycle-b` 생성(현재 main).

---

## File Structure

선행 정리(카드 id):
- Modify `lib/data/models/game_models.dart` — `OwnedCard.id` 추가.
- Modify `lib/data/mock/mock_data.dart` — mockCollection 12장에 고유 id.
- Modify `lib/data/deck_store.dart` — 시드를 id 기반(앞 8장)으로.
- Modify `lib/features/deck/deck_builder_screen.dart` — 식별 키 name→id.
- Modify 테스트 헬퍼: `test/deck_logic_test.dart`, `test/deck_store_test.dart`.

신규(통합/렌더, `lib/features/battle/`):
- `unit_adapter.dart` — OwnedCard→UnitSpec/DeckSpec(seam).
- `ai_preset.dart` — mockCollection 고정 8장 AI 덱.
- `sim/human_commander.dart` — 플레이어 입력 Commander(순수).
- `render/battle_viewport.dart` — 논리↔화면 좌표 단일 소스(순수).
- `battle_controller.dart` — 고정 timestep + 보간 + 입력 라우팅(ChangeNotifier).
- `render/battle_game.dart` — FlameGame(플레이스홀더 렌더).
- `render/battle_hud.dart` — Flutter HUD 오버레이.
- `battle_screen.dart` — GameWidget + HUD/결과 오버레이 호스트.
- Modify `lib/features/home/home_screen.dart` — "전투 시작"→BattleScreen.
- pubspec: `flame`.

테스트: `test/battle/`(어댑터·프리셋·HumanCommander·뷰포트·컨트롤러 단위), `test/battle/battle_hud_test.dart`·`battle_screen_test.dart`(스모크).

---

## Task 1: 브랜치 생성

- [ ] **Step 1**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git checkout -b feat/battle-render-cycle-b
git branch --show-current
```
Expected: `feat/battle-render-cycle-b`

---

## Task 2: 카드 안정 id 도입 + name 키잉 폐기 ([필수1])

`OwnedCard.id` 추가, mockCollection에 고유 id, 덱 스토어/빌더 식별을 id로, 테스트 헬퍼 갱신. **sim 무관.**

**Files:** Modify `lib/data/models/game_models.dart`, `lib/data/mock/mock_data.dart`, `lib/data/deck_store.dart`, `lib/features/deck/deck_builder_screen.dart`, `test/deck_logic_test.dart`, `test/deck_store_test.dart`

- [ ] **Step 1: OwnedCard에 id 추가**

`game_models.dart`의 `class OwnedCard`에서 `final String name;` 위에 `final String id;`를 추가하고, 생성자 `const OwnedCard({...})`의 첫 파라미터로 `required this.id,`를 추가한다. 결과(필드+생성자 머리):
```dart
class OwnedCard {
  final String id;
  final String name;
  final CardElement element;
  final CardRarity rarity;
  final IconData icon;
  final int level;
  final int attack;
  final int health;
  final int speed;
  final int special;
  final String effectName;
  final String effectDesc;
  const OwnedCard({
    required this.id,
    required this.name,
    required this.element,
    required this.rarity,
    required this.icon,
    required this.level,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
    required this.effectName,
    required this.effectDesc,
  });

  /// 레어도에서 파생되는 덱 코스트.
  int get deckCost => deckCostForRarity(rarity);
}
```

- [ ] **Step 2: mockCollection 12장에 고유 id 부여**

`lib/data/mock/mock_data.dart`의 `mockCollection` 리스트에서 각 `OwnedCard(` 리터럴의 **첫 인자로 `id: '...'`를 추가**한다. 순서대로(현재 리스트 순서) 다음 id를 사용:

| 순서 | name | id |
| --- | --- | --- |
| 1 | 낡은 손목시계 | `oc-01` |
| 2 | 머그컵 | `oc-02` |
| 3 | 열쇠 | `oc-03` |
| 4 | 전구 | `oc-04` |
| 5 | 가위 | `oc-05` |
| 6 | 물병 | `oc-06` |
| 7 | 배터리 | `oc-07` |
| 8 | 화분 | `oc-08` |
| 9 | 손거울 | `oc-09` |
| 10 | 방패 장난감 | `oc-10` |
| 11 | 안경 | `oc-11` |
| 12 | 자물쇠 | `oc-12` |

예(첫 항목):
```dart
  OwnedCard(
      id: 'oc-01',
      name: '낡은 손목시계',
      element: CardElement.metal,
      rarity: CardRarity.rare,
      icon: Icons.watch,
      level: 3,
      attack: 28,
      health: 22,
      speed: 34,
      special: 16,
      effectName: '가속',
      effectDesc: '전투 시작 시 속도 +2'),
```
나머지 11장도 동일 패턴으로 `id`만 추가(다른 필드 불변).

- [ ] **Step 3: deck_store 시드를 id 기반(앞 8장)으로**

`lib/data/deck_store.dart`의 `_seedFromMock`를 아래로 교체(앞 8장 = 기존 mockDeck 8장과 동일 구성, mockDeck/이름 의존 제거):
```dart
  // mockCollection 앞 kMaxDeckSize장을 초기 활성 덱으로 시드(id 기반, 안정).
  static List<OwnedCard> _seedFromMock() =>
      mockCollection.take(kMaxDeckSize).toList();
```
(`kMaxDeckSize`는 `game_models.dart`에서 import되어 있음 — deck_store가 이미 import 중.)

- [ ] **Step 4: deck_builder 식별 키 name→id**

`lib/features/deck/deck_builder_screen.dart`:
- 27행 `bool _inDraft(OwnedCard c) => _draft.any((d) => d.name == c.name);` → `=> _draft.any((d) => d.id == c.id);`
- 35행 `_draft.removeWhere((d) => d.name == c.name);` → `_draft.removeWhere((d) => d.id == c.id);`
- `_inDraft` 위의 `// TODO(backend): 이름 키 대신 카드 id로 식별하도록 교체.` 주석을 `// 카드 id로 식별(안정 고유 키).`로 교체.

- [ ] **Step 5: 테스트 헬퍼에 id 추가**

`test/deck_logic_test.dart`의 `_card` 헬퍼 `OwnedCard(`에 `id: name,`를 첫 인자로 추가(테스트에선 name이 유니크하므로 id=name 무방):
```dart
OwnedCard _card(String name, CardRarity rarity) => OwnedCard(
      id: name,
      name: name,
      element: CardElement.metal,
      rarity: rarity,
      icon: Icons.circle,
      level: 1,
      attack: 25,
      health: 25,
      speed: 25,
      special: 25,
      effectName: '없음',
      effectDesc: '특수 효과 없음',
    );
```
`test/deck_store_test.dart`의 인라인 `const card = OwnedCard(`에 `id: '테스트',`를 첫 인자로 추가:
```dart
    const card = OwnedCard(
      id: '테스트',
      name: '테스트',
      element: CardElement.metal,
      rarity: CardRarity.legendary,
      icon: Icons.circle,
      level: 1,
      attack: 25,
      health: 25,
      speed: 25,
      special: 25,
      effectName: '없음',
      effectDesc: '특수 효과 없음',
    );
```

- [ ] **Step 6: 전체 스위트 + 분석**

Run: `cd apps/mobile && flutter analyze lib test && flutter test`
Expected: analyze No issues; **전체 통과**(덱 빌더/스토어 회귀 없음 — 앞 8장 시드가 기존 8장과 동일).

- [ ] **Step 7: 커밋**

```bash
cd apps/mobile
git add lib/data/models/game_models.dart lib/data/mock/mock_data.dart lib/data/deck_store.dart lib/features/deck/deck_builder_screen.dart test/deck_logic_test.dart test/deck_store_test.dart
git commit -m "refactor: OwnedCard 안정 id 도입 + 덱 식별 name→id 마이그레이션"
```

---

## Task 3: Flame 의존성 추가

**Files:** Modify `pubspec.yaml`(+lock)

- [ ] **Step 1: flame 추가**

```bash
cd apps/mobile
flutter pub add flame
```
Expected: pubspec.yaml `dependencies:`에 `flame: ^<latest>` 추가, `flutter pub get` 성공.

- [ ] **Step 2: 분석 + 기존 테스트 영향 없음 확인**

Run: `cd apps/mobile && flutter analyze && flutter test test/widget_test.dart`
Expected: No issues; 기존 스모크 통과.

- [ ] **Step 3: 커밋**

```bash
cd apps/mobile
git add pubspec.yaml pubspec.lock
git commit -m "build: flame 의존성 추가(전투 렌더)"
```

---

## Task 4: 어댑터 (OwnedCard→UnitSpec) — seam

**Files:** Create `lib/features/battle/unit_adapter.dart`, Test `test/battle/unit_adapter_test.dart`

- [ ] **Step 1: 실패 테스트**

`test/battle/unit_adapter_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';

OwnedCard _card({String id = 'oc-01', CardRarity rarity = CardRarity.rare}) =>
    OwnedCard(
      id: id,
      name: '시계',
      element: CardElement.metal,
      rarity: rarity,
      icon: Icons.watch,
      level: 1,
      attack: 28,
      health: 22,
      speed: 34,
      special: 16,
      effectName: '가속',
      effectDesc: 'x',
    );

void main() {
  test('toUnitSpec: cardId=id, cost=deckCost, 스탯·원소 직결, effect none', () {
    final u = toUnitSpec(_card(rarity: CardRarity.epic));
    expect(u.cardId, 'oc-01'); // id (이름 아님)
    expect(u.element, CardElement.metal);
    expect(u.attack, 28);
    expect(u.health, 22);
    expect(u.speed, 34);
    expect(u.special, 16);
    expect(u.cost, deckCostForRarity(CardRarity.epic)); // 3
    expect(u.effect, EffectId.none);
  });
  test('toDeckSpec: 카드 수 보존', () {
    final deck = toDeckSpec([_card(id: 'a'), _card(id: 'b')]);
    expect(deck.cards.length, 2);
    expect(deck.cards.first.cardId, 'a');
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/unit_adapter_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: 구현**

`lib/features/battle/unit_adapter.dart`:
```dart
import '../../data/models/game_models.dart';
import 'sim/unit_spec.dart';

/// OwnedCard → 순수 시뮬 UnitSpec. 사이클 B의 핵심 seam.
/// cost=레어도 파생 deckCost, effect는 사이클 C까지 none.
UnitSpec toUnitSpec(OwnedCard c) => UnitSpec(
      cardId: c.id,
      element: c.element,
      attack: c.attack,
      health: c.health,
      speed: c.speed,
      special: c.special,
      cost: c.deckCost,
    );

DeckSpec toDeckSpec(List<OwnedCard> cards) =>
    DeckSpec([for (final c in cards) toUnitSpec(c)]);
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/unit_adapter_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/unit_adapter.dart test/battle/unit_adapter_test.dart
git commit -m "feat(battle): OwnedCard→UnitSpec 어댑터(seam)"
```

---

## Task 5: AI 프리셋 덱

**Files:** Create `lib/features/battle/ai_preset.dart`, Test `test/battle/ai_preset_test.dart`

- [ ] **Step 1: 실패 테스트**

`test/battle/ai_preset_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/ai_preset.dart';

void main() {
  test('aiPresetDeck: 8장, cardId 유니크', () {
    final deck = aiPresetDeck();
    expect(deck.cards.length, 8);
    final ids = deck.cards.map((c) => c.cardId).toSet();
    expect(ids.length, 8); // 중복 없음
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/ai_preset_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: 구현**

`lib/features/battle/ai_preset.dart`:
```dart
import '../../data/mock/mock_data.dart';
import 'sim/unit_spec.dart';
import 'unit_adapter.dart';

/// 결정적 AI 덱: mockCollection 뒤 8장(플레이어 기본 덱=앞 8장과 다른 구성).
DeckSpec aiPresetDeck() =>
    toDeckSpec(mockCollection.sublist(mockCollection.length - 8));
```
(mockCollection 12장 중 뒤 8장 = 5~12번. 결정적·유니크 id.)

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/ai_preset_test.dart`
Expected: PASS (1 test).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/ai_preset.dart test/battle/ai_preset_test.dart
git commit -m "feat(battle): AI 프리셋 덱(mockCollection 고정 8장)"
```

---

## Task 6: HumanCommander (순수, sim/)

**Files:** Create `lib/features/battle/sim/human_commander.dart`, Test `test/battle/human_commander_test.dart`

- [ ] **Step 1: 실패 테스트**

`test/battle/human_commander_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/human_commander.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';

BattleState _emptyState(int tick) => BattleState(
      tick: tick,
      phase: BattlePhase.playing,
      result: null,
      entities: const [],
      meEnergy: 10,
      aiEnergy: 10,
      meHand: const ['a', 'b', 'c', 'd'],
      aiHand: const ['a', 'b', 'c', 'd'],
      meCrowns: 0,
      aiCrowns: 0,
      timeRemainingTicks: 100,
    );

void main() {
  test('enqueue한 의도를 decide가 비우며 적용 틱으로 스탬프', () {
    final h = HumanCommander();
    h.enqueueDeploy('a', Lane.left, 400);
    final out = h.decide(_emptyState(42), 42);
    expect(out.length, 1);
    final d = out.first as DeployInput;
    expect(d.cardId, 'a');
    expect(d.lane, Lane.left);
    expect(d.depthY, 400);
    expect(d.tick, 42); // 적용 시점 틱 스탬프
    // 큐 비워짐
    expect(h.decide(_emptyState(43), 43), isEmpty);
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/human_commander_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: 구현**

`lib/features/battle/sim/human_commander.dart`:
```dart
import 'battle_field.dart';
import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';

/// 플레이어 입력 Commander. UI가 enqueueDeploy로 의도를 적재하면
/// decide()가 적용 시점 틱으로 스탬프해 비운다. 러너/시뮬 무변경(meCommander 자리).
class HumanCommander extends Commander {
  final List<_DeployIntent> _queued = [];

  void enqueueDeploy(String cardId, Lane lane, double? depthY) =>
      _queued.add(_DeployIntent(cardId, lane, depthY));

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (_queued.isEmpty) return const [];
    final out = <BattleInput>[
      for (final q in _queued)
        DeployInput(cardId: q.cardId, lane: q.lane, depthY: q.depthY, tick: tick)
    ];
    _queued.clear();
    return out;
  }
}

class _DeployIntent {
  final String cardId;
  final Lane lane;
  final double? depthY;
  _DeployIntent(this.cardId, this.lane, this.depthY);
}
```

- [ ] **Step 4: 통과 + 순수성 가드 확인**

Run: `cd apps/mobile && flutter test test/battle/human_commander_test.dart test/battle/sim_purity_test.dart`
Expected: PASS (둘 다) — HumanCommander가 순수(flutter import 없음)라 가드 통과.

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/sim/human_commander.dart test/battle/human_commander_test.dart
git commit -m "feat(battle): HumanCommander(사람도 Commander, 틱 스탬프)"
```

---

## Task 7: BattleViewport (좌표 단일 소스) [보강]

**Files:** Create `lib/features/battle/render/battle_viewport.dart`, Test `test/battle/battle_viewport_test.dart`

- [ ] **Step 1: 실패 테스트**

`test/battle/battle_viewport_test.dart`:
```dart
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/battle_viewport.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';

void main() {
  test('logical→screen→logical 왕복 ≈ 항등', () {
    final vp = BattleViewport(screenSize: const Size(720, 1280));
    const p = Vec2(180, 320);
    final s = vp.logicalToScreen(p);
    final back = vp.screenToLogical(s);
    expect(back.x, closeTo(p.x, 1e-6));
    expect(back.y, closeTo(p.y, 1e-6));
  });
  test('논리 원점/끝 모서리가 화면 안에 매핑', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    final o = vp.logicalToScreen(const Vec2(0, 0));
    final e = vp.logicalToScreen(
        const Vec2(BattleConfig.fieldW, BattleConfig.fieldH));
    expect(o.dx, inInclusiveRange(0, 360));
    expect(e.dx, inInclusiveRange(0, 360));
    expect(e.dy, greaterThan(o.dy));
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_viewport_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: 구현**

`lib/features/battle/render/battle_viewport.dart`:
```dart
import 'dart:ui';

import '../sim/battle_config.dart';
import '../sim/vec2.dart';

/// 논리 필드(fieldW×fieldH) ↔ 화면 좌표 단일 변환. 레터박스(균일 스케일+중앙 오프셋).
/// 렌더는 logicalToScreen, 탭 입력은 screenToLogical을 공유해 불일치 방지.
class BattleViewport {
  final Size screenSize;
  late final double scale;
  late final double offsetX;
  late final double offsetY;

  BattleViewport({required this.screenSize}) {
    final sx = screenSize.width / BattleConfig.fieldW;
    final sy = screenSize.height / BattleConfig.fieldH;
    scale = sx < sy ? sx : sy; // 균일(레터박스)
    offsetX = (screenSize.width - BattleConfig.fieldW * scale) / 2;
    offsetY = (screenSize.height - BattleConfig.fieldH * scale) / 2;
  }

  Offset logicalToScreen(Vec2 p) =>
      Offset(offsetX + p.x * scale, offsetY + p.y * scale);

  Vec2 screenToLogical(Offset s) =>
      Vec2((s.dx - offsetX) / scale, (s.dy - offsetY) / scale);

  double lengthToScreen(double logical) => logical * scale;
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_viewport_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/render/battle_viewport.dart test/battle/battle_viewport_test.dart
git commit -m "feat(battle): BattleViewport 좌표 단일 변환"
```

---

## Task 8: BattleController (고정 timestep + 보간 + 입력)

**Files:** Create `lib/features/battle/battle_controller.dart`, Test `test/battle/battle_controller_test.dart`

설계 §8: `advance(dt)`가 누산해 `runner.step()`을 30Hz로 호출, prev/current 스냅샷 보간(스폰=current 즉시, 사망=드롭 [필수3]). `enqueueDeploy`는 HumanCommander로 위임.

- [ ] **Step 1: 실패 테스트**

`test/battle/battle_controller_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/ai_preset.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/data/mock/mock_data.dart';

BattleController _ctrl() => BattleController(
      playerDeck: toDeckSpec(mockCollection.take(8).toList()),
      aiDeck: aiPresetDeck(),
      seed: 1,
    );

void main() {
  test('advance(0.1s)면 30Hz로 3틱 진행', () {
    final c = _ctrl();
    c.advance(0.1); // 0.1 * 30 = 3틱
    expect(c.state.tick, 3);
  });

  test('alpha는 [0,1) 보간 계수', () {
    final c = _ctrl();
    c.advance(1 / 30 / 2); // 반 틱
    expect(c.state.tick, 0);
    expect(c.alpha, closeTo(0.5, 1e-6));
  });

  test('enqueueDeploy → 다음 advance에서 유닛 스폰', () {
    final c = _ctrl();
    final cardId = c.state.meHand.first;
    c.enqueueDeploy(cardId, Lane.center, null);
    c.advance(1 / 30); // 1틱
    expect(
        c.state.entities.any((e) => !e.isStructure && e.owner == Owner.me),
        isTrue);
  });

  test('renderEntities: 스폰=current 즉시 표시, 보간 위치 제공', () {
    final c = _ctrl();
    c.enqueueDeploy(c.state.meHand.first, Lane.center, null);
    c.advance(1 / 30);
    // 막 스폰된 유닛이 렌더 목록에 있고(드롭 아님)
    final r = c.renderEntities();
    expect(r.any((e) => !e.isStructure && e.owner == Owner.me), isTrue);
  });

  test('사망 엔티티는 renderEntities에서 드롭', () {
    // 직접 검증은 통합 시 어려우므로, 보간 헬퍼 단위로 검증
    final spawnedOnly = interpolateEntities(
      prev: const [],
      current: [
        RenderSnapshotStub(id: 1, x: 10, y: 20),
      ],
      alpha: 0.5,
    );
    expect(spawnedOnly.length, 1);
    expect(spawnedOnly.first.x, 10); // 스폰=current 즉시(보간 안 함)

    final diedDropped = interpolateEntities(
      prev: [RenderSnapshotStub(id: 1, x: 10, y: 20)],
      current: const [],
      alpha: 0.5,
    );
    expect(diedDropped, isEmpty); // 사망=드롭
  });
}
```

> 위 테스트는 `interpolateEntities`(순수 보간 함수)와 `RenderSnapshotStub`(테스트용 최소 위치 보유 객체)을 전제한다. 구현에서 보간을 **순수 함수로 분리**해 테스트 가능하게 한다(아래).

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_controller_test.dart`
Expected: FAIL — 파일 없음.

- [ ] **Step 3: 구현**

`lib/features/battle/battle_controller.dart` (이 블록 전체를 그대로 작성):
```dart
import 'package:flutter/foundation.dart';

import 'sim/ai_commander.dart';
import 'sim/battle_field.dart';
import 'sim/battle_sim.dart';
import 'sim/battle_state.dart';
import 'sim/battle_runner.dart';
import 'sim/human_commander.dart';
import 'sim/unit_spec.dart';

class RenderSnapshotStub {
  final int id;
  final double x;
  final double y;
  const RenderSnapshotStub({required this.id, required this.x, required this.y});
}

List<RenderSnapshotStub> interpolateEntities({
  required List<RenderSnapshotStub> prev,
  required List<RenderSnapshotStub> current,
  required double alpha,
}) {
  final prevById = {for (final e in prev) e.id: e};
  return [
    for (final c in current)
      if (prevById[c.id] == null)
        c
      else
        RenderSnapshotStub(
          id: c.id,
          x: prevById[c.id]!.x + (c.x - prevById[c.id]!.x) * alpha,
          y: prevById[c.id]!.y + (c.y - prevById[c.id]!.y) * alpha,
        ),
  ];
}

class BattleController extends ChangeNotifier {
  static const double _tickDuration = 1 / 30;
  static const int _maxStepsPerFrame = 5;

  final BattleSim sim;
  final HumanCommander human;
  late final BattleRunner _runner;

  double _acc = 0;
  late BattleState _prev;
  late BattleState _current;

  BattleController({
    required DeckSpec playerDeck,
    required DeckSpec aiDeck,
    required int seed,
  })  : sim = BattleSim(meDeck: playerDeck, aiDeck: aiDeck, seed: seed),
        human = HumanCommander() {
    _runner = BattleRunner(
      sim: sim,
      meCommander: human,
      aiCommander: AiCommander(Owner.ai, seed: seed + 1),
    );
    _prev = sim.state;
    _current = sim.state;
  }

  BattleState get state => _current;
  double get alpha => (_acc / _tickDuration).clamp(0, 1);
  BattleResult? get result => _current.result;

  void enqueueDeploy(String cardId, Lane lane, double? depthY) =>
      human.enqueueDeploy(cardId, lane, depthY);

  void advance(double dt) {
    if (_current.result != null) return;
    _acc += dt;
    var steps = 0;
    while (_acc >= _tickDuration &&
        sim.result == null &&
        steps < _maxStepsPerFrame) {
      _prev = sim.state;
      _runner.step();
      _current = sim.state;
      _acc -= _tickDuration;
      steps++;
    }
    notifyListeners();
  }

  List<RenderSnapshotStub> renderEntities() => interpolateEntities(
        prev: [
          for (final e in _prev.entities)
            RenderSnapshotStub(id: e.id, x: e.pos.x, y: e.pos.y)
        ],
        current: [
          for (final e in _current.entities)
            RenderSnapshotStub(id: e.id, x: e.pos.x, y: e.pos.y)
        ],
        alpha: alpha,
      );
}
```
렌더(Task 9)는 `controller.state.entities`(원소·cardId 등 메타) + `controller.renderEntities()`(보간 위치)를 id로 결합해 그린다. `sim`/`human`은 public(러너가 동일 sim 공유, 테스트 접근).

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_controller_test.dart`
Expected: PASS (5 tests).

- [ ] **Step 5: 분석 + 커밋**

```bash
cd apps/mobile
flutter analyze lib/features/battle/battle_controller.dart
git add lib/features/battle/battle_controller.dart test/battle/battle_controller_test.dart
git commit -m "feat(battle): BattleController(고정 timestep+보간+입력 라우팅)"
```

---

## Task 9: Flame 렌더 (플레이스홀더)

**Files:** Create `lib/features/battle/render/battle_game.dart`

렌더 계층은 flutter/flame import 허용(sim 아님). 보간 위치(`controller.renderEntities()`)와 메타(`controller.state.entities`)를 결합해 그린다.

- [ ] **Step 1: 구현**

`lib/features/battle/render/battle_game.dart`:
```dart
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../../data/models/game_models.dart';
import '../battle_controller.dart';
import '../sim/battle_field.dart';
import '../sim/battle_config.dart';
import '../sim/vec2.dart';
import 'battle_viewport.dart';

/// 플레이스홀더 전투 렌더. 색 도형 + 카드 아이콘 + HP 바.
class BattleGame extends FlameGame {
  final BattleController controller;
  final Map<String, OwnedCard> cardLookup; // cardId → 아이콘/원소

  BattleGame({required this.controller, required this.cardLookup});

  @override
  void update(double dt) {
    super.update(dt);
    controller.advance(dt);
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    final vp = BattleViewport(screenSize: Size(size.x, size.y));
    _drawField(canvas, vp);
    _drawEntities(canvas, vp);
  }

  void _drawField(Canvas canvas, BattleViewport vp) {
    // 배경
    canvas.drawRect(
        Rect.fromLTWH(0, 0, size.x, size.y), Paint()..color = const Color(0xFF13151C));
    // 강
    final riverTop = vp.logicalToScreen(const Vec2(0, BattleConfig.riverY - 12));
    final riverBot = vp.logicalToScreen(Vec2(BattleConfig.fieldW, BattleConfig.riverY + 12));
    canvas.drawRect(
        Rect.fromLTRB(riverTop.dx, riverTop.dy, riverBot.dx, riverBot.dy),
        Paint()..color = const Color(0x553A6EA5));
    // 레인 중앙선
    final linePaint = Paint()
      ..color = Colors.white.withValues(alpha: 0.06)
      ..strokeWidth = 1;
    for (final x in BattleConfig.laneX) {
      final a = vp.logicalToScreen(Vec2(x, 0));
      final b = vp.logicalToScreen(Vec2(x, BattleConfig.fieldH));
      canvas.drawLine(a, b, linePaint);
    }
  }

  void _drawEntities(Canvas canvas, BattleViewport vp) {
    final positions = {for (final r in controller.renderEntities()) r.id: r};
    for (final e in controller.state.entities) {
      final p = positions[e.id];
      if (p == null) continue; // 사망 등으로 드롭
      final center = vp.logicalToScreen(Vec2(p.x, p.y));
      final color = colorForElement(e.element);
      final r = vp.lengthToScreen(e.isStructure ? 26 : 14);

      // 본체
      if (e.isStructure) {
        canvas.drawRect(
            Rect.fromCenter(center: center, width: r * 2, height: r * 2),
            Paint()..color = color.withValues(alpha: 0.85));
      } else {
        canvas.drawCircle(center, r, Paint()..color = color.withValues(alpha: 0.9));
      }
      // 소유자 링(me=골드, ai=빨강)
      canvas.drawCircle(
          center,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = e.owner == Owner.me
                ? const Color(0xFFEF9F27)
                : const Color(0xFFD85A30));
      // 아이콘
      final card = cardLookup[e.cardId];
      final icon = card?.icon ?? (e.isKing ? Icons.castle : Icons.shield);
      _drawIcon(canvas, icon, center, r, Colors.white);
      // HP 바
      final hpFrac = (e.maxHp <= 0 ? 0.0 : (e.hp / e.maxHp)).clamp(0.0, 1.0);
      final barW = r * 2;
      final barTop = center.dy - r - 6;
      canvas.drawRect(
          Rect.fromLTWH(center.dx - r, barTop, barW, 3),
          Paint()..color = Colors.black54);
      canvas.drawRect(
          Rect.fromLTWH(center.dx - r, barTop, barW * hpFrac, 3),
          Paint()..color = const Color(0xFF1D9E75));
    }
  }

  void _drawIcon(Canvas canvas, IconData icon, Offset center, double size, Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size * 1.1,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }
}
```

- [ ] **Step 2: 분석(컴파일) 확인**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart`
Expected: No issues. (Flame 버전에 따라 `size` 타입이 `Vector2`임 — `size.x/size.y` 사용. 만약 API 차이로 에러가 나면 최소 수정하되 동작 의미는 유지.)

- [ ] **Step 3: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/render/battle_game.dart
git commit -m "feat(battle): Flame 플레이스홀더 렌더(필드·엔티티·아이콘·HP)"
```

---

## Task 10: HUD 오버레이 + 배치 입력

**Files:** Create `lib/features/battle/render/battle_hud.dart`, Test `test/battle/battle_hud_test.dart`

- [ ] **Step 1: 구현**

`lib/features/battle/render/battle_hud.dart`:
```dart
import 'package:flutter/material.dart';

import '../../../core/theme/app_theme.dart';
import '../../../data/models/game_models.dart';
import '../battle_controller.dart';
import '../sim/battle_config.dart';
import '../sim/battle_field.dart';

/// 전투 HUD(Flutter 오버레이). 에너지·핸드·타워HP·타이머·크라운.
/// 카드 탭으로 selectedCardId 갱신(상위가 보유). 감당 불가 카드 회색.
class BattleHud extends StatelessWidget {
  final BattleController controller;
  final Map<String, OwnedCard> cardLookup;
  final String? selectedCardId;
  final void Function(String cardId) onSelectCard;

  const BattleHud({
    super.key,
    required this.controller,
    required this.cardLookup,
    required this.selectedCardId,
    required this.onSelectCard,
  });

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final s = controller.state;
        final seconds = (s.timeRemainingTicks / BattleConfig.tickRate).ceil();
        return Column(
          children: [
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text('👑 ${s.aiCrowns}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('$seconds s',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                    Text('👑 ${s.meCrowns}',
                        style: const TextStyle(fontWeight: FontWeight.w700)),
                  ],
                ),
              ),
            ),
            const Spacer(),
            _EnergyBar(energy: s.meEnergy),
            _Hand(
              hand: s.meHand,
              energy: s.meEnergy,
              cardLookup: cardLookup,
              selectedCardId: selectedCardId,
              onSelectCard: onSelectCard,
            ),
          ],
        );
      },
    );
  }
}

class _EnergyBar extends StatelessWidget {
  final double energy;
  const _EnergyBar({required this.energy});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 4),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(4),
        child: LinearProgressIndicator(
          value: (energy / BattleConfig.energyMax).clamp(0.0, 1.0),
          minHeight: 10,
          backgroundColor: Colors.white.withValues(alpha: 0.1),
          valueColor: const AlwaysStoppedAnimation(AppColors.speed),
        ),
      ),
    );
  }
}

class _Hand extends StatelessWidget {
  final List<String> hand;
  final double energy;
  final Map<String, OwnedCard> cardLookup;
  final String? selectedCardId;
  final void Function(String cardId) onSelectCard;

  const _Hand({
    required this.hand,
    required this.energy,
    required this.cardLookup,
    required this.selectedCardId,
    required this.onSelectCard,
  });

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 6, 8, 8),
        child: Row(
          children: [
            for (final cardId in hand)
              Expanded(child: _buildCard(context, cardId)),
          ],
        ),
      ),
    );
  }

  Widget _buildCard(BuildContext context, String cardId) {
    final card = cardLookup[cardId];
    final cost = card?.deckCost ?? 0;
    final affordable = energy >= cost;
    final selected = cardId == selectedCardId;
    return Opacity(
      opacity: affordable ? 1.0 : 0.4, // 감당 불가 회색
      child: GestureDetector(
        onTap: affordable ? () => onSelectCard(cardId) : null,
        child: Container(
          margin: const EdgeInsets.symmetric(horizontal: 4),
          height: 76,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(10),
            border: Border.all(
                color: selected ? AppColors.gold : Colors.white.withValues(alpha: 0.1),
                width: selected ? 2 : 1),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(card?.icon ?? Icons.help_outline,
                  color: card == null
                      ? Colors.white
                      : colorForElement(card.element)),
              const SizedBox(height: 4),
              Text('$cost',
                  style: const TextStyle(
                      fontWeight: FontWeight.w700, fontSize: 12)),
            ],
          ),
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: 스모크 위젯 테스트**

`test/battle/battle_hud_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/render/battle_hud.dart';
import 'package:snapforge/features/battle/ai_preset.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';
import 'package:snapforge/data/mock/mock_data.dart';

void main() {
  testWidgets('HUD가 핸드 4장과 타이머를 렌더', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    final cardLookup = {for (final c in mockCollection) c.id: c};
    final controller = BattleController(
      playerDeck: toDeckSpec(mockCollection.take(8).toList()),
      aiDeck: aiPresetDeck(),
      seed: 1,
    );
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BattleHud(
          controller: controller,
          cardLookup: cardLookup,
          selectedCardId: null,
          onSelectCard: (_) {},
        ),
      ),
    ));
    await tester.pump();
    // 핸드 4장의 코스트 텍스트(숫자)와 타이머 's' 표기 존재
    expect(find.textContaining('s'), findsWidgets);
    expect(find.byType(GestureDetector), findsNWidgets(4)); // 핸드 4장
  });
}
```

- [ ] **Step 3: 통과 + 분석**

Run: `cd apps/mobile && flutter test test/battle/battle_hud_test.dart && flutter analyze lib/features/battle/render/battle_hud.dart`
Expected: PASS (1 test); analyze No issues. (핸드 4장이 모두 affordable이면 GestureDetector 4개 — 시작 에너지 5라 cost≤4 카드는 모두 탭 가능. 만약 4개가 아니면 affordable 가드로 일부 비활성일 수 있으니 `findsWidgets`로 완화해도 됨.)

- [ ] **Step 4: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/render/battle_hud.dart test/battle/battle_hud_test.dart
git commit -m "feat(battle): HUD 오버레이(에너지·핸드·타이머·크라운, 감당불가 회색)"
```

---

## Task 11: BattleScreen (GameWidget + 오버레이 + 결과)

**Files:** Create `lib/features/battle/battle_screen.dart`, Test `test/battle/battle_screen_test.dart`

- [ ] **Step 1: 구현**

`lib/features/battle/battle_screen.dart`:
```dart
import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/models/game_models.dart';
import 'ai_preset.dart';
import 'battle_controller.dart';
import 'render/battle_game.dart';
import 'render/battle_hud.dart';
import 'render/battle_viewport.dart';
import 'sim/battle_field.dart';
import 'sim/battle_state.dart';
import 'sim/vec2.dart';
import 'unit_adapter.dart';

/// 전투 화면: Flame 게임 + HUD/결과 오버레이 호스트.
class BattleScreen extends StatefulWidget {
  final List<OwnedCard> playerDeck; // DeckStore 활성 덱
  final int seed;
  const BattleScreen({super.key, required this.playerDeck, required this.seed});

  @override
  State<BattleScreen> createState() => _BattleScreenState();
}

class _BattleScreenState extends State<BattleScreen> {
  late final BattleController controller;
  late final Map<String, OwnedCard> cardLookup;
  late final BattleGame game;
  String? _selectedCardId;

  @override
  void initState() {
    super.initState();
    // 렌더 아이콘 맵: 플레이어 덱 + AI 프리셋 출처(mockCollection 전체로 충분).
    cardLookup = {for (final c in mockCollection) c.id: c};
    controller = BattleController(
      playerDeck: toDeckSpec(widget.playerDeck),
      aiDeck: aiPresetDeck(),
      seed: widget.seed,
    );
    game = BattleGame(controller: controller, cardLookup: cardLookup);
  }

  @override
  void dispose() {
    controller.dispose();
    super.dispose();
  }

  void _onFieldTapUp(TapUpDetails d) {
    final cardId = _selectedCardId;
    if (cardId == null) return;
    final size = context.size;
    if (size == null) return;
    final vp = BattleViewport(screenSize: size);
    final logical = vp.screenToLogical(d.localPosition);
    // me 배치구역(강 이남)만
    if (!BattleField.inDeployZone(Owner.me, logical)) return;
    final lane = _laneForX(logical.x);
    controller.enqueueDeploy(cardId, lane, logical.y);
    setState(() => _selectedCardId = null);
  }

  Lane _laneForX(double x) {
    // 가장 가까운 레인 center-x
    var best = Lane.left;
    var bestD = double.infinity;
    for (final lane in Lane.values) {
      final d = (BattleField.laneCenterX(lane) - x).abs();
      if (d < bestD) {
        bestD = d;
        best = lane;
      }
    }
    return best;
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.bg,
      body: Stack(
        children: [
          GestureDetector(
            onTapUp: _onFieldTapUp,
            child: GameWidget(game: game),
          ),
          BattleHud(
            controller: controller,
            cardLookup: cardLookup,
            selectedCardId: _selectedCardId,
            onSelectCard: (id) => setState(() => _selectedCardId = id),
          ),
          _ResultOverlay(controller: controller),
        ],
      ),
    );
  }
}

class _ResultOverlay extends StatelessWidget {
  final BattleController controller;
  const _ResultOverlay({required this.controller});

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: controller,
      builder: (context, _) {
        final r = controller.result;
        if (r == null) return const SizedBox.shrink();
        final label = switch (r.winner) {
          BattleWinner.me => '승리!',
          BattleWinner.ai => '패배',
          BattleWinner.draw => '무승부',
        };
        return Container(
          color: Colors.black.withValues(alpha: 0.6),
          alignment: Alignment.center,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(label,
                  style: const TextStyle(
                      fontSize: 32, fontWeight: FontWeight.w800)),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.of(context).pop(),
                child: const Text('홈으로'),
              ),
            ],
          ),
        );
      },
    );
  }
}
```

- [ ] **Step 2: 스모크 테스트**

`test/battle/battle_screen_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_screen.dart';
import 'package:snapforge/data/mock/mock_data.dart';

void main() {
  testWidgets('BattleScreen이 빌드되고 HUD/게임 위젯이 뜬다', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(MaterialApp(
      home: BattleScreen(
        playerDeck: mockCollection.take(8).toList(),
        seed: 1,
      ),
    ));
    await tester.pump(); // 한 프레임(게임 로드)
    expect(find.byType(BattleScreen), findsOneWidget);
    // HUD 핸드 카드가 존재(타이머 텍스트)
    expect(find.textContaining('s'), findsWidgets);
  });
}
```

- [ ] **Step 3: 통과 + 분석**

Run: `cd apps/mobile && flutter test test/battle/battle_screen_test.dart && flutter analyze lib/features/battle/battle_screen.dart`
Expected: PASS; analyze No issues.
만약 `GameWidget`이 위젯 테스트에서 로드 타이밍 이슈로 실패하면, `await tester.pump(const Duration(milliseconds: 16))`를 한 번 더 추가한다(렌더 자체 검증이 목적이 아니라 빌드 스모크이므로 BattleScreen 존재 확인까지가 핵심). 그래도 불안정하면 게임 위젯 부분을 제외하고 HUD 단독 위젯으로 스모크 범위를 좁히되, BattleScreen 빌드 자체는 검증 유지.

- [ ] **Step 4: 커밋**

```bash
cd apps/mobile
git add lib/features/battle/battle_screen.dart test/battle/battle_screen_test.dart
git commit -m "feat(battle): BattleScreen(GameWidget+HUD+결과 오버레이, 탭 배치)"
```

---

## Task 12: 홈 "전투 시작" 연동

**Files:** Modify `lib/features/home/home_screen.dart`

- [ ] **Step 1: import + 시드 카운터 추가**

`home_screen.dart` 상단 import 블록에 추가:
```dart
import '../battle/battle_screen.dart';
```
(이미 `deck_store.dart` import 되어 있음 — `deckStore.activeDeck` 사용.)

- [ ] **Step 2: "전투 시작" onPressed 구현**

`home_screen.dart`의 `FilledButton.icon(onPressed: () {},` (line 36 부근)을 아래로 교체:
```dart
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => BattleScreen(
                        playerDeck: deckStore.activeDeck,
                        seed: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
                      ),
                    ),
                  );
                },
```
(매치마다 새 시드 — [보강]. `deckStore.activeDeck`는 현재 항상 8장.)

- [ ] **Step 3: 분석 + 기존 스모크 통과**

Run: `cd apps/mobile && flutter analyze lib/features/home/home_screen.dart && flutter test test/widget_test.dart`
Expected: No issues; 홈 스모크 통과(전투 버튼은 탭 안 함).

- [ ] **Step 4: 커밋**

```bash
cd apps/mobile
git add lib/features/home/home_screen.dart
git commit -m "feat(battle): 홈 전투 시작 → BattleScreen(활성 덱+새 시드)"
```

---

## Task 13: 전체 검증 + 수동 플레이 + CLAUDE.md

**Files:** Modify `CLAUDE.md`

- [ ] **Step 1: 전체 테스트 + 분석**

Run: `cd apps/mobile && flutter test && flutter analyze lib/features/battle lib/data`
Expected: All pass; battle/data analyze No issues. (sim 순수성 가드 포함 전부 통과.)

- [ ] **Step 2: 수동 플레이 검증(시뮬레이터, 카메라 미사용 — 원칙 6)**

Run: `cd apps/mobile && flutter run` (시뮬레이터). 확인:
- 홈 "전투 시작" → 전투 화면. 필드/타워/에너지/핸드/타이머 보임.
- 핸드 카드 탭 → 선택 하이라이트, 감당 불가 카드 회색.
- 내 절반 탭 → 유닛 스폰·전진, AI도 배치.
- 유닛 교전·타워 피해·크라운·킹 파괴/타이머 → 결과 오버레이 → "홈으로".
- **원칙 5 — 킹 수렴 후반 난투 체감**: 사이드 유닛이 사이드 타워 파괴 후 중앙 킹으로 자연히 몰리는지 관찰. 어색하면 메모로 남길 것(sim 변경은 범위 밖, 후속 판단).
- **원칙 6 — config 손맛**: 에너지 페이싱/매치 길이/스탯 계수가 답답하거나 과격하면 `battle_config.dart` 시작값 후보를 메모(이번 범위에서 대규모 튜닝 X).

핫리로드(`r`)로 반복 확인. (자동 테스트 불가한 렌더/플레이감은 이 단계가 검증.)

- [ ] **Step 3: CLAUDE.md 갱신**

`CLAUDE.md` Flutter 섹션·"다음 작업" 갱신:
- battle 항목에 추가: `features/battle/ — render/(Flame 플레이스홀더 게임·HUD·뷰포트), battle_controller(고정 timestep+보간), battle_screen(GameWidget+HUD+결과), unit_adapter(OwnedCard→UnitSpec seam), ai_preset, sim/human_commander. 홈 "전투 시작"→플레이 가능.`
- 카드 id 메모: `OwnedCard.id 도입(안정 고유), 덱 식별 name→id 마이그레이션 완료. 어댑터 cardId=OwnedCard.id.`
- "다음 작업" 1번을 **사이클 C(효과 ability)**로: `보호막·회복·가속·폭발 → 충전/반사/봉인/간파. EffectId 확장 + sim 효과 트리거(특수 비례). 사이클 A 설계 §효과 참조.`
- 미구현에서 "전투 렌더/화면(사이클 B)" 제거.

- [ ] **Step 4: 커밋**

```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md
git commit -m "docs: 전투 사이클 B(렌더+통합) 완료 반영 (CLAUDE.md)"
```

---

## Self-Review 메모

- **스펙 커버리지**: 카드 id 선행 정리 §2→Task 2 / 엔티티 cardId §3→기존 노출(확인, BattleState 무변경) / 어댑터 §4→Task 4 / AI 프리셋 §5→Task 5 / HumanCommander §6→Task 6 / 뷰포트 §7→Task 7 / 컨트롤러+보간(스폰즉시·사망드롭) §8→Task 8 / Flame 렌더 §9→Task 9 / HUD+배치 §10→Task 10 / 화면+결과+홈 §11→Task 11·12 / 테스트·수동검증 §12→Task 4–13.
- **[필수] 반영**: 1(id, Task 2) · 2(EntitySnapshot cardId 기존, Task 9가 cardId로 아이콘) · 3(스폰즉시/사망드롭 interpolateEntities + Task 8 테스트).
- **[보강] 반영**: 좌표 단일소스(Task 7) · 감당불가 회색+구역 안내(Task 10·11) · 매치마다 새 시드(Task 12) · 사람 DeployInput tick 스탬프(Task 6).
- **원칙 1**: sim/ 변경 없음(HumanCommander만 순수 추가, 순수성 가드 Task 6·13 통과). BattleState 무변경.
- **플레이스홀더 스캔**: 모든 코드 블록이 단일 실제 구현(초안/군더더기 없음). Flame/HUD/화면은 analyze+스모크+수동 검증.
- **타입 일관성**: `toUnitSpec/toDeckSpec`(adapter) · `aiPresetDeck`(preset) · `HumanCommander.enqueueDeploy/decide`(sim) · `BattleViewport.logicalToScreen/screenToLogical/lengthToScreen` · `BattleController(playerDeck,aiDeck,seed)`·`advance`·`alpha`·`state`·`result`·`enqueueDeploy`·`renderEntities`·`interpolateEntities`/`RenderSnapshotStub` · `BattleGame(controller,cardLookup)` · `BattleHud(controller,cardLookup,selectedCardId,onSelectCard)` · `BattleScreen(playerDeck,seed)` — 정의처와 사용처 일치.
- **범위**: 사이클 B만. 효과(C)·juice·네트워킹 제외. 킹 존 타깃 완화는 수동 검증 후 sim 후속.
