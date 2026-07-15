import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

UnitSpec _spec({int attack = 30, int health = 40, int speed = 20}) => UnitSpec(
      cardId: 'u',
      element: CardElement.metal,
      attack: attack,
      health: health,
      speed: speed,
      special: 10,
      cost: 2,
    );

void main() {
  test('유닛 파생값: maxHp=health×unitHpScale, dmg=attack, moveSpeed/attackInterval 공식', () {
    final e = Entity.unit(
        id: 1, owner: Owner.me, spec: _spec(), pos: const Vec2(180, 336));
    expect(e.maxHp, 40 * BattleConfig.unitHpScale); // 밸런스 배수 반영
    expect(e.hp, 40 * BattleConfig.unitHpScale);
    expect(e.attackDamage, 30);
    expect(e.isStructure, isFalse);
    expect(e.moveSpeedPerTick,
        closeTo((BattleConfig.moveBase + BattleConfig.moveK * 20) / 30, 1e-9));
    expect(e.attackIntervalTicks,
        (BattleConfig.atkBaseSeconds / (1 + 20 / BattleConfig.atkSpeedK) * 30)
            .round());
    expect(e.range, BattleConfig.unitAttackRange);
  });
  test('구조물(타워): isStructure, moveSpeed 0, 자체 hp/range', () {
    final spec = BattleField.towersFor(Owner.ai).firstWhere((s) => s.isKing);
    final e = Entity.structure(id: 2, spec: spec);
    expect(e.isStructure, isTrue);
    expect(e.isKing, isTrue);
    expect(e.moveSpeedPerTick, 0);
    expect(e.maxHp, BattleConfig.kingHp);
    expect(e.range, BattleConfig.kingRange);
    expect(e.pos, const Vec2(180, 48));
  });
}
