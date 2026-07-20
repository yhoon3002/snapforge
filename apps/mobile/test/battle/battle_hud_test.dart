import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/render/battle_hud.dart';
import 'package:snapforge/features/battle/ai_preset.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';
import 'package:snapforge/data/mock/mock_data.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  // 공통: 시작 에너지(5)로 감당 불가한 핸드 카드가 있어야 게이트 검증 가능.
  (BattleController, Map<String, OwnedCard>, String) buildFixture() {
    final cardLookup = {for (final c in mockCollection) c.id: c};
    // oc-09(8코)를 덱 선두로 — 시작 에너지(5)로 감당불가 카드가 초기 핸드에 확실히 존재
    final deckCards = [mockCollection[8], ...mockCollection.take(7)];
    final controller = BattleController(
      playerDeck: toDeckSpec(deckCards),
      aiDeck: aiPresetDeck(),
      seed: 1,
    );
    final expensiveId = controller.state.meHand.firstWhere(
        (id) => cardLookup[id]!.deckCost > controller.state.meEnergy);
    return (controller, cardLookup, expensiveId);
  }

  Future<void> pumpHud(WidgetTester tester, BattleController controller,
      Map<String, OwnedCard> cardLookup, void Function(String) onSelect,
      {required bool infiniteEnergy}) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(
        body: BattleHud(
          controller: controller,
          cardLookup: cardLookup,
          selectedCardId: null,
          onSelectCard: onSelect,
          infiniteEnergy: infiniteEnergy,
        ),
      ),
    ));
    await tester.pump();
  }

  testWidgets('무한엘릭서: 감당불가 카드도 탭 가능(HUD 게이트 우회)', (tester) async {
    final (controller, cardLookup, expensiveId) = buildFixture();
    String? selected;
    await pumpHud(tester, controller, cardLookup, (id) => selected = id,
        infiniteEnergy: true);

    await tester.tap(find.byKey(Key('hand-card-$expensiveId')));
    expect(selected, expensiveId);
  });

  testWidgets('기본(프로덕션): 감당불가 카드는 탭 불가(회색 게이트 유지)', (tester) async {
    final (controller, cardLookup, expensiveId) = buildFixture();
    String? selected;
    await pumpHud(tester, controller, cardLookup, (id) => selected = id,
        infiniteEnergy: false);

    await tester.tap(find.byKey(Key('hand-card-$expensiveId')));
    expect(selected, isNull);
  });

  testWidgets('HUD가 핸드와 타이머를 렌더', (tester) async {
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
    expect(find.textContaining('s'), findsWidgets); // 타이머 's'
    expect(find.byType(GestureDetector), findsWidgets); // 핸드 카드들
  });
}
