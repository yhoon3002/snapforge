import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/deck_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/deck/deck_builder_screen.dart';

void main() {
  testWidgets('초기 진입 시 8장이라 저장 버튼 활성', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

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
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: DeckBuilderScreen()),
    );
    await tester.pumpAndSettle();

    // 선택 슬롯 그리드의 첫 채워진 슬롯 카드를 탭 → 제거.
    // (mockDeck 첫 카드 = 낡은 손목시계, Icons.watch. 슬롯이 피커보다 트리 상단.)
    final firstFilledSlot = find.ancestor(
      of: find.byIcon(Icons.watch).first,
      matching: find.byType(GestureDetector),
    ).first;
    await tester.tap(firstFilledSlot);
    await tester.pumpAndSettle();

    expect(find.text('슬롯 7/$kMaxDeckSize'), findsOneWidget);
    expect(find.text('8장을 채우세요 (1장 남음)'), findsOneWidget);

    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '덱 저장'),
    );
    expect(saveButton.onPressed, isNull); // 7장 → 비활성
  });

  testWidgets('제거한 카드를 다시 추가하면 8장이 되어 저장 재활성', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      const MaterialApp(home: DeckBuilderScreen()),
    );
    await tester.pumpAndSettle();

    // 첫 채워진 슬롯(낡은 손목시계, Icons.watch) 제거 → 7장.
    await tester.tap(find
        .ancestor(
            of: find.byIcon(Icons.watch).first,
            matching: find.byType(GestureDetector))
        .first);
    await tester.pumpAndSettle();
    expect(find.text('슬롯 7/$kMaxDeckSize'), findsOneWidget);

    // 제거 후 슬롯에서 사라져 Icons.watch는 컬렉션 피커에만 남음 → 탭해 재추가 → 8장.
    await tester.tap(find
        .ancestor(
            of: find.byIcon(Icons.watch).first,
            matching: find.byType(GestureDetector))
        .first);
    await tester.pumpAndSettle();

    expect(find.text('슬롯 8/$kMaxDeckSize'), findsOneWidget);
    final saveButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, '덱 저장'),
    );
    expect(saveButton.onPressed, isNotNull); // 8장 → 재활성
  });
}
