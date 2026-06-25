import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

const _effectByName = {
  'none': EffectId.none, 'explode': EffectId.explode,
  'healAura': EffectId.healAura, 'shield': EffectId.shield,
};

void main() {
  test('costFromStats: 파리티 픽스처 전부 일치', () {
    // flutter test CWD = 패키지 루트(apps/mobile) → 리포 루트 = ../../
    final raw = File('../../docs/superpowers/balance_cost_parity.json')
        .readAsStringSync();
    final vectors = (jsonDecode(raw) as List).cast<Map<String, dynamic>>();
    expect(vectors.length, equals(12));
    for (final v in vectors) {
      final got = costFromStats(v['a'] as int, v['h'] as int, v['s'] as int,
          v['sp'] as int, _effectByName[v['effect']]!);
      expect(got, v['cost'],
          reason: '${v['a']}/${v['h']}/${v['s']}/${v['sp']} ${v['effect']}');
    }
  });

  test('deckCost가 costFromStats를 사용(rarity 무관)', () {
    final c = OwnedCard(
        id: 'x', name: 'n', element: CardElement.metal,
        rarity: CardRarity.legendary, icon: Icons.abc, level: 1,
        attack: 10, health: 10, speed: 10, special: 70,
        effectName: '', effectDesc: '', effect: EffectId.healAura);
    expect(c.deckCost, 3); // rarity legendary지만 스탯 파생 3
  });
}
