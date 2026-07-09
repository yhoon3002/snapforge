import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/mock/mock_data.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  test('mockCollection 시드 + add로 앞에 추가 + notify', () {
    final s = CollectionStore();
    expect(s.cards.length, mockCollection.length);
    var notified = false;
    s.addListener(() => notified = true);
    s.add(const OwnedCard(
      id: 'gen-1', name: '생성', element: CardElement.metal,
      rarity: CardRarity.common, icon: Icons.star, level: 1,
      attack: 25, health: 25, speed: 25, special: 25,
      effectName: '없음', effectDesc: '', effect: EffectId.none,
    ));
    expect(s.cards.length, mockCollection.length + 1);
    expect(s.cards.first.id, 'gen-1'); // 최신이 앞
    expect(notified, isTrue);
  });

  test('applyRegeneratedArt swaps art and clears poses -> motionPending', () {
    final store = CollectionStore();
    final c = store.cards.firstWhere((x) => x.canonicalKey.isNotEmpty,
        orElse: () => store.cards.first);
    // canonicalKey 있는 카드 필요 — 없으면 seed
    final card = c.canonicalKey.isEmpty
        ? c.copyWith() : c;
    store.applyRegeneratedArt(card.id, Uint8List.fromList([1,2,3]));
    final updated = store.cards.firstWhere((x) => x.id == card.id);
    expect(updated.artBytes, isNotNull);
    expect(updated.walkArtBytes, isNull);       // 포즈 리셋
    expect(updated.attackArtBytes, isNull);
  });
}
