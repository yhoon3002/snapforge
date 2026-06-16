# 덱 빌더 (Deck Builder) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 컬렉션 보유 카드 중 정확히 8장을 덱 예산 상한 20 이내로 골라 단일 활성 덱을 구성·저장하는 Flutter 화면을 만든다.

**Architecture:** 순수 로직(코스트·예산·저장조건)을 위젯과 분리해 단위 테스트하고, 활성 덱 상태는 데이터 심을 보존하는 인메모리 `DeckStore`(`ChangeNotifier`)에 둔다. UI는 `mockCollection`과 `deckStore`만 읽어 추후 리포지토리로 구현만 교체한다.

**Tech Stack:** Flutter (Dart, Material 3 다크), `ChangeNotifier`/`ListenableBuilder`, `flutter_test`.

설계 문서: `docs/superpowers/specs/2026-06-16-deck-builder-design.md`

작업 디렉터리: 모든 경로는 `apps/mobile/` 기준. 명령은 `cd apps/mobile` 후 실행.

---

## File Structure

- **Create** `apps/mobile/lib/data/deck_store.dart` — 활성 덱 인메모리 상태(심). mockDeck로 시드, `save()`/`budgetUsed`/`activeDeck`.
- **Create** `apps/mobile/lib/features/deck/deck_logic.dart` — 순수 함수(예산 합계, 저장 가능 조건, 사유, 예산 초과 판정).
- **Create** `apps/mobile/lib/features/deck/deck_builder_screen.dart` — 덱 빌더 화면(헤더/선택 슬롯/컬렉션 피커/저장).
- **Create** `apps/mobile/test/deck_logic_test.dart` — 순수 로직 단위 테스트.
- **Modify** `apps/mobile/lib/data/models/game_models.dart` — `deckCostForRarity`, `OwnedCard.deckCost`, `kMaxDeckSize`, `kDeckBudgetMax`.
- **Modify** `apps/mobile/lib/shared/card_widgets.dart` — `CostBadge` 공용 위젯.
- **Modify** `apps/mobile/lib/features/home/home_screen.dart` — 덱 미리보기 탭 → 빌더 진입, `deckStore` 구독해 실시간 갱신.
- **Modify** `apps/mobile/test/widget_test.dart` — 깨진 보일러플레이트(`MyApp`) 교체로 `flutter test` 복구.

---

## Task 1: 테스트 하네스 복구

기존 `test/widget_test.dart`가 더 이상 존재하지 않는 `MyApp`을 참조해 `flutter test`가 컴파일 실패한다. 실제 앱 위젯 `SnapforgeApp`으로 교체해 스위트를 초록으로 만든다.

**Files:**
- Modify: `apps/mobile/test/widget_test.dart` (전체 교체)

- [ ] **Step 1: 깨진 스모크 테스트를 실제 앱 기준으로 교체**

`apps/mobile/test/widget_test.dart` 전체를 아래로 교체:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:snapforge/app.dart';

void main() {
  testWidgets('앱이 홈 셸과 하단 탭으로 뜬다', (WidgetTester tester) async {
    await tester.pumpWidget(const SnapforgeApp());
    await tester.pump();

    // 하단 네비게이션 탭 라벨이 보인다.
    expect(find.text('홈'), findsOneWidget);
    expect(find.text('컬렉션'), findsOneWidget);
    expect(find.text('촬영'), findsOneWidget);
  });
}
```

- [ ] **Step 2: 테스트 실행하여 통과 확인**

Run: `cd apps/mobile && flutter test test/widget_test.dart`
Expected: PASS (1 test). (만약 `camera` 플러그인 채널 경고가 떠도 테스트 자체는 통과해야 함)

- [ ] **Step 3: 커밋**

```bash
cd apps/mobile
git add test/widget_test.dart
git commit -m "test: 깨진 위젯 스모크 테스트를 SnapforgeApp 기준으로 복구"
```

---

## Task 2: 덱 코스트 모델 + 상수

레어도에서 덱 코스트를 파생하는 순수 함수와 상수를 추가한다.

**Files:**
- Modify: `apps/mobile/lib/data/models/game_models.dart`
- Test: `apps/mobile/test/deck_logic_test.dart` (신규)

- [ ] **Step 1: 실패하는 테스트 작성**

`apps/mobile/test/deck_logic_test.dart` 생성:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  group('deckCostForRarity', () {
    test('레어도별 코스트는 1/2/3/4', () {
      expect(deckCostForRarity(CardRarity.common), 1);
      expect(deckCostForRarity(CardRarity.rare), 2);
      expect(deckCostForRarity(CardRarity.epic), 3);
      expect(deckCostForRarity(CardRarity.legendary), 4);
    });
  });

  group('상수', () {
    test('덱 크기 8, 예산 상한 20', () {
      expect(kMaxDeckSize, 8);
      expect(kDeckBudgetMax, 20);
    });
  });
}
```

