import 'dart:ui';

/// 필드 유닛 스프라이트의 발밑 앵커 기하(렌더 전용·순수).
///
/// 높이 H = [heightFactor]·r 로 모든 유닛 공통 → feet/bodyMid/top 단일 기준.
/// 종횡비는 가로 W만 바꾼다. sim·결정성 무관. 좌표 산수만 담아 단위 테스트로
/// 회귀를 보장한다(오버레이가 이 헬퍼를 쓰는지는 수동 검증).
class FieldSpriteGeometry {
  FieldSpriteGeometry._();

  static const double heightFactor = 3.0; // H = 3r (Medium 시작값)
  static const double midFactor = 1.5; // bodyMid = ground - 1.5r (= H/2)
  static const double minWFactor = 2.0; // W ∈ [2r, 5r]
  static const double maxWFactor = 5.0;

  /// 접지점 y — 베이스 링·그림자·healAura 글로우.
  static double feetY(Offset ground) => ground.dy;

  /// 몸통 중앙 y — 임팩트/투사체/버스트/실드 등 교전 VFX.
  static double bodyMidY(Offset ground, double r) =>
      ground.dy - midFactor * r;

  /// 머리 위 y — HP바·데미지 숫자 기점.
  static double topY(Offset ground, double r) => ground.dy - heightFactor * r;

  /// 발밑 앵커 스프라이트 사각형. 종횡비 보존 + W 클램프 + 치수 가드.
  /// [bob]>0 = 위로 들림(세로), [sway] = 가로 흔들림.
  /// 베이스 링은 이걸 안 쓴다(지면 고정).
  static Rect spriteRect(
    Offset ground,
    double r, {
    required double imgW,
    required double imgH,
    double bob = 0,
    double sway = 0,
  }) {
    final h = heightFactor * r;
    final aspect = (imgW > 0 && imgH > 0) ? imgW / imgH : 1.0;
    final w = (h * aspect).clamp(minWFactor * r, maxWFactor * r).toDouble();
    return Rect.fromLTWH(ground.dx - w / 2 + sway, ground.dy - h - bob, w, h);
  }
}
