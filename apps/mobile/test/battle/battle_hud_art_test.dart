import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/battle/ai_preset.dart';
import 'package:snapforge/features/battle/battle_controller.dart';
import 'package:snapforge/features/battle/render/battle_hud.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';

// 1×1 PNG(유효 바이트). 위젯테스트는 fake-async라 실제 디코드는 안 돌지만 안전값.
final Uint8List _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

OwnedCard _artCard(int i) => OwnedCard(
      id: 'art-$i',
      name: '크리처$i',
      element: CardElement.organic,
      rarity: CardRarity.common,
      icon: Icons.help_outline,
      level: 1,
      attack: 25,
      health: 25,
      speed: 25,
      special: 25,
      effectName: '없음',
      effectDesc: '특수 효과 없음',
      artBytes: _png,
    );

void main() {
  testWidgets('전투 핸드: artBytes 있는 카드는 Image로 렌더(아이콘 아님)', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    // 덱 8장 모두 art 보유 → 어떤 핸드가 깔려도 sprite로 렌더돼야 함.
    final deck = [for (var i = 0; i < 8; i++) _artCard(i)];
    final cardLookup = {for (final c in deck) c.id: c};
    final controller = BattleController(
      playerDeck: toDeckSpec(deck),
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

    expect(find.byType(Image), findsWidgets); // 핸드 카드가 sprite로 렌더
  });
}
