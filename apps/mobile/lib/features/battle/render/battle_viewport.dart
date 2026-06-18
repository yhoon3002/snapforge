import 'dart:ui';

import '../sim/battle_config.dart';
import '../sim/vec2.dart';

/// 논리 필드(fieldW×fieldH) ↔ 화면 **사다리꼴 퍼스펙티브** 변환(가역).
/// 렌더는 logicalToScreen, 탭 입력은 screenToLogical을 공유해 퍼스펙티브에서도
/// 배치 탭 정합(같은 변환의 정확한 역함수). 깊이(y)별 크기는 scaleAt.
class BattleViewport {
  final Size screenSize;

  /// 먼 쪽(위) 폭/스케일 비율(0~1). 작을수록 원근 강함. 시작값(핫리로드 튜닝).
  static const double farScale = 0.6;
  static const double _margin = 0.04; // 화면 여백 비율

  late final double boardTop;
  late final double boardBottom;
  late final double centerX;
  late final double halfWidthNear; // 가까운(아래) 쪽 반폭

  BattleViewport({required this.screenSize}) {
    final w = screenSize.width;
    final h = screenSize.height;
    boardTop = h * _margin;
    boardBottom = h - h * _margin;
    centerX = w / 2;
    halfWidthNear = (w - 2 * w * _margin) / 2;
  }

  // 퍼스펙티브 보정: p(t)=a·t/(1+(a−1)t). 먼 쪽(t 작음) 압축, 단조 증가, 가역.
  double _p(double t) => farScale * t / (1 + (farScale - 1) * t);
  double _invP(double p) => p / (farScale * (1 - p) + p);
  double _rowScale(double p) => farScale + (1 - farScale) * p; // lerp(a,1,p)

  /// 근거리(아래) 기준 논리→화면 길이 배율.
  double get baseScale => halfWidthNear * 2 / BattleConfig.fieldW;

  Offset logicalToScreen(Vec2 v) {
    final t = (v.y / BattleConfig.fieldH).clamp(0.0, 1.0);
    final p = _p(t);
    final sy = boardTop + (boardBottom - boardTop) * p;
    final hw = halfWidthNear * _rowScale(p);
    final sx = centerX + (v.x / BattleConfig.fieldW - 0.5) * 2 * hw;
    return Offset(sx, sy);
  }

  Vec2 screenToLogical(Offset s) {
    final p = ((s.dy - boardTop) / (boardBottom - boardTop)).clamp(0.0, 1.0);
    final t = _invP(p);
    final hw = halfWidthNear * _rowScale(p);
    final x = ((s.dx - centerX) / (2 * hw) + 0.5) * BattleConfig.fieldW;
    return Vec2(x, t * BattleConfig.fieldH);
  }

  /// 깊이(y) 의존 스케일 — 멀수록 작음(빌보드/그림자 크기용).
  double scaleAt(double y) {
    final p = _p((y / BattleConfig.fieldH).clamp(0.0, 1.0));
    return baseScale * _rowScale(p);
  }

  /// 하위호환(깊이 무관). battle_game이 scaleAt로 옮겨갈 때까지 컴파일 유지.
  double lengthToScreen(double logical) => logical * baseScale;
}
