import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/card_gen_service.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _card({Uint8List? art}) => OwnedCard(
      id: 'gen-123',
      name: '온기를 머금은 성배',
      element: CardElement.organic,
      rarity: CardRarity.epic,
      icon: Icons.auto_awesome,
      level: 1,
      attack: 28,
      health: 22,
      speed: 34,
      special: 16,
      effectName: '회복 오라',
      effectDesc: '주변 아군 지속 회복',
      effect: EffectId.healAura,
      canonicalKey: 'thermos',
      artBytes: art,
    );

void main() {
  test('toJson: enum은 이름 문자열, artBytes/icon 미포함', () {
    final j = _card().toJson();
    expect(j['element'], 'organic'); // 인덱스(1) 아님
    expect(j['rarity'], 'epic');
    expect(j['effect'], 'healAura');
    expect(j['canonicalKey'], 'thermos');
    expect(j.containsKey('artBytes'), isFalse);
    expect(j.containsKey('icon'), isFalse);
  });

  test('fromJson round-trip: 필드 보존 + artBytes 주입', () {
    final art = Uint8List.fromList([1, 2, 3]);
    final c = OwnedCard.fromJson(_card().toJson(), artBytes: art);
    expect(c.id, 'gen-123');
    expect(c.element, CardElement.organic);
    expect(c.rarity, CardRarity.epic);
    expect(c.effect, EffectId.healAura);
    expect(c.canonicalKey, 'thermos');
    expect(c.attack, 28);
    expect(c.special, 16);
    expect(c.artBytes, art);
    expect(c.icon, Icons.auto_awesome); // 촬영 카드 고정 폴백
  });

  test('fromJson: artBytes 없으면 null', () {
    expect(OwnedCard.fromJson(_card().toJson()).artBytes, isNull);
  });

  test('fromJson: 모르는 enum 이름 → 기본값 폴백(throw 안 함)', () {
    final j = _card().toJson()..['element'] = 'plasma';
    expect(OwnedCard.fromJson(j).element, CardElement.metal);
  });

  test('ownedCardFromResponse: canonicalKey 인자를 카드에 세팅', () {
    final c = ownedCardFromResponse(
        {'name': 'x', 'element': 'metal', 'effect': 'none'},
        id: 'gen-9', canonicalKey: 'coffee_mug');
    expect(c.canonicalKey, 'coffee_mug');
    expect(c.id, 'gen-9');
  });
}
