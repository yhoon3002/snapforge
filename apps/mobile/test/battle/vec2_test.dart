import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

void main() {
  test('덧셈/뺄셈/스케일', () {
    expect(const Vec2(1, 2) + const Vec2(3, 4), const Vec2(4, 6));
    expect(const Vec2(3, 4) - const Vec2(1, 1), const Vec2(2, 3));
    expect(const Vec2(2, 3).scale(2), const Vec2(4, 6));
  });
  test('거리/길이', () {
    expect(const Vec2(0, 0).distanceTo(const Vec2(3, 4)), 5);
    expect(const Vec2(3, 4).length, 5);
  });
  test('정규화: 길이 1, 영벡터는 0', () {
    final n = const Vec2(0, 5).normalized();
    expect(n.x, 0);
    expect(n.y, closeTo(1, 1e-9));
    expect(const Vec2(0, 0).normalized(), const Vec2(0, 0));
  });
}
