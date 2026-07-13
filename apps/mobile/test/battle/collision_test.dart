import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/collision.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

Entity _u(int id, Vec2 pos) => Entity.unit(
      id: id,
      owner: Owner.me,
      spec: const UnitSpec(
          cardId: 'u',
          element: CardElement.metal,
          attack: 20,
          health: 50,
          speed: 20,
          special: 10,
          cost: 2),
      pos: pos,
    );

void main() {
  test('겹쳐 배치 두 유닛 → 분리(거리 ≥ 두 반경합)', () {
    final a = _u(1, const Vec2(180, 400));
    final b = _u(2, const Vec2(180, 400)); // 완전 겹침
    separateEntities([a, b]);
    expect(a.pos.distanceTo(b.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6));
  });

  test('타워에 밀착한 유닛 → 타워 반경 밖 유지(타워 고정)', () {
    final spec = BattleField.towersFor(Owner.ai).firstWhere((s) => s.isKing);
    final tower = Entity.structure(id: 100, spec: spec);
    final u = _u(1, spec.pos); // 타워와 같은 위치
    separateEntities([u, tower]);
    expect(
        u.pos.distanceTo(tower.pos),
        greaterThanOrEqualTo(BattleConfig.unitCollisionRadius +
            BattleConfig.towerObstacleRadius -
            1e-6));
    expect(tower.pos, spec.pos); // 타워 안 밀림
  });

  test('다리 위 두 유닛 → y축으로 반경 합 이상 분리(Δy>Δx) + 코리도 유지', () {
    final a = _u(1, const Vec2(72, 315)); // 다리(강 띠) 위 겹침
    final b = _u(2, const Vec2(72, 325));
    separateEntities([a, b]);
    expect(a.pos.distanceTo(b.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6));
    expect((a.pos.y - b.pos.y).abs(),
        greaterThan((a.pos.x - b.pos.x).abs())); // y축 분리
    expect(BattleField.nearBridgeX(a.pos.x), isTrue);
    expect(BattleField.nearBridgeX(b.pos.x), isTrue);
  });

  test('강 띠 다수 유닛 → 다리 코리도 안 유지', () {
    final units = [for (var i = 0; i < 5; i++) _u(i + 1, Vec2(72.0 + i, 320))];
    separateEntities(units);
    for (final u in units) {
      expect(BattleField.nearBridgeX(u.pos.x), isTrue, reason: '${u.pos}');
    }
  });

  test('결정성: 동일 입력 2회 → 동일 위치', () {
    List<Vec2> run() {
      final us = [
        for (var i = 0; i < 6; i++) _u(i + 1, Vec2(180.0 + (i % 2), 400.0))
      ];
      separateEntities(us);
      return [for (final u in us) u.pos];
    }
    expect(run(), run());
  });

  test('asymmetric yield: attacking 앵커 → moving만 밀림(원거리 밀림 고정)', () {
    final anchor = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final mover = _u(2, const Vec2(180, 405)); // 겹침(dist 5 < uu 20), moving 기본
    final y0 = anchor.pos.y;
    separateEntities([anchor, mover]);
    expect(anchor.pos.y, y0); // 앵커 불변
    expect(anchor.pos.distanceTo(mover.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6)); // 겹침 해소
  });

  test('완전겹침 asymmetric: attacking 앵커 불변, moving 전량', () {
    final anchor = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final mover = _u(2, const Vec2(180, 400)); // 완전 겹침
    final p0 = anchor.pos;
    separateEntities([anchor, mover]);
    expect(anchor.pos, p0); // 앵커 불변
    expect(anchor.pos.distanceTo(mover.pos),
        greaterThanOrEqualTo(2 * BattleConfig.unitCollisionRadius - 1e-6));
  });

  test('둘 다 attacking → 대칭(양쪽 밀림, 앵커 안 함)', () {
    final a = _u(1, const Vec2(180, 400))..state = EntityState.attacking;
    final b = _u(2, const Vec2(180, 405))..state = EntityState.attacking;
    separateEntities([a, b]);
    expect(a.pos.y, lessThan(400)); // a는 위로 밀림(대칭)
    expect(b.pos.y, greaterThan(405)); // b는 아래로
  });
}
