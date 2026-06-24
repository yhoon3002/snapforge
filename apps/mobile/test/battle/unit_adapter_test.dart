import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/battle/unit_adapter.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';

OwnedCard _card({String id = 'oc-01', CardRarity rarity = CardRarity.rare}) =>
    OwnedCard(
      id: id,
      name: '시계',
      element: CardElement.metal,
      rarity: rarity,
      icon: Icons.watch,
      level: 1,
      attack: 28,
      health: 22,
      speed: 34,
      special: 16,
      effectName: '가속',
      effectDesc: 'x',
    );

void main() {
  test('toUnitSpec: cardId=id, cost=deckCost, 스탯·원소 직결, effect none', () {
    final u = toUnitSpec(_card(rarity: CardRarity.epic));
    expect(u.cardId, 'oc-01'); // id (이름 아님)
    expect(u.element, CardElement.metal);
    expect(u.attack, 28);
    expect(u.health, 22);
    expect(u.speed, 34);
    expect(u.special, 16);
    expect(u.cost, _card(rarity: CardRarity.epic).deckCost); // T2: 스탯파생값(5)으로 갱신 예정
    expect(u.effect, EffectId.none);
  });
  test('toDeckSpec: 카드 수 보존', () {
    final deck = toDeckSpec([_card(id: 'a'), _card(id: 'b')]);
    expect(deck.cards.length, 2);
    expect(deck.cards.first.cardId, 'a');
  });
}
