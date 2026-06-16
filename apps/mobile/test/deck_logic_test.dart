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
