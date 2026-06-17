import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/render/battle_hud.dart';
import 'package:snapforge/features/battle/ai_preset.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';
import 'package:snapforge/data/mock/mock_data.dart';

void main() {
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
