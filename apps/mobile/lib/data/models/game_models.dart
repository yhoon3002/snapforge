import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'card_element.dart';
import 'effect_id.dart';
export 'card_element.dart';
export 'effect_id.dart';

/// 전투 덱은 8장 고정. 백엔드 MAX_DECK_SIZE=8 미러.
const int kMaxDeckSize = 8;

/// 덱 예산 상한.
const int kDeckBudgetMax = 20;

Color colorForElement(CardElement e) {
  switch (e) {
    case CardElement.metal:
      return const Color(0xFF9A9A92);
    case CardElement.organic:
      return const Color(0xFF639922);
    case CardElement.liquid:
      return const Color(0xFF378ADD);
    case CardElement.electronic:
      return const Color(0xFFEF9F27);
    case CardElement.mineral:
      return const Color(0xFF7F77DD);
  }
}

class CardSummary {
  final String name;
  final CardElement element;
  final IconData icon; // 임시 아이콘 (추후 생성 아트 이미지로 교체)
  const CardSummary(
      {required this.name, required this.element, required this.icon});
}

class DeckSummary {
  final String name;
  final int budgetUsed;
  final int budgetMax;
  final List<CardSummary> cards;
  const DeckSummary({
    required this.name,
    required this.budgetUsed,
    required this.budgetMax,
    required this.cards,
  });
}

class PlayerProfile {
  final int trophies;
  final int crystals;
  final String rankTier;
  final double rankProgress; // 0.0 ~ 1.0
  const PlayerProfile({
    required this.trophies,
    required this.crystals,
    required this.rankTier,
    required this.rankProgress,
  });
}

String labelForElement(CardElement e) {
  switch (e) {
    case CardElement.metal:
      return '금속';
    case CardElement.organic:
      return '유기물';
    case CardElement.liquid:
      return '액체';
    case CardElement.electronic:
      return '전자';
    case CardElement.mineral:
      return '광물';
  }
}

enum CardRarity { common, rare, epic, legendary }

String labelForRarity(CardRarity r) {
  switch (r) {
    case CardRarity.common:
      return '커먼';
    case CardRarity.rare:
      return '레어';
    case CardRarity.epic:
      return '에픽';
    case CardRarity.legendary:
      return '레전더리';
  }
}

/// 덱 코스트 = 효과 등급(레어도)에서 파생. 백엔드 룰북과 동일 규칙.
int deckCostForRarity(CardRarity r) {
  switch (r) {
    case CardRarity.common:
      return 1;
    case CardRarity.rare:
      return 2;
    case CardRarity.epic:
      return 3;
    case CardRarity.legendary:
      return 4;
  }
}

Color colorForRarity(CardRarity r) {
  switch (r) {
    case CardRarity.common:
      return const Color(0xFF888780);
    case CardRarity.rare:
      return const Color(0xFF378ADD);
    case CardRarity.epic:
      return const Color(0xFF7F77DD);
    case CardRarity.legendary:
      return const Color(0xFFEF9F27);
  }
}

class RevealedCard {
  final String name;
  final CardElement element;
  final CardRarity rarity;
  final String effectName;
  final String effectDesc;
  final int attack;
  final int health;
  final int speed;
  final int special; // 4스탯 합 = 100
  const RevealedCard({
    required this.name,
    required this.element,
    required this.rarity,
    required this.effectName,
    required this.effectDesc,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
  });
}

class OwnedCard {
  final String id;
  final String name;
  final CardElement element;
  final CardRarity rarity;
  final IconData icon;
  final int level;
  final int attack;
  final int health;
  final int speed;
  final int special;
  final String effectName;
  final String effectDesc;
  final EffectId effect; // 시뮬 효과 ability(사이클 C)
  final Uint8List? artBytes; // 생성 스프라이트(null→icon 폴백)
  const OwnedCard({
    required this.id,
    required this.name,
    required this.element,
    required this.rarity,
    required this.icon,
    required this.level,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
    required this.effectName,
    required this.effectDesc,
    this.effect = EffectId.none,
    this.artBytes,
  });

  /// 레어도에서 파생되는 덱 코스트.
  int get deckCost => deckCostForRarity(rarity);
}
