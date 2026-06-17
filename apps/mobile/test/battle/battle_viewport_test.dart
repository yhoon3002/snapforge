import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/battle_viewport.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';

void main() {
  test('logical→screen→logical 왕복 ≈ 항등', () {
    final vp = BattleViewport(screenSize: const Size(720, 1280));
    const p = Vec2(180, 320);
    final s = vp.logicalToScreen(p);
    final back = vp.screenToLogical(s);
    expect(back.x, closeTo(p.x, 1e-6));
    expect(back.y, closeTo(p.y, 1e-6));
  });
  test('논리 원점/끝 모서리가 화면 안에 매핑', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    final o = vp.logicalToScreen(const Vec2(0, 0));
    final e = vp.logicalToScreen(
        const Vec2(BattleConfig.fieldW, BattleConfig.fieldH));
    expect(o.dx, inInclusiveRange(0, 360));
    expect(e.dx, inInclusiveRange(0, 360));
    expect(e.dy, greaterThan(o.dy));
  });
}
