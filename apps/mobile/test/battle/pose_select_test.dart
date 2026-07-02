import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/pose_select.dart';

void main() {
  test('이동중 + walk 있으면 walk', () {
    expect(poseFor<String>(moving: true, idle: 'i', walk: 'w'), 'w');
  });

  test('정지면 idle', () {
    expect(poseFor<String>(moving: false, idle: 'i', walk: 'w'), 'i');
  });

  test('walk 없으면 이동중이라도 idle', () {
    expect(poseFor<String>(moving: true, idle: 'i', walk: null), 'i');
  });

  test('idle·walk 모두 없으면 null', () {
    expect(poseFor<String>(moving: true, idle: null, walk: null), isNull);
  });
}