- [ ] **Step 2: 테스트 실행하여 실패 확인**

Run: `cd apps/mobile && flutter test test/deck_logic_test.dart`
Expected: FAIL — `deckCostForRarity`, `kMaxDeckSize`, `kDeckBudgetMax` 정의 안 됨(컴파일 에러).

- [ ] **Step 3: 모델에 상수·함수·게터 추가**

`apps/mobile/lib/data/models/game_models.dart`의 `enum CardRarity { ... }` 블록 바로 아래(예: `labelForRarity` 위)에 추가:

```dart
/// 덱 코스트 = 효과 등급(레어도)에서 파생. 백엔드 룰북과 동일 규칙.
int deckCostForRarity(CardRarity r) {
  switch (r) {
    case CardRarity.common:
      return 1;
    case CardRarity.rare:
      return 2;
    case CardRarity.epic:
      return 3;
    case CardRarity.legendary:
      return 4;
  }
}
```

같은 파일 최상단(첫 `enum` 위)에 상수 추가:

```dart
/// 전투 덱은 8장 고정. 백엔드 MAX_DECK_SIZE=8 미러.
const int kMaxDeckSize = 8;

/// 덱 예산 상한.
const int kDeckBudgetMax = 20;
```

`class OwnedCard`의 마지막 생성자 닫는 `);` 뒤(클래스 닫는 `}` 직전)에 계산 게터 추가:

```dart

  /// 레어도에서 파생되는 덱 코스트.
  int get deckCost => deckCostForRarity(rarity);
```

- [ ] **Step 4: 테스트 실행하여 통과 확인**

Run: `cd apps/mobile && flutter test test/deck_logic_test.dart`
Expected: PASS (2 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/data/models/game_models.dart test/deck_logic_test.dart
git commit -m "feat: 덱 코스트(레어도 파생)·덱 상수 추가"
```

---

## Task 3: 덱 빌더 순수 로직

예산 합계·저장 가능 조건·사유·예산 초과 판정 함수를 위젯과 분리해 작성한다.

**Files:**
- Create: `apps/mobile/lib/features/deck/deck_logic.dart`
- Test: `apps/mobile/test/deck_logic_test.dart` (확장)

- [ ] **Step 1: 실패하는 테스트 추가**

`apps/mobile/test/deck_logic_test.dart`의 import에 추가:

```dart
import 'package:snapforge/features/deck/deck_logic.dart';
```

그리고 `void main() { ... }` 안에 group 추가(파일 헬퍼 포함). 아래 헬퍼를 `void main()` 위에 둔다:

```dart
OwnedCard _card(String name, CardRarity rarity) => OwnedCard(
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

List<OwnedCard> _deckOf(List<CardRarity> rarities) => [
      for (var i = 0; i < rarities.length; i++) _card('c$i', rarities[i]),
    ];
```

`_card`가 `Icons`를 쓰므로 import에 `package:flutter/material.dart`도 추가한다.

`void main()` 안에 추가:

```dart
  group('deckBudget', () {
    test('코스트 합계', () {
      // common(1)*6 + epic(3) + rare(2) = 11
      final deck = _deckOf([
        CardRarity.common, CardRarity.common, CardRarity.common,
        CardRarity.common, CardRarity.common, CardRarity.common,
        CardRarity.epic, CardRarity.rare,
      ]);
      expect(deckBudget(deck), 11);
    });
  });

  group('canSaveDeck / deckSaveBlockReason', () {
    test('7장이면 저장 불가 + 사유', () {
      final deck = _deckOf(List.filled(7, CardRarity.common));
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '8장을 채우세요 (1장 남음)');
    });

    test('8장 + 예산 이내면 저장 가능', () {
      final deck = _deckOf(List.filled(8, CardRarity.common)); // 예산 8
      expect(canSaveDeck(deck), isTrue);
      expect(deckSaveBlockReason(deck), isNull);
    });

    test('8장이어도 예산 초과면 저장 불가 + 사유', () {
      // legendary(4)*6 + common(1)*2 = 26 > 20
      final deck = _deckOf([
        ...List.filled(6, CardRarity.legendary),
        CardRarity.common, CardRarity.common,
      ]);
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '예산 초과 6');
    });
  });

  group('wouldExceedBudget', () {
    test('예산 한계 직전 후보 추가 판정', () {
      // 현재 예산 19 (legendary*4 + common*3 = 16+3=19)
      final draft = _deckOf([
        ...List.filled(4, CardRarity.legendary),
        CardRarity.common, CardRarity.common, CardRarity.common,
      ]);
      expect(deckBudget(draft), 19);
      // common(1) 추가 → 20, 초과 아님
      expect(wouldExceedBudget(draft, _card('x', CardRarity.common)), isFalse);
      // rare(2) 추가 → 21, 초과
      expect(wouldExceedBudget(draft, _card('y', CardRarity.rare)), isTrue);
    });
  });
