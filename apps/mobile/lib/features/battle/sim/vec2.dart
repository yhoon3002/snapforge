import 'dart:math' as math;

/// 순수 불변 2D 벡터(Flutter Offset 대체 — 시뮬 순수성 유지).
class Vec2 {
  final double x;
  final double y;
  const Vec2(this.x, this.y);

  Vec2 operator +(Vec2 o) => Vec2(x + o.x, y + o.y);
  Vec2 operator -(Vec2 o) => Vec2(x - o.x, y - o.y);
  Vec2 scale(double s) => Vec2(x * s, y * s);

  double get length => math.sqrt(x * x + y * y);
  double distanceTo(Vec2 o) => (this - o).length;

  Vec2 normalized() {
    final l = length;
    return l == 0 ? const Vec2(0, 0) : Vec2(x / l, y / l);
  }

  @override
  bool operator ==(Object other) =>
      other is Vec2 && other.x == x && other.y == y;
  @override
  int get hashCode => Object.hash(x, y);
  @override
  String toString() => 'Vec2($x, $y)';
}
