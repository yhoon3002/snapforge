import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/walk_pose_service.dart';

void main() {
  test('parsePoseRetryCount는 per-pose 필드 읽고 없으면 0', () {
    expect(parsePoseRetryCount({'attackRetryCount': 3}, 'attack'), 3);
    expect(parsePoseRetryCount({'walkRetryCount': 1}, 'walk'), 1);
    expect(parsePoseRetryCount(const {}, 'attack'), 0);
  });
  test('kPoseFailRetryThreshold는 백엔드 상한(3) 미러', () {
    expect(kPoseFailRetryThreshold, 3);
  });
}
