import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

void main() {
  test('레인 center-x', () {
    expect(BattleField.laneCenterX(Lane.left), 72);
    expect(BattleField.laneCenterX(Lane.center), 180);
    expect(BattleField.laneCenterX(Lane.right), 288);
  });
  test('enemyOf', () {
    expect(BattleField.enemyOf(Owner.me), Owner.ai);
    expect(BattleField.enemyOf(Owner.ai), Owner.me);
  });
  test('배치구역: me는 강 이남(y>river), ai는 이북', () {
    expect(BattleField.inDeployZone(Owner.me, const Vec2(180, 400)), isTrue);
    expect(BattleField.inDeployZone(Owner.me, const Vec2(180, 100)), isFalse);
    expect(BattleField.inDeployZone(Owner.ai, const Vec2(180, 100)), isTrue);
  });
  test('타워: 진영당 킹1 + 레인타워2(좌/우)', () {
    final t = BattleField.towersFor(Owner.ai);
    expect(t.length, 3);
    expect(t.where((s) => s.isKing).length, 1);
    final king = t.firstWhere((s) => s.isKing);
    expect(king.pos, const Vec2(180, 48)); // ai 후방 중앙
  });
  test('me 킹은 하단, ai 킹은 상단', () {
    expect(BattleField.kingPos(Owner.ai), const Vec2(180, 48));
    expect(BattleField.kingPos(Owner.me), const Vec2(180, 592));
  });
}
