import 'dart:ui';

import '../sim/battle_config.dart';
import '../sim/vec2.dart';

/// 논리 필드(fieldW×fieldH) ↔ 화면 좌표 단일 변환. 레터박스(균일 스케일+중앙 오프셋).
/// 렌더는 logicalToScreen, 탭 입력은 screenToLogical을 공유해 불일치 방지.
class BattleViewport {
  final Size screenSize;
  late final double scale;
  late final double offsetX;
  late final double offsetY;

  BattleViewport({required this.screenSize}) {
    final sx = screenSize.width / BattleConfig.fieldW;
    final sy = screenSize.height / BattleConfig.fieldH;
    scale = sx < sy ? sx : sy; // 균일(레터박스)
    offsetX = (screenSize.width - BattleConfig.fieldW * scale) / 2;
    offsetY = (screenSize.height - BattleConfig.fieldH * scale) / 2;
  }

  Offset logicalToScreen(Vec2 p) =>
      Offset(offsetX + p.x * scale, offsetY + p.y * scale);

  Vec2 screenToLogical(Offset s) =>
      Vec2((s.dx - offsetX) / scale, (s.dy - offsetY) / scale);

  double lengthToScreen(double logical) => logical * scale;
}
