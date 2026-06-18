import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../../data/models/game_models.dart';
import '../battle_controller.dart';
import '../sim/battle_config.dart';
import '../sim/battle_field.dart';
import '../sim/vec2.dart';
import 'battle_viewport.dart';

/// 플레이스홀더 전투 렌더. 색 도형 + 카드 아이콘 + HP 바.
class BattleGame extends FlameGame {
  final BattleController controller;
  final Map<String, OwnedCard> cardLookup; // cardId → 아이콘/원소

  BattleGame({required this.controller, required this.cardLookup});

  @override
  void update(double dt) {
    super.update(dt);
    controller.advance(dt);
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    // canvasSize = LayoutBuilder constraints(논리 픽셀, device-independent) — 위젯 박스 크기.
    // FlameGame.size는 camera.viewport.virtualSize(카메라 공간)로 오버라이드되므로
    // 실제 위젯 박스 크기에는 canvasSize를 쓴다. (입력 측 context.size와 동일 논리 좌표계)
    final cs = canvasSize;
    final vp = BattleViewport(screenSize: Size(cs.x, cs.y));
    _drawField(canvas, vp, cs.x, cs.y);
    _drawEntities(canvas, vp);
  }

  void _drawField(Canvas canvas, BattleViewport vp, double w, double h) {
    canvas.drawRect(Rect.fromLTWH(0, 0, w, h),
        Paint()..color = const Color(0xFF13151C));
    final riverTop =
        vp.logicalToScreen(const Vec2(0, BattleConfig.riverY - 12));
    final riverBot = vp
        .logicalToScreen(const Vec2(BattleConfig.fieldW, BattleConfig.riverY + 12));
    canvas.drawRect(
        Rect.fromLTRB(riverTop.dx, riverTop.dy, riverBot.dx, riverBot.dy),
        Paint()..color = const Color(0x553A6EA5));
    final bridgePaint = Paint()..color = const Color(0xFF6B5836);
    for (final bx in BattleField.bridgesX) {
      final tl = vp.logicalToScreen(
          Vec2(bx - BattleField.bridgeHalfWidth, BattleConfig.riverY - 14));
      final br = vp.logicalToScreen(
          Vec2(bx + BattleField.bridgeHalfWidth, BattleConfig.riverY + 14));
      canvas.drawRect(Rect.fromLTRB(tl.dx, tl.dy, br.dx, br.dy), bridgePaint);
    }
  }

  void _drawEntities(Canvas canvas, BattleViewport vp) {
    final positions = {for (final r in controller.renderEntities()) r.id: r};
    final damaged = controller.damagedThisStep();
    for (final e in controller.state.entities) {
      final p = positions[e.id];
      if (p == null) continue;
      // 공격 lunge: attacking이면 facing 방향으로 약간 돌출
      var lx = p.x, ly = p.y;
      if (e.state == 'attacking') {
        lx += e.facing.x * 4;
        ly += e.facing.y * 4;
      }
      final center = vp.logicalToScreen(Vec2(lx, ly));
      // 피격 flash: 직전 스텝 피해 입은 엔티티는 흰색 틴트
      final color =
          damaged.contains(e.id) ? Colors.white : colorForElement(e.element);
      final r = vp.lengthToScreen(e.isStructure ? 26 : 14);
      if (e.isStructure) {
        canvas.drawRect(
            Rect.fromCenter(center: center, width: r * 2, height: r * 2),
            Paint()..color = color.withValues(alpha: 0.85));
      } else {
        canvas.drawCircle(
            center, r, Paint()..color = color.withValues(alpha: 0.9));
      }
      canvas.drawCircle(
          center,
          r,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2
            ..color = e.owner == Owner.me
                ? const Color(0xFFEF9F27)
                : const Color(0xFFD85A30));
      final card = cardLookup[e.cardId];
      final icon = card?.icon ?? (e.isKing ? Icons.castle : Icons.shield);
      _drawIcon(canvas, icon, center, r, Colors.white);
      final hpFrac =
          (e.maxHp <= 0 ? 0.0 : (e.hp / e.maxHp)).clamp(0.0, 1.0);
      final barTop = center.dy - r - 6;
      canvas.drawRect(Rect.fromLTWH(center.dx - r, barTop, r * 2, 3),
          Paint()..color = Colors.black54);
      canvas.drawRect(
          Rect.fromLTWH(center.dx - r, barTop, r * 2 * hpFrac, 3),
          Paint()..color = const Color(0xFF1D9E75));
    }
  }

  void _drawIcon(Canvas canvas, IconData icon, Offset center, double size,
      Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size * 1.1,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }
}
