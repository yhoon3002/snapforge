import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:flutter/material.dart';
import 'package:snapforge/features/deck/deck_logic.dart';

/// 30/30/30/10 + none → costFromStats = 5 (티어형 CV).
OwnedCard _card(String name, CardRarity rarity) => OwnedCard(
      id: name,
      name: name,
      element: CardElement.metal,
      rarity: rarity,
      icon: Icons.circle,
      level: 1,
      attack: 30,
      health: 30,
      speed: 30,
      special: 10,
      effectName: '없음',
      effectDesc: '특수 효과 없음',
    );

/// 60/50/20/20 + shield → costFromStats = 9 (티어형 CV).
OwnedCard _card9(String name) => OwnedCard(
      id: name,
      name: name,
      element: CardElement.metal,
      rarity: CardRarity.common,
      icon: Icons.circle,
      level: 1,
      attack: 60,
      health: 50,
      speed: 20,
      special: 20,
      effectName: '보호막',
      effectDesc: '배치 시 실드',
      effect: EffectId.shield,
    );

/// 20/20/25/25 + none → costFromStats = 4.
OwnedCard _card4(String name) => OwnedCard(
      id: name,
      name: name,
      element: CardElement.metal,
      rarity: CardRarity.common,
      icon: Icons.circle,
      level: 1,
      attack: 20,
      health: 20,
      speed: 25,
      special: 25,
      effectName: '없음',
      effectDesc: '특수 효과 없음',
    );

List<OwnedCard> _deckOf(List<CardRarity> rarities) => [
      for (var i = 0; i < rarities.length; i++) _card('c$i', rarities[i]),
    ];

void main() {
  // deckCostForRarity 그룹 제거 — T1: 함수 삭제됨(costFromStats로 대체).

  group('상수', () {
    test('덱 크기 8, 예산 상한 58', () {
      expect(kMaxDeckSize, 8);
      expect(kDeckBudgetMax, 58);
    });
  });

  group('deckBudget', () {
    test('코스트 합계', () {
      // 모든 카드 30/30/30/10+none → cost=5 각각. 8장 합계 = 40
      // rarity는 cost에 무영향(코스메틱) — 섞어도 전부 cost=5
      final deck = _deckOf([
        CardRarity.common, CardRarity.common, CardRarity.common,
        CardRarity.common, CardRarity.common, CardRarity.common,
        CardRarity.epic, CardRarity.rare,
      ]);
      expect(deckBudget(deck), 40);
    });
  });

  group('canSaveDeck / deckSaveBlockReason', () {
    test('7장이면 저장 불가 + 사유', () {
      final deck = _deckOf(List.filled(7, CardRarity.common));
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '8장을 채우세요 (1장 남음)');
    });

    test('8장 + 예산 이내면 저장 가능', () {
      // 8장 × cost(5) = 40 ≤ 58 → 저장 가능
      final deck = _deckOf(List.filled(8, CardRarity.common));
      expect(canSaveDeck(deck), isTrue);
      expect(deckSaveBlockReason(deck), isNull);
    });

    test('8장이어도 예산 초과면 저장 불가 + 사유', () {
      // cost-9 카드 × 8 = 72 > 58, 초과 = 14
      final deck = [for (var i = 0; i < 8; i++) _card9('c$i')];
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '예산 초과 14');
    });

    test('8장 초과면 두 함수가 일관되게 저장 불가 + 사유', () {
      final deck = _deckOf(List.filled(9, CardRarity.common));
      expect(canSaveDeck(deck), isFalse);
      expect(deckSaveBlockReason(deck), '8장을 초과했습니다');
    });
  });

  group('wouldExceedBudget', () {
    test('예산 한계 직전 후보 추가 판정', () {
      // 6장 × cost(9) = 54 → 직전
      final draft = [for (var i = 0; i < 6; i++) _card9('c$i')];
      expect(deckBudget(draft), 54);
      // cost(4) 추가 → 58, 초과 아님
      expect(wouldExceedBudget(draft, _card4('x')), isFalse);
      // cost(5) 추가 → 59, 초과
      expect(wouldExceedBudget(draft, _card('y', CardRarity.common)), isTrue);
    });
  });
}