```

- [ ] **Step 2: 테스트 실행하여 실패 확인**

Run: `cd apps/mobile && flutter test test/deck_logic_test.dart`
Expected: FAIL — `deck_logic.dart` 없음(컴파일 에러).

- [ ] **Step 3: 순수 로직 구현**

`apps/mobile/lib/features/deck/deck_logic.dart` 생성:

```dart
import '../../data/models/game_models.dart';

/// 덱 카드들의 코스트 합계.
int deckBudget(List<OwnedCard> cards) =>
    cards.fold(0, (sum, c) => sum + c.deckCost);

/// 정확히 8장 + 예산 상한 이내일 때만 저장 가능.
bool canSaveDeck(List<OwnedCard> cards) =>
    cards.length == kMaxDeckSize && deckBudget(cards) <= kDeckBudgetMax;

/// 저장 불가 사유(없으면 null = 저장 가능).
String? deckSaveBlockReason(List<OwnedCard> cards) {
  if (cards.length < kMaxDeckSize) {
    final remaining = kMaxDeckSize - cards.length;
    return '$kMaxDeckSize장을 채우세요 ($remaining장 남음)';
  }
  final over = deckBudget(cards) - kDeckBudgetMax;
  if (over > 0) return '예산 초과 $over';
  return null;
}

/// 후보 카드를 추가하면 예산 상한을 넘는가.
bool wouldExceedBudget(List<OwnedCard> draft, OwnedCard candidate) =>
    deckBudget(draft) + candidate.deckCost > kDeckBudgetMax;
```

- [ ] **Step 4: 테스트 실행하여 통과 확인**

Run: `cd apps/mobile && flutter test test/deck_logic_test.dart`
Expected: PASS (전체 그룹 통과).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/features/deck/deck_logic.dart test/deck_logic_test.dart
git commit -m "feat: 덱 빌더 순수 로직(예산·저장조건·사유)"
```

---

## Task 4: 활성 덱 상태 스토어 (DeckStore)

데이터 심을 보존하는 인메모리 `ChangeNotifier`. `mockDeck`의 8장으로 시드한다.

**Files:**
- Create: `apps/mobile/lib/data/deck_store.dart`
- Test: `apps/mobile/test/deck_store_test.dart` (신규)

- [ ] **Step 1: 실패하는 테스트 작성**

`apps/mobile/test/deck_store_test.dart` 생성:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/deck_store.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  test('초기 활성 덱은 mockDeck 기준 8장이고 예산 이내', () {
    final store = DeckStore();
    expect(store.activeDeck.length, kMaxDeckSize);
    expect(store.budgetUsed, lessThanOrEqualTo(kDeckBudgetMax));
  });

  test('save로 교체하면 budgetUsed 갱신 + 리스너 통지', () {
    final store = DeckStore();
    var notified = 0;
    store.addListener(() => notified++);

    const card = OwnedCard(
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
    store.save([card]);

    expect(store.activeDeck.length, 1);
    expect(store.budgetUsed, 4); // legendary = 4
    expect(notified, 1);
  });

  test('activeDeck은 외부에서 변경 불가(불변 뷰)', () {
    final store = DeckStore();
    expect(() => store.activeDeck.clear(), throwsUnsupportedError);
  });
}
```

- [ ] **Step 2: 테스트 실행하여 실패 확인**

Run: `cd apps/mobile && flutter test test/deck_store_test.dart`
Expected: FAIL — `deck_store.dart` 없음(컴파일 에러).

- [ ] **Step 3: DeckStore 구현**

`apps/mobile/lib/data/deck_store.dart` 생성:

```dart
import 'package:flutter/foundation.dart';

