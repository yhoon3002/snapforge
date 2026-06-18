import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../../data/models/game_models.dart';
import '../battle_controller.dart';
import '../sim/battle_config.dart';
import '../sim/battle_field.dart';
import '../sim/vec2.dart';
import 'battle_viewport.dart';

/// 2.5D 전투 렌더. 사다리꼴 퍼스펙티브 보드 + 그림자 깔린 아이콘 빌보드 +
/// y 깊이 정렬. lunge/flash 유지. sim·BattleState 무변경(읽기 전용).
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
    canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF0E1016));
    // 보드(잔디) 사다리꼴
    _fillQuad(canvas, const Vec2(0, 0),
        const Vec2(BattleConfig.fieldW, BattleConfig.fieldH), vp,
        const Color(0xFF1B2436));
    // 강 띠(퍼스펙티브 쿼드)
    _fillQuad(
        canvas,
        const Vec2(0, BattleConfig.riverY - BattleField.riverHalf),
        const Vec2(
            BattleConfig.fieldW, BattleConfig.riverY + BattleField.riverHalf),
        vp,
        const Color(0x553A6EA5));
    // 다리 2칸
    const bridgePaint = Color(0xFF6B5836);
    for (final bx in BattleField.bridgesX) {
      _fillQuad(
          canvas,
          Vec2(bx - BattleField.bridgeHalfWidth, BattleConfig.riverY - 16),
          Vec2(bx + BattleField.bridgeHalfWidth, BattleConfig.riverY + 16),
          vp,
          bridgePaint);
    }
  }

  /// 논리 사각(좌상~우하)을 퍼스펙티브 쿼드로 채움.
  void _fillQuad(Canvas canvas, Vec2 tl, Vec2 br, BattleViewport vp, Color c) {
    final p0 = vp.logicalToScreen(Vec2(tl.x, tl.y));
    final p1 = vp.logicalToScreen(Vec2(br.x, tl.y));
    final p2 = vp.logicalToScreen(Vec2(br.x, br.y));
    final p3 = vp.logicalToScreen(Vec2(tl.x, br.y));
    final path = Path()
      ..moveTo(p0.dx, p0.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = c);
  }

  void _drawEntities(Canvas canvas, BattleViewport vp) {
    final positions = {for (final r in controller.renderEntities()) r.id: r};
    final damaged = controller.damagedThisStep();
    // 보간 위치가 있는 엔티티만, 논리 y(원근 깊이) 오름차순(먼 것 먼저).
    final drawn = controller.state.entities
        .where((e) => positions[e.id] != null)
        .toList()
      ..sort((a, b) => positions[a.id]!.y.compareTo(positions[b.id]!.y));
    for (final e in drawn) {
      final p = positions[e.id]!;
      // 공격 lunge: attacking이면 facing 방향으로 약간 돌출
      var lx = p.x, ly = p.y;
      if (e.state == 'attacking') {
        lx += e.facing.x * 4;
        ly += e.facing.y * 4;
      }
      final ground = vp.logicalToScreen(Vec2(lx, ly));
      final sc = vp.scaleAt(ly);
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      _drawShadow(canvas, ground, r);
      // 빌보드: 접지점 위로 세움
      final bill = Offset(ground.dx, ground.dy - r * 1.6);
      // 피격 flash: 직전 스텝 피해 입은 엔티티는 흰색 틴트
      final color =
          damaged.contains(e.id) ? Colors.white : colorForElement(e.element);
      _drawBillboard(canvas, bill, r, color, e.isStructure, e.owner);
      final card = cardLookup[e.cardId];
      final icon = card?.icon ?? (e.isKing ? Icons.castle : Icons.shield);
      _drawIcon(canvas, icon, bill, r, Colors.white);
      _drawHpBar(canvas, bill, r, e.hp, e.maxHp);
    }
  }

  void _drawShadow(Canvas canvas, Offset ground, double r) {
    canvas.drawOval(
        Rect.fromCenter(center: ground, width: r * 2.0, height: r * 0.8),
        Paint()..color = Colors.black.withValues(alpha: 0.3));
  }

  void _drawBillboard(Canvas canvas, Offset c, double r, Color color,
      bool isStructure, Owner owner) {
    if (isStructure) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: r * 2, height: r * 2.4),
              Radius.circular(r * 0.3)),
          Paint()..color = color.withValues(alpha: 0.9));
    } else {
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: 0.92));
    }
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = owner == Owner.me
              ? const Color(0xFFEF9F27)
              : const Color(0xFFD85A30));
  }

  void _drawHpBar(
      Canvas canvas, Offset c, double r, double hp, double maxHp) {
    final hpFrac = (maxHp <= 0 ? 0.0 : (hp / maxHp)).clamp(0.0, 1.0);
    final top = c.dy - r - 6;
    canvas.drawRect(Rect.fromLTWH(c.dx - r, top, r * 2, 3),
        Paint()..color = Colors.black54);
    canvas.drawRect(Rect.fromLTWH(c.dx - r, top, r * 2 * hpFrac, 3),
        Paint()..color = const Color(0xFF1D9E75));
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
