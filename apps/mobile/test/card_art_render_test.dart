import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/collection/card_detail_screen.dart';
import 'package:snapforge/features/deck/deck_builder_screen.dart';

// 1×1 PNG(유효 바이트). 위젯테스트는 fake-async라 실제 디코드는 안 돌지만 안전하게 유효값.
final Uint8List _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNkYPhfDwAChwGA60e6kgAAAABJRU5ErkJggg==');

// 캡처 카드(artBytes 있음). icon=Icons.science로 두어 상세화면의 효과행 아이콘과 충돌 회피.
OwnedCard _card({Uint8List? art}) => OwnedCard(
      id: 'gen-art-1',
      name: '우유팩 크리처',
      element: CardElement.organic,
      rarity: CardRarity.common,
      icon: Icons.science,
      level: 1,
      attack: 25,
      health: 25,
      speed: 25,
      special: 25,
      effectName: '없음',
      effectDesc: '특수 효과 없음',
      artBytes: art,
    );

void main() {
  testWidgets('카드 상세: artBytes 있으면 Image 렌더', (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: CardDetailScreen(card: _card(art: _png))));
    await tester.pump();
    expect(find.byType(Image), findsOneWidget); // 히어로가 생성 아트
  });

  testWidgets('카드 상세: artBytes 없으면 아이콘 폴백', (tester) async {
    await tester.pumpWidget(
        MaterialApp(home: CardDetailScreen(card: _card(art: null))));
    await tester.pump();
    expect(find.byType(Image), findsNothing);
    expect(find.byIcon(Icons.science), findsOneWidget); // 히어로 폴백 아이콘
  });

  testWidgets('덱 빌더 피커: 캡처 카드(artBytes) 타일이 Image 렌더', (tester) async {
    addTearDown(tester.view.resetPhysicalSize);
    tester.view.physicalSize = const Size(1080, 1920);
    tester.view.devicePixelRatio = 3.0;
    addTearDown(tester.view.resetDevicePixelRatio);

    // 이 파일=독립 isolate라 전역 store 오염 무관. 피커 맨 앞(index 0)에 노출됨.
    collectionStore.add(_card(art: _png));
    await tester.pumpWidget(const MaterialApp(home: DeckBuilderScreen()));
    await tester.pumpAndSettle();

    expect(find.byType(Image), findsAtLeastNWidgets(1));
  });
}
