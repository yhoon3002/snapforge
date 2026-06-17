import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/data/models/card_element.dart';

void main() {
  test('핵심 상수 시작값', () {
    expect(BattleConfig.tickRate, 30);
    expect(BattleConfig.matchDurationTicks, 5400);
    expect(BattleConfig.energyMax, 10.0);
    expect(BattleConfig.handSize, 4);
    expect(BattleConfig.laneX.length, 3);
  });
  test('불변식: aggro 반경 < 레인 간격, aggro >= 공격 사거리', () {
    expect(BattleConfig.aggroRadius, lessThan(BattleConfig.laneSpacing));
    expect(BattleConfig.aggroRadius,
        greaterThanOrEqualTo(BattleConfig.unitAttackRange));
  });
  test('UnitSpec 기본 effect는 none', () {
    const u = UnitSpec(
        cardId: 'x',
        element: CardElement.metal,
        attack: 25,
        health: 25,
        speed: 25,
        special: 25,
        cost: 2);
    expect(u.effect, EffectId.none);
    expect(u.cost, 2);
  });
}
