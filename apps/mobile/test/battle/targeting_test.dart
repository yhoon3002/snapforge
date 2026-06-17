import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/targeting.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _u(int id, Owner o, Lane lane, Vec2 pos, {int speed = 20}) => Entity.unit(
      id: id,
      owner: o,
      spec: UnitSpec(
          cardId: 'u$id',
          element: CardElement.metal,
          attack: 20,
          health: 50,
          speed: speed,
          special: 10,
          cost: 2),
      lane: lane,
      pos: pos,
    );

List<Entity> _aiTowers() {
  final specs = BattleField.towersFor(Owner.ai);
  // 인덱스 기반 고유 id(enum hashCode 의존 제거).
  return [
    for (var i = 0; i < specs.length; i++)
      Entity.structure(id: 100 + i, spec: specs[i])
  ];
}

void main() {
  test('옆 레인 적은 무시(레인 스코프) — 같은 레인 구조물로 폴백', () {
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300));
    final aiSide = _u(2, Owner.ai, Lane.left, const Vec2(72, 300));
    final all = [me, aiSide, ..._aiTowers()];
    final t = acquireTarget(me, all);
    expect(t, isNotNull);
    expect(t!.isKing, isTrue); // 중앙은 레인타워 없음 → 킹
  });
  test('같은 레인 전방 적 유닛이 aggro 내면 그 적을 타깃', () {
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300));
    final enemy = _u(2, Owner.ai, Lane.center,
        const Vec2(180, 300 - BattleConfig.aggroRadius + 5));
    final all = [me, enemy, ..._aiTowers()];
    expect(acquireTarget(me, all)!.id, 2);
  });
  test('aggro 밖 같은 레인 적은 무시 → 구조물 폴백', () {
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300));
    final far = _u(2, Owner.ai, Lane.center,
        const Vec2(180, 300 - BattleConfig.aggroRadius - 20));
    final all = [me, far, ..._aiTowers()];
    expect(acquireTarget(me, all)!.isKing, isTrue);
  });
  test('좌측 레인 유닛: 레인타워 생존 시 타워, 파괴 후 킹', () {
    final me = _u(1, Owner.me, Lane.left, const Vec2(72, 300));
    final towers = _aiTowers();
    final all = [me, ...towers];
    final first = acquireTarget(me, all)!;
    expect(first.isStructure && !first.isKing && first.lane == Lane.left, isTrue);
    first.hp = 0;
    final alive = all.where((e) => e.isAlive).toList();
    expect(acquireTarget(me, alive)!.isKing, isTrue);
  });
  test('stepToward: 사거리 밖이면 이동(거리 감소), 사거리 내면 attacking', () {
    final me = _u(1, Owner.me, Lane.center, const Vec2(180, 300), speed: 20);
    final king = _aiTowers().firstWhere((e) => e.isKing);
    final before = me.pos.distanceTo(king.pos);
    stepToward(me, king);
    expect(me.pos.distanceTo(king.pos), lessThan(before));
    expect(me.state, EntityState.moving);
    me.pos = Vec2(king.pos.x, king.pos.y + me.range - 1);
    final p = me.pos;
    stepToward(me, king);
    expect(me.state, EntityState.attacking);
    expect(me.pos, p); // 정지
  });
}