import 'models/game_models.dart';
import 'mock/mock_data.dart';

/// 활성 덱 인메모리 상태(데이터 심).
///
/// 추후 riverpod provider + 생성 클라이언트로 구현만 교체하고
/// UI 구독부(ListenableBuilder)는 유지한다.
class DeckStore extends ChangeNotifier {
  List<OwnedCard> _activeDeck = _seedFromMock();

  /// 외부에서 수정 불가한 활성 덱 뷰.
  List<OwnedCard> get activeDeck => List.unmodifiable(_activeDeck);

  /// 현재 활성 덱의 코스트 합계.
  int get budgetUsed => _activeDeck.fold(0, (sum, c) => sum + c.deckCost);

  /// 활성 덱을 교체하고 구독자에 통지.
  void save(List<OwnedCard> cards) {
    _activeDeck = List.of(cards);
    notifyListeners();
  }

  /// mockDeck의 카드 이름을 mockCollection의 OwnedCard로 해석해 시드.
  // TODO(backend): 이름 키 대신 카드 id로 매칭하도록 교체.
  static List<OwnedCard> _seedFromMock() {
    final byName = {for (final c in mockCollection) c.name: c};
    return [
      for (final c in mockDeck.cards)
        if (byName[c.name] != null) byName[c.name]!,
    ];
  }
}

/// 앱 전역 단일 인스턴스.
final deckStore = DeckStore();
```

- [ ] **Step 4: 테스트 실행하여 통과 확인**

Run: `cd apps/mobile && flutter test test/deck_store_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: 커밋**

```bash
cd apps/mobile
git add lib/data/deck_store.dart test/deck_store_test.dart
git commit -m "feat: 활성 덱 인메모리 스토어(DeckStore) 추가"
```

---

## Task 5: CostBadge 공용 위젯

코스트 숫자를 표시하는 작은 배지. 그리드·슬롯·미리보기에서 공용 사용.

**Files:**
- Modify: `apps/mobile/lib/shared/card_widgets.dart`

- [ ] **Step 1: CostBadge 추가**

`apps/mobile/lib/shared/card_widgets.dart` 파일 끝(마지막 `}` 뒤)에 추가:

```dart

/// 덱 코스트를 표시하는 작은 원형 배지.
class CostBadge extends StatelessWidget {
  final int cost;
  final double size;
  const CostBadge({super.key, required this.cost, this.size = 22});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF2A2750),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white.withValues(alpha: 0.15)),
      ),
      child: Text(
        '$cost',
        style: TextStyle(
          fontSize: size * 0.5,
          fontWeight: FontWeight.w700,
          color: Colors.white,
        ),
      ),
    );
  }
}
```

- [ ] **Step 2: 컴파일 확인(분석)**

Run: `cd apps/mobile && flutter analyze lib/shared/card_widgets.dart`
Expected: No issues found.

- [ ] **Step 3: 커밋**

```bash
cd apps/mobile
git add lib/shared/card_widgets.dart
git commit -m "feat: 코스트 배지(CostBadge) 공용 위젯 추가"
```

---

## Task 6: 덱 빌더 화면

진입 시 활성 덱을 로컬 draft로 복사 → 토글로 편집 → 저장해야 store에 커밋. 헤더(슬롯/예산), 선택 4×2 슬롯, 컬렉션 피커, 저장 버튼.

**Files:**
- Create: `apps/mobile/lib/features/deck/deck_builder_screen.dart`

- [ ] **Step 1: 덱 빌더 화면 구현**

`apps/mobile/lib/features/deck/deck_builder_screen.dart` 생성:

