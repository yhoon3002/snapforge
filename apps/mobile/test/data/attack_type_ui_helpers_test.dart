import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  test('labelForAttackType', () {
    expect(labelForAttackType(AttackType.melee), '근접');
    expect(labelForAttackType(AttackType.ranged), '원거리');
  });

  test('iconForAttackType', () {
    expect(iconForAttackType(AttackType.melee), Icons.sports_martial_arts);
    expect(iconForAttackType(AttackType.ranged), Icons.gps_fixed);
  });

  test('colorForAttackType differs by type', () {
    expect(colorForAttackType(AttackType.melee),
        isNot(colorForAttackType(AttackType.ranged)));
  });
}
