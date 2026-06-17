import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/combat.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _unit(CardElement el, {int attack = 30, int health = 40}) => Entity.unit(
      id: 1,
      owner: Owner.me,
      spec: UnitSpec(
          cardId: 'u',
          element: el,
          attack: attack,
          health: health,
          speed: 20,
          special: 10,
          cost: 2),
      lane: Lane.center,
      pos: const Vec2(180, 336),
    );

void main() {
  test('피해 = 공격 × 타입배수 (유리 1.3)', () {
    final atk = _unit(CardElement.metal, attack: 30); // 금속
    final def = _unit(CardElement.organic, health: 100); // 유기물(불리)
    expect(damageFor(atk, def), closeTo(30 * 1.3, 1e-9));
  });
  test('applyAttack: hp 차감, hp<=0이면 dying + true 반환', () {
    final atk = _unit(CardElement.metal, attack: 30);
    final def = _unit(CardElement.organic, health: 30); // 39 피해 → 사망
    final died = applyAttack(atk, def);
    expect(died, isTrue);
    expect(def.hp, 0);
    expect(def.state, EntityState.dying);
  });
  test('살아남으면 false, hp 감소', () {
    final atk = _unit(CardElement.metal, attack: 10);
    final def = _unit(CardElement.metal, health: 100); // 동일타입 ×1.0 → 10
    final died = applyAttack(atk, def);
    expect(died, isFalse);
    expect(def.hp, 90);
  });
}