```dart
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/deck_store.dart';
import '../../data/models/game_models.dart';
import '../../data/mock/mock_data.dart';
import '../../shared/card_widgets.dart';
import 'deck_logic.dart';

class DeckBuilderScreen extends StatefulWidget {
  const DeckBuilderScreen({super.key});

  @override
  State<DeckBuilderScreen> createState() => _DeckBuilderScreenState();
}

class _DeckBuilderScreenState extends State<DeckBuilderScreen> {
  late List<OwnedCard> _draft;

  @override
  void initState() {
    super.initState();
    _draft = List.of(deckStore.activeDeck);
  }

  // TODO(backend): 이름 키 대신 카드 id로 식별하도록 교체.
  bool _inDraft(OwnedCard c) => _draft.any((d) => d.name == c.name);

  bool _canAdd(OwnedCard c) =>
      _draft.length < kMaxDeckSize && !wouldExceedBudget(_draft, c);

  void _toggle(OwnedCard c) {
    setState(() {
      if (_inDraft(c)) {
        _draft.removeWhere((d) => d.name == c.name);
      } else if (_canAdd(c)) {
        _draft.add(c);
      }
    });
  }

  void _save() {
    deckStore.save(_draft);
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final used = deckBudget(_draft);
    final reason = deckSaveBlockReason(_draft);
    final overBudget = used > kDeckBudgetMax;

    return Scaffold(
      appBar: AppBar(title: const Text('덱 편집'), backgroundColor: AppColors.bg),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _HeaderBar(slots: _draft.length, budget: used, overBudget: overBudget),
          _SelectedSlots(draft: _draft, onRemove: _toggle),
          const Divider(height: 1),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
            child: Text(
              '보유 카드 ${mockCollection.length}',
              style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.6), fontSize: 13),
            ),
          ),
          Expanded(
            child: GridView.builder(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                crossAxisCount: 3,
                mainAxisSpacing: 12,
                crossAxisSpacing: 12,
                childAspectRatio: 0.72,
              ),
              itemCount: mockCollection.length,
              itemBuilder: (context, i) {
                final card = mockCollection[i];
                final selected = _inDraft(card);
                final disabled = !selected && !_canAdd(card);
                return _PickerCard(
                  card: card,
                  selected: selected,
                  disabled: disabled,
                  onTap: () => _toggle(card),
                );
              },
            ),
          ),
        ],
      ),
      bottomNavigationBar: _SaveBar(
        reason: reason,
        onSave: reason == null ? _save : null,
      ),
    );
  }
}

class _HeaderBar extends StatelessWidget {
  final int slots;
  final int budget;
  final bool overBudget;
  const _HeaderBar(
      {required this.slots, required this.budget, required this.overBudget});

  @override
  Widget build(BuildContext context) {
    final budgetColor = overBudget ? AppColors.attack : Colors.white;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('슬롯 $slots/$kMaxDeckSize',
              style: const TextStyle(fontWeight: FontWeight.w600)),
          Row(
            children: [
              const Icon(Icons.diamond, size: 16, color: AppColors.speed),
              const SizedBox(width: 4),
              Text('예산 $budget/$kDeckBudgetMax',
                  style: TextStyle(
                      color: budgetColor, fontWeight: FontWeight.w600)),
            ],
          ),
        ],
      ),
    );
  }
}

class _SelectedSlots extends StatelessWidget {
  final List<OwnedCard> draft;
  final void Function(OwnedCard) onRemove;
  const _SelectedSlots({required this.draft, required this.onRemove});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
      child: GridView.count(
        crossAxisCount: 4,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        children: [
          for (var i = 0; i < kMaxDeckSize; i++)
            if (i < draft.length)
              _FilledSlot(card: draft[i], onTap: () => onRemove(draft[i]))
            else
              const _EmptySlot(),
        ],
      ),
    );
  }
}

class _FilledSlot extends StatelessWidget {
  final OwnedCard card;
  final VoidCallback onTap;
  const _FilledSlot({required this.card, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: onTap,
      child: Stack(
        children: [
          Container(
            decoration: BoxDecoration(
              color: AppColors.surface,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                  color: colorForElement(card.element).withValues(alpha: 0.6)),
            ),
            child: Center(
                child:
                    Icon(card.icon, color: colorForElement(card.element))),
          ),
          Positioned(
            top: 2,
            right: 2,
            child: CostBadge(cost: card.deckCost, size: 18),
          ),
        ],
      ),
    );
  }
}

class _EmptySlot extends StatelessWidget {
  const _EmptySlot();

  @override
  Widget build(BuildContext context) {
    return DottedSlot(
      child: Icon(Icons.add,
          color: Colors.white.withValues(alpha: 0.25), size: 20),
    );
  }
}

class _PickerCard extends StatelessWidget {
  final OwnedCard card;
  final bool selected;
  final bool disabled;
  final VoidCallback onTap;
  const _PickerCard({
    required this.card,
    required this.selected,
    required this.disabled,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    final rarityColor = colorForRarity(card.rarity);
    final borderColor = selected
        ? AppColors.gold
        : rarityColor.withValues(alpha: 0.6);
    return Opacity(
      opacity: disabled ? 0.4 : 1.0,
      child: GestureDetector(
        onTap: disabled ? null : onTap,
        child: Stack(
          children: [
            Container(
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(
                    color: borderColor, width: selected ? 2 : 1.5),
              ),
              child: Column(
                children: [
                  Expanded(
                    child: Center(
                      child: Icon(card.icon,
                          size: 40, color: colorForElement(card.element)),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 6),
                    child: Text(card.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                            fontSize: 12, fontWeight: FontWeight.w600)),
                  ),
                  const SizedBox(height: 8),
                ],
              ),
            ),
            Positioned(
              top: 6,
              left: 6,
              child: CostBadge(cost: card.deckCost),
            ),
            if (selected)
              const Positioned(
                top: 6,
                right: 6,
                child: Icon(Icons.check_circle, color: AppColors.gold, size: 20),
              ),
          ],
        ),
      ),
    );
  }
}

class _SaveBar extends StatelessWidget {
  final String? reason;
  final VoidCallback? onSave;
  const _SaveBar({required this.reason, required this.onSave});

  @override
  Widget build(BuildContext context) {
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (reason != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(reason!,
                    style: TextStyle(
                        color: Colors.white.withValues(alpha: 0.6),
                        fontSize: 12)),
              ),
            FilledButton(
              onPressed: onSave,
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: const Color(0xFF412402),
                disabledBackgroundColor:
                    AppColors.gold.withValues(alpha: 0.25),
                padding: const EdgeInsets.symmetric(vertical: 16),
                minimumSize: const Size.fromHeight(52),
                textStyle: const TextStyle(
                    fontSize: 16, fontWeight: FontWeight.w600),
              ),
              child: const Text('덱 저장'),
            ),
          ],
        ),
      ),
    );
  }
}
```

