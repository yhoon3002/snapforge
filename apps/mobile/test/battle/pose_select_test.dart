import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/pose_select.dart';

void main() {
  group('walkFrameOn (2프레임 워크사이클)', () {
    const iv = 0.2;

    test('정지면 항상 idle 프레임(false)', () {
      expect(walkFrameOn(moving: false, hasWalk: true, elapsed: 999, interval: iv),
          isFalse);
    });

    test('walk 없으면 false', () {
      expect(walkFrameOn(moving: true, hasWalk: false, elapsed: 999, interval: iv),
          isFalse);
    });

    test('interval<=0 방어 → false(0 나눗셈 회피)', () {
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 1, interval: 0),
          isFalse);
    });

    test('이동+walk: interval마다 idle↔walk 교대', () {
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.0, interval: iv),
          isFalse); // 프레임0 = idle
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.25, interval: iv),
          isTrue); // 프레임1 = walk
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.45, interval: iv),
          isFalse); // 프레임2 = idle
      expect(walkFrameOn(moving: true, hasWalk: true, elapsed: 0.65, interval: iv),
          isTrue); // 프레임3 = walk
    });

    test('phaseOffset로 유닛별 교대 시점 어긋남(군무 방지)', () {
      final a = walkFrameOn(
          moving: true, hasWalk: true, elapsed: 0.0, interval: iv, phaseOffset: 0);
      final b = walkFrameOn(
          moving: true, hasWalk: true, elapsed: 0.0, interval: iv, phaseOffset: 1);
      expect(a, isFalse); // floor(0)=짝수
      expect(b, isTrue); // floor(1)=홀수 → 같은 시각 다른 프레임
    });
  });
}
