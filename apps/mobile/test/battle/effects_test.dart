import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/combat.dart';
import 'package:snapforge/features/battle/sim/effects.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/data/models/effect_id.dart';

Entity _unit(int id, Owner owner, Vec2 pos,
        {EffectId effect = EffectId.none,
        int special = 20,
        int health = 100,
        CardElement element = CardElement.metal}) =>
    Entity.unit(
      id: id,
      owner: owner,
      pos: pos,
      spec: UnitSpec(
        cardId: 'u$id',
        element: element,
        attack: 10,
        health: health,
        speed: 20,
        special: special,
        cost: 2,
        effect: effect,
      ),
    );

void main() {
  test('applyDamage: 실드 우선 흡수 → hp, 사망 판정', () {
    final e = _unit(1, Owner.me, const Vec2(0, 0), health: 50);
    e.shieldHp = 30;
    expect(applyDamage(e, 20), isFalse); // 실드 30→10, hp 50
    expect(e.shieldHp, 10);
    expect(e.hp, 50);
    expect(applyDamage(e, 25), isFalse); // 실드 10흡수, 15 → hp 35
    expect(e.shieldHp, 0);
    expect(e.hp, 35);
    expect(applyDamage(e, 40), isTrue); // hp 35→0 사망
    expect(e.hp, 0);
  });
}