위 화면은 `_EmptySlot`에서 점선 슬롯 위젯 `DottedSlot`을 쓴다. 이 공용 위젯을 다음 스텝에서 추가한다.

- [ ] **Step 2: DottedSlot 점선 슬롯 공용 위젯 추가**

`apps/mobile/lib/shared/card_widgets.dart` 끝에 추가(외부 패키지 없이 `CustomPainter`로 점선 테두리 구현):

```dart

/// 빈 덱 슬롯용 점선 테두리 컨테이너.
class DottedSlot extends StatelessWidget {
  final Widget child;
  const DottedSlot({super.key, required this.child});

  @override
  Widget build(BuildContext context) {
    return CustomPaint(
      painter: _DashedBorderPainter(
        color: Colors.white.withValues(alpha: 0.18),
        radius: 10,
      ),
      child: Center(child: child),
    );
  }
}

class _DashedBorderPainter extends CustomPainter {
  final Color color;
  final double radius;
  _DashedBorderPainter({required this.color, required this.radius});

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.2;
    final rrect = RRect.fromRectAndRadius(
      Offset.zero & size,
      Radius.circular(radius),
    );
    final path = Path()..addRRect(rrect);
    const dash = 4.0;
    const gap = 3.0;
    for (final metric in path.computeMetrics()) {
      var dist = 0.0;
      while (dist < metric.length) {
        canvas.drawPath(
          metric.extractPath(dist, dist + dash),
          paint,
        );
        dist += dash + gap;
      }
    }
  }

  @override
  bool shouldRepaint(covariant _DashedBorderPainter old) =>
      old.color != color || old.radius != radius;
}
```

- [ ] **Step 3: 분석으로 컴파일 확인**

Run: `cd apps/mobile && flutter analyze lib/features/deck/deck_builder_screen.dart lib/shared/card_widgets.dart`
Expected: No issues found.

- [ ] **Step 4: 커밋**

```bash
cd apps/mobile
git add lib/features/deck/deck_builder_screen.dart lib/shared/card_widgets.dart
git commit -m "feat: 덱 빌더 화면 + 점선 슬롯 위젯"
```

---

## Task 7: 홈 연동 (진입점 + 실시간 미리보기)

