import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:flutter/material.dart';
import 'package:snapforge/features/deck/deck_logic.dart';

OwnedCard _card(String name, CardRarity rarity) => OwnedCard(
      id: name,
      name: name,
      element: CardElement.metal,
      rarity: rarity,
      icon: Icons.circle,
      level: 1,
      attack: 25,
      health: 25,
      speed: 25,
      special: 25,
      effectName: '없음',
      effectDesc: '특수 효과 없음',
    );

List<OwnedCard> _deckOf(List<CardRarity> rarities) => [
      for (var i = 0; i < rarities.length; i++) _card('c$i', rarities[i]),
    ];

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

  group('deckBudget', () {
    test('코스트 합계', () {
      // common(1)*6 + epic(3) + rare(2) = 11
      final deck = _deckOf([
        CardRarity.common, CardRarity.common, CardRarity.common,
        CardRarity.common, CardRarity.common, CardRarity.common,
        CardRarity.epic, CardRarity.rare,
      ]);
      expect(deckBudget(deck), 11);
    });
  });

  group('canSaveDeck / deckSaveBlockReason', () {
    test('7장이면 저장 불가 + 사유', () {
      final deck = _deckOf(List.filled(7, CardRarity.common));
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '8장을 채우세요 (1장 남음)');
    });

    test('8장 + 예산 이내면 저장 가능', () {
      final deck = _deckOf(List.filled(8, CardRarity.common)); // 예산 8
      expect(canSaveDeck(deck), isTrue);
      expect(deckSaveBlockReason(deck), isNull);
    });

    test('8장이어도 예산 초과면 저장 불가 + 사유', () {
      // legendary(4)*6 + common(1)*2 = 26 > 20
      final deck = _deckOf([
        ...List.filled(6, CardRarity.legendary),
        CardRarity.common, CardRarity.common,
      ]);
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '예산 초과 6');
    });

    test('8장 초과면 두 함수가 일관되게 저장 불가 + 사유', () {
      final deck = _deckOf(List.filled(9, CardRarity.common));
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '8장을 초과했습니다');
    });
  });

  group('wouldExceedBudget', () {
    test('예산 한계 직전 후보 추가 판정', () {
      // 현재 예산 19 (legendary*4 + common*3 = 16+3=19)
      final draft = _deckOf([
        ...List.filled(4, CardRarity.legendary),
        CardRarity.common, CardRarity.common, CardRarity.common,
      ]);
      expect(deckBudget(draft), 19);
      // common(1) 추가 → 20, 초과 아님
      expect(wouldExceedBudget(draft, _card('x', CardRarity.common)), isFalse);
      // rare(2) 추가 → 21, 초과
      expect(wouldExceedBudget(draft, _card('y', CardRarity.rare)), isTrue);
    });
  });
}
