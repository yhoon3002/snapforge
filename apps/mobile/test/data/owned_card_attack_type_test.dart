import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _c({AttackType? at}) => OwnedCard(
      id: 'g', name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: 'k',
      attackType: at ?? AttackType.melee);

void main() {
  test('기본 melee', () => expect(const OwnedCard(
      id: 'g', name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: 'k').attackType, AttackType.melee));

  test('copyWith(attackType)', () {
    expect(_c().copyWith(attackType: AttackType.ranged).attackType, AttackType.ranged);
  });

  test('toJson attackType.name', () {
    expect(_c(at: AttackType.ranged).toJson()['attackType'], 'ranged');
  });

  test('fromJson 키 없으면 melee(구 JSON 후방호환)', () {
    final j = _c().toJson()..remove('attackType');
    expect(OwnedCard.fromJson(j).attackType, AttackType.melee);
  });

  test('fromJson 값 로드', () {
    expect(OwnedCard.fromJson(_c(at: AttackType.ranged).toJson()).attackType,
        AttackType.ranged);
  });
}
