import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/attack_type.dart';
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/targeting.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

UnitSpec _spec(AttackType at) => UnitSpec(
    cardId: 'c',
    element: CardElement.metal,
    attack: 25,
    health: 25,
    speed: 25,
    special: 25,
    cost: 3,
    attackType: at);

void main() {
  test('melee → unitAttackRange(22)', () {
    final e = Entity.unit(
        id: 1, owner: Owner.me, spec: _spec(AttackType.melee), pos: const Vec2(0, 0));
    expect(e.range, BattleConfig.unitAttackRange);
  });
  test('ranged → rangedAttackRange(55)', () {
    final e = Entity.unit(
        id: 1, owner: Owner.me, spec: _spec(AttackType.ranged), pos: const Vec2(0, 0));
    expect(e.range, BattleConfig.rangedAttackRange);
  });

  test('원거리 동작: ranged는 55서 멈춰 공격, 같은 거리서 melee는 아직 접근 중', () {
    // 같은 편(강 이남, me 쪽) 두 시나리오를 독립 유닛 쌍으로 구성.
    // 초기 거리 = aggroRadius(80) 근처에서 시작해 서로 접근(적 유닛끼리는 정지하지 않으므로
    // 한쪽을 정지 타깃으로 두기 위해 상대는 매우 느린/부동 유닛으로 둔다 — 대신 타겟 쪽을
    // 이동속도 0에 가깝게 만들 수 없으므로, 대신 공격자만 stepToward로 직접 구동하고
    // 타깃은 고정 위치로 둔다(behavioral 초점 = 공격자의 정지 거리)).
    final target = Entity.unit(
        id: 2,
        owner: Owner.ai,
        spec: _spec(AttackType.melee),
        pos: const Vec2(180, 400)); // 강 이남(me 쪽 y>riverY)

    final ranged = Entity.unit(
        id: 1,
        owner: Owner.me,
        spec: _spec(AttackType.ranged),
        pos: const Vec2(180, 400 + 70)); // target과 same-side, 거리 70 > 55
    final melee = Entity.unit(
        id: 3,
        owner: Owner.me,
        spec: _spec(AttackType.melee),
        pos: const Vec2(180, 400 + 70));

    expect(BattleField.sameSide(ranged.pos, target.pos), isTrue);
    expect(ranged.pos.distanceTo(target.pos), 70);
    expect(melee.pos.distanceTo(target.pos), 70);

    // 타깃은 고정(정지 상태를 흉내내기 위해 target은 스텝을 밟지 않는다).
    for (var i = 0; i < 200; i++) {
      if (ranged.state != EntityState.attacking) stepToward(ranged, target);
      if (melee.state != EntityState.attacking) stepToward(melee, target);
    }

    expect(ranged.state, EntityState.attacking);
    expect(ranged.pos.distanceTo(target.pos),
        closeTo(BattleConfig.rangedAttackRange, 1.0));

    expect(melee.state, EntityState.attacking);
    expect(melee.pos.distanceTo(target.pos),
        closeTo(BattleConfig.unitAttackRange, 1.0));

    // 같은 시작 거리(70)에서 ranged는 melee보다 훨씬 짧은 거리만 이동해 멈췄다(더 멀리서 정지).
    expect(ranged.pos.distanceTo(target.pos),
        greaterThan(melee.pos.distanceTo(target.pos)));
  });
}