홈 덱 미리보기를 탭하면 덱 빌더로 이동하고, 저장 후 `deckStore` 구독으로 미리보기가 갱신되도록 한다. `_DeckPreview`/`_CardThumb`를 활성 덱(`OwnedCard`) 기준으로 바꾼다.

**Files:**
- Modify: `apps/mobile/lib/features/home/home_screen.dart`

- [ ] **Step 1: import 추가**

`apps/mobile/lib/features/home/home_screen.dart` 상단 import 블록에 다음 세 줄을 추가한다(`deck_logic`은 미리보기 예산 계산에 사용):

```dart
import '../../data/deck_store.dart';
import '../deck/deck_builder_screen.dart';
import '../deck/deck_logic.dart';
```

- [ ] **Step 2: build에서 mockDeck 사용 제거하고 store 구독으로 교체**

`HomeScreen.build`의 다음 줄을 제거:

```dart
    const deck = mockDeck;
```

그리고 `const _DeckPreview(deck: deck),` 한 줄을 아래로 교체:

```dart
              ListenableBuilder(
                listenable: deckStore,
                builder: (context, _) =>
                    _DeckPreview(cards: deckStore.activeDeck),
              ),
```

- [ ] **Step 3: _DeckPreview를 OwnedCard 기준으로 재작성**

기존 `_DeckPreview` 클래스 전체(`class _DeckPreview ... }` 블록)를 아래로 교체:

```dart
class _DeckPreview extends StatelessWidget {
  final List<OwnedCard> cards;
  const _DeckPreview({required this.cards});

  @override
  Widget build(BuildContext context) {
    final used = deckBudget(cards);
    return InkWell(
      borderRadius: BorderRadius.circular(12),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const DeckBuilderScreen()),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Row(
                children: [
                  Text('내 덱',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.7),
                          fontSize: 13)),
                  const SizedBox(width: 6),
                  Icon(Icons.edit,
                      size: 14, color: Colors.white.withValues(alpha: 0.5)),
                ],
              ),
              Text('예산 $used/$kDeckBudgetMax',
                  style: TextStyle(
                      color: Colors.white.withValues(alpha: 0.7),
                      fontSize: 13)),
            ],
          ),
          const SizedBox(height: 10),
          GridView.count(
            crossAxisCount: 4,
            shrinkWrap: true,
            physics: const NeverScrollableScrollPhysics(),
            mainAxisSpacing: 8,
            crossAxisSpacing: 8,
            children: [for (final c in cards) _CardThumb(card: c)],
          ),
        ],
      ),
    );
  }
}
```

- [ ] **Step 4: _CardThumb를 OwnedCard 기준으로 재작성**

기존 `_CardThumb` 클래스 전체를 아래로 교체:

```dart
class _CardThumb extends StatelessWidget {
  final OwnedCard card;
  const _CardThumb({required this.card});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: Colors.white.withValues(alpha: 0.06)),
      ),
      child:
          Center(child: Icon(card.icon, color: colorForElement(card.element))),
    );
  }
}
```

- [ ] **Step 5: 분석으로 컴파일 확인**

Run: `cd apps/mobile && flutter analyze lib/features/home/home_screen.dart`
Expected: No issues found. (`mock_data.dart`는 `mockPlayer`로 여전히 import 사용됨 — 미사용 import 경고 없음)

- [ ] **Step 6: 커밋**

```bash
cd apps/mobile
git add lib/features/home/home_screen.dart
git commit -m "feat: 홈 덱 미리보기 → 덱 빌더 진입 + store 실시간 구독"
```

---

## Task 8: 덱 빌더 위젯 스모크 테스트

진입 → 카드 제거로 7장 → 저장 비활성 → 다시 추가로 8장 → 저장 활성 전이를 검증.

**Files:**
- Create: `apps/mobile/test/deck_builder_screen_test.dart`

- [ ] **Step 1: 위젯 테스트 작성**

`apps/mobile/test/deck_builder_screen_test.dart` 생성:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/deck_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/deck/deck_builder_screen.dart';

