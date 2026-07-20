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
    store.save([card]);

    expect(store.activeDeck.length, 1);
    expect(store.budgetUsed, 4); // 25/25/25/25 + none → costFromStats=4 (티어형 CV; rarity=legendary는 코스메틱 전용)
    expect(notified, 1);
  });

  test('activeDeck은 외부에서 변경 불가(불변 뷰)', () {
    final store = DeckStore();
    expect(() => store.activeDeck.clear(), throwsUnsupportedError);
  });
}
