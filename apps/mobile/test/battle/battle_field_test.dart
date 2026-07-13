import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

void main() {
  test('enemyOf', () {
    expect(BattleField.enemyOf(Owner.me), Owner.ai);
    expect(BattleField.enemyOf(Owner.ai), Owner.me);
  });
  test('배치구역: me는 강 이남, ai는 이북 (x 자유)', () {
    expect(BattleField.inDeployZone(Owner.me, const Vec2(10, 400)), isTrue);
    expect(BattleField.inDeployZone(Owner.me, const Vec2(350, 400)), isTrue);
    expect(BattleField.inDeployZone(Owner.me, const Vec2(180, 100)), isFalse);
  });
  test('타워: 진영당 킹1 + 타워2', () {
    final t = BattleField.towersFor(Owner.ai);
    expect(t.length, 3);
    expect(t.where((s) => s.isKing).length, 1);
    expect(BattleField.kingPos(Owner.ai), const Vec2(180, 48));
  });
  test('다리/강 헬퍼', () {
    expect(BattleField.bridgesX, [72, 288]);
    expect(BattleField.nearestBridgeX(70), 72);
    expect(BattleField.nearestBridgeX(300), 288);
    expect(BattleField.nearestBridgeX(180), 72); // 동률 → 왼쪽
    expect(BattleField.nearBridgeX(72), isTrue);
    expect(BattleField.nearBridgeX(180), isFalse);
    expect(BattleField.clampToNearestBridge(180), closeTo(100, 1e-9)); // 72+28
    expect(BattleField.sameSide(const Vec2(0, 400), const Vec2(0, 410)), isTrue);
    expect(BattleField.sameSide(const Vec2(0, 400), const Vec2(0, 100)), isFalse);
    expect(BattleField.inRiverBand(const Vec2(0, 320)), isTrue);
    expect(BattleField.inRiverBand(const Vec2(0, 400)), isFalse);
  });
  test('onBridge: 다리 위 true, x/y 경계, 개활지 강변 false', () {
    expect(BattleField.onBridge(const Vec2(72, 320)), isTrue);   // 다리 중앙
    expect(BattleField.onBridge(const Vec2(100, 320)), isTrue);  // x경계(+28)
    expect(BattleField.onBridge(const Vec2(101, 320)), isFalse); // x경계 밖
    expect(BattleField.onBridge(const Vec2(72, 344)), isTrue);   // y경계(+24)
    expect(BattleField.onBridge(const Vec2(72, 345)), isFalse);  // y band 밖
    expect(BattleField.onBridge(const Vec2(180, 320)), isFalse); // 개활지 강변
  });
}
