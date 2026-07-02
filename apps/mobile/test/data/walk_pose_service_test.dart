import 'dart:convert';
import 'dart:typed_data';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/walk_pose_service.dart';

void main() {
  test('parseWalkStatus 읽기 + 기본 none', () {
    expect(parseWalkStatus({'walkStatus': 'ready'}), 'ready');
    expect(parseWalkStatus({}), 'none');
  });

  test('parseWalkSprite: base64 → bytes, 없으면 null', () {
    final b = Uint8List.fromList([1, 2, 3]);
    expect(parseWalkSprite({'walkSpriteBase64': base64Encode(b)}), b);
    expect(parseWalkSprite({'walkSpriteBase64': null}), isNull);
    expect(parseWalkSprite({}), isNull);
  });
}
