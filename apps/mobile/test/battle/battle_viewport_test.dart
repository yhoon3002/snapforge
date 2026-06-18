import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/battle_viewport.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';

void main() {
  test('왕복 가역: 내부·강·배치존경계·다리·모서리(퍼스펙티브)', () {
    final vp = BattleViewport(screenSize: const Size(720, 1280));
    const pts = [
      Vec2(180, 320), // 강 중앙(riverY)
      Vec2(180, BattleConfig.meSpawnY), // me 배치존 경계
      Vec2(180, BattleConfig.aiSpawnY), // ai 배치존 경계
      Vec2(72, 400), // 좌 다리·me측
      Vec2(288, 240), // 우 다리·ai측
      Vec2(0, 0), // 모서리(먼/좌)
      Vec2(BattleConfig.fieldW, 0), // 모서리(먼/우)
      Vec2(0, BattleConfig.fieldH), // 모서리(가까운/좌)
      Vec2(BattleConfig.fieldW, BattleConfig.fieldH), // 모서리(가까운/우)
      Vec2(180, BattleConfig.fieldH), // 근거리 중앙
    ];
    for (final p in pts) {
      final back = vp.screenToLogical(vp.logicalToScreen(p));
      expect(back.x, closeTo(p.x, 1e-6), reason: '$p');
      expect(back.y, closeTo(p.y, 1e-6), reason: '$p');
    }
  });

  test('깊이 스케일 단조: 먼 y가 더 작음', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    expect(vp.scaleAt(0), lessThan(vp.scaleAt(BattleConfig.fieldH)));
    expect(vp.scaleAt(100), lessThan(vp.scaleAt(500)));
  });

  test('깊이 스케일 비율(먼/가까운) == farScale — 퍼스펙티브 구조 고정', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    expect(vp.scaleAt(0) / vp.scaleAt(BattleConfig.fieldH),
        closeTo(BattleViewport.farScale, 1e-9));
  });

  test('off-board 탭 y는 [0,fieldH]로 clamp(탭 입력 경계 계약)', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    final below = vp.screenToLogical(Offset(180, vp.boardBottom + 50));
    expect(below.y, closeTo(BattleConfig.fieldH, 1e-9));
    final above = vp.screenToLogical(Offset(180, vp.boardTop - 50));
    expect(above.y, closeTo(0, 1e-9));
  });

  test('비정사각(가로 긴) 화면에서도 왕복 가역', () {
    final vp = BattleViewport(screenSize: const Size(1024, 480));
    for (final p in const [Vec2(90, 100), Vec2(270, 540), Vec2(180, 320)]) {
      final back = vp.screenToLogical(vp.logicalToScreen(p));
      expect(back.x, closeTo(p.x, 1e-6), reason: '$p');
      expect(back.y, closeTo(p.y, 1e-6), reason: '$p');
    }
  });

  test('보드 사다리꼴: 위(먼) 좁고 아래(가까운) 넓음', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    final topL = vp.logicalToScreen(const Vec2(0, 0));
    final topR = vp.logicalToScreen(const Vec2(BattleConfig.fieldW, 0));
    final botL = vp.logicalToScreen(const Vec2(0, BattleConfig.fieldH));
    final botR =
        vp.logicalToScreen(const Vec2(BattleConfig.fieldW, BattleConfig.fieldH));
    expect(topR.dx - topL.dx, lessThan(botR.dx - botL.dx)); // 위가 좁음
    expect(topL.dy, lessThan(botL.dy)); // 위가 위쪽
  });
}
