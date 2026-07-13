import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/targeting.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _u(int id, Owner o, Vec2 pos, {int speed = 20}) => Entity.unit(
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
      pos: pos,
    );

List<Entity> _aiTowers() {
  final s = BattleField.towersFor(Owner.ai);
  return [
    for (var i = 0; i < s.length; i++) Entity.structure(id: 100 + i, spec: s[i])
  ];
}

void main() {
  test('근접: aggro 내 최근접 적 유닛 선택, 원거리 적 무시→구조물 폴백', () {
    final me = _u(1, Owner.me, const Vec2(180, 360));
    final near =
        _u(2, Owner.ai, const Vec2(180, 360 - BattleConfig.aggroRadius + 5));
    final far =
        _u(3, Owner.ai, const Vec2(180, 360 - BattleConfig.aggroRadius - 50));
    expect(acquireTarget(me, [me, near, far, ..._aiTowers()])!.id, 2);
    // near 제거 시 far는 aggro 밖 → 구조물 폴백
    expect(acquireTarget(me, [me, far, ..._aiTowers()])!.isStructure, isTrue);
  });

  test('다리 라우팅: 반대편 목표로 갈 때 강 구간 모든 틱 x∈다리폭, 건넌 뒤 접근', () {
    // me 유닛(중앙, 강 이남) → 적 킹(중앙, 강 이북). 중앙은 다리 아님 → 다리로 우회.
    // 이 테스트는 stepToward만 직접 구동(전투 없음) — 유닛은 죽지 않고 끝까지 이동.
    final unit = _u(1, Owner.me, const Vec2(180, 460), speed: 60);
    final king = _aiTowers().firstWhere((e) => e.isKing);
    var crossedBandTicks = 0;
    for (var i = 0; i < 600; i++) {
      stepToward(unit, king);
      if (BattleField.inRiverBand(unit.pos) &&
          !BattleField.sameSide(unit.pos, king.pos)) {
        // 강 띠에서 건너는 중이면 x는 어떤 다리 폭 안이어야(코너 컷 금지)
        expect(BattleField.nearBridgeX(unit.pos.x), isTrue,
            reason: 'tick $i pos=${unit.pos}');
        crossedBandTicks++;
      }
      if (unit.state == EntityState.attacking) break;
    }
    expect(crossedBandTicks, greaterThan(0)); // 실제로 강을 건넜다
    expect(unit.state, EntityState.attacking); // 최종 같은 편 + 사거리 도달
  });

  // ⚠️ before/after(의도 변경): fix#1 전 이 케이스는 same-side 게이트가 다리 위에서도
  // 막아 moving(교착 버그)였다. fix#1: 둘 다 onBridge → sameSide 우회 → attacking.
  test('다리 위 강 양쪽 + 사거리 내 → 교전(다리 국소 우회)', () {
    final unit = _u(1, Owner.me, const Vec2(72, 335), speed: 40);   // 다리(x=72) 위, 강 남
    final enemyAcross = _u(2, Owner.ai, const Vec2(72, 318));       // 다리 위, 강 북
    expect(unit.pos.distanceTo(enemyAcross.pos), lessThan(unit.range)); // 17 < 22
    stepToward(unit, enemyAcross);
    expect(unit.state, EntityState.attacking);
  });

  test('개활지 강 양쪽 + 사거리 내 → 공격 안 함(강-건너 규칙 보존; 다리 밖)', () {
    final unit = _u(1, Owner.me, const Vec2(180, 335), speed: 40);  // x=180=다리 밖
    final enemyAcross = _u(2, Owner.ai, const Vec2(180, 318));
    expect(unit.pos.distanceTo(enemyAcross.pos), lessThan(unit.range));
    stepToward(unit, enemyAcross);
    expect(unit.state, EntityState.moving);
  });
}
