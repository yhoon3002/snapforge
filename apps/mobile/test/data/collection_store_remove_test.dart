import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:flutter/material.dart';

void main() {
  test('removeCaptured는 목록에서 카드 제거 + notify', () {
    final store = CollectionStore(); // repo null → 파일 미접촉
    final before = store.cards.length;
    const c = OwnedCard(
      id: 'del-me', name: 'x', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: ''); // 빈 key: 삭제 테스트는 canonicalKey 무관, ensurePose 네트워크 회피
    store.add(c);
    expect(store.cards.length, before + 1);
    var notified = false;
    store.addListener(() => notified = true);
    store.removeCaptured(c);
    expect(store.cards.any((x) => x.id == 'del-me'), isFalse);
    expect(notified, isTrue);
  });
}
