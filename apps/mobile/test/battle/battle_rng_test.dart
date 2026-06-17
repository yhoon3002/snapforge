import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_rng.dart';

void main() {
  test('같은 시드 → 같은 수열(결정적/재현)', () {
    final a = BattleRng(42);
    final b = BattleRng(42);
    for (var i = 0; i < 100; i++) {
      expect(a.nextInt(1000), b.nextInt(1000));
    }
  });
  test('다른 시드 → 다른 수열(첫 값 기준)', () {
    expect(BattleRng(1).nextInt(1 << 20) == BattleRng(2).nextInt(1 << 20),
        isFalse);
  });
  test('nextInt 범위 [0, max)', () {
    final r = BattleRng(7);
    for (var i = 0; i < 1000; i++) {
      final v = r.nextInt(3);
      expect(v, inInclusiveRange(0, 2));
    }
  });
  test('nextDouble 범위 [0,1)', () {
    final r = BattleRng(7);
    for (var i = 0; i < 1000; i++) {
      final v = r.nextDouble();
      expect(v, inInclusiveRange(0, 1));
      expect(v < 1, isTrue);
    }
  });
}
