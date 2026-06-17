import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/battle_screen.dart';
import 'package:snapforge/data/mock/mock_data.dart';

void main() {
  testWidgets('BattleScreen이 빌드되고 HUD가 뜬다', (tester) async {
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
    await tester.pump();
    expect(find.byType(BattleScreen), findsOneWidget);
    expect(find.textContaining('s'), findsWidgets); // HUD 타이머
  });
}