void main() {
  testWidgets('초기 진입 시 8장이라 저장 버튼 활성', (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DeckBuilderScreen()),
    );
    await tester.pumpAndSettle();

    expect(find.text('슬롯 ${deckStore.activeDeck.length}/$kMaxDeckSize'),
        findsOneWidget);

    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '덱 저장'),
    );
    expect(saveButton.onPressed, isNotNull); // 8장 → 활성
  });

  testWidgets('선택 슬롯의 카드를 제거하면 7장이 되어 저장 비활성 + 사유 노출',
      (tester) async {
    await tester.pumpWidget(
      const MaterialApp(home: DeckBuilderScreen()),
    );
    await tester.pumpAndSettle();

    // 선택 슬롯 그리드의 첫 카드(채워진 슬롯) 탭 → 제거.
    // 헤더의 슬롯 텍스트가 7/8로 바뀌는지로 검증.
    final firstFilledSlot = find.byType(GestureDetector).first;
    await tester.tap(firstFilledSlot);
    await tester.pumpAndSettle();

    expect(find.text('슬롯 7/$kMaxDeckSize'), findsOneWidget);
    expect(find.text('8장을 채우세요 (1장 남음)'), findsOneWidget);

    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '덱 저장'),
    );
    expect(saveButton.onPressed, isNull); // 7장 → 비활성
  });
}
```

- [ ] **Step 2: 테스트 실행하여 통과 확인**

Run: `cd apps/mobile && flutter test test/deck_builder_screen_test.dart`
Expected: PASS (2 tests).

만약 `GestureDetector.first`가 의도한 슬롯이 아니어서 실패하면, 첫 채워진 슬롯 카드의 아이콘으로 특정한다. 현재 `deckStore` 시드 첫 카드는 `낡은 손목시계`(`Icons.watch`)이므로 다음으로 교체:

```dart
    final firstFilledSlot = find.ancestor(
      of: find.byIcon(Icons.watch).first,
      matching: find.byType(GestureDetector),
    ).first;
```

- [ ] **Step 3: 커밋**

```bash
cd apps/mobile
git add test/deck_builder_screen_test.dart
git commit -m "test: 덱 빌더 슬롯 토글→저장 활성 전이 위젯 테스트"
```

---

## Task 9: 전체 검증

**Files:** 없음(검증만)

- [ ] **Step 1: 전체 테스트 통과 확인**

Run: `cd apps/mobile && flutter test`
Expected: All tests pass (widget_test, deck_logic, deck_store, deck_builder_screen).

- [ ] **Step 2: 분석 클린 확인**

Run: `cd apps/mobile && flutter analyze`
Expected: No issues found.

- [ ] **Step 3: 시뮬레이터 수동 확인(선택)**

Run: `cd apps/mobile && flutter run`
확인 항목:
- 홈 덱 미리보기 탭 → 덱 빌더 진입.
- 카드 토글 시 슬롯/예산 숫자 갱신, 예산 초과 유발 카드·8장 초과 카드 흐리게.
- 8장+예산 이내일 때만 저장 버튼 활성.
- 저장 후 홈으로 복귀 → 미리보기 예산/카드 갱신 반영.

- [ ] **Step 4: CLAUDE.md 진행 상황 갱신**

`apps/mobile/lib` 미구현 목록에서 "덱 빌더"를 제거하고, "현재 진행 상황"의 Flutter 섹션에 덱 빌더 완료를 한 줄 추가. "다음 작업" 1번(덱 빌더)을 제거하고 2.5D 전투 보드를 1번으로 승격. 커밋:

```bash
git add CLAUDE.md
git commit -m "docs: 덱 빌더 완료 반영 (CLAUDE.md 진행 상황)"
```

---

## Self-Review 메모

- **Spec 커버리지:** 코스트 파생(Task 2) / 8장·예산20(Task 2 상수, Task 3 로직) / 단일 덱(Task 4) / 저장조건(Task 3) / 화면 구성(Task 6) / 홈 진입·구독(Task 7) / 테스트(Task 3·4·8) / 데이터 심(Task 4 주석·Task 7 store 구독) 모두 태스크로 매핑됨.
- **식별 키:** `name` 기반 토글·시드를 `_inDraft`/`_seedFromMock` 한 곳에 모아 추후 id 교체 지점 최소화(주석 표기).
- **타입 일관성:** `deckBudget`/`canSaveDeck`/`deckSaveBlockReason`/`wouldExceedBudget` 시그니처가 정의(Task 3)와 사용(Task 6·7)에서 일치. `DeckStore.save/activeDeck/budgetUsed`(Task 4)가 사용처(Task 7·8)와 일치. `CostBadge({cost,size})`(Task 5)와 사용(Task 6) 일치. `DottedSlot({child})`(Task 6 Step 2)와 사용(Task 6 Step 1) 일치.
