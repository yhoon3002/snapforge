import 'dart:typed_data';
import 'dart:ui' show Color;
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/hit_effect.dart';

Uint8List _solid(int w, int h, int r, int g, int b, int a) {
  final u = Uint8List(w * h * 4);
  for (int i = 0; i < w * h; i++) {
    u[i * 4] = r; u[i * 4 + 1] = g; u[i * 4 + 2] = b; u[i * 4 + 3] = a;
  }
  return u;
}

void main() {
  group('dominantColorFromRgba 결정성', () {
    test('단색 노랑 → 노랑 근사, 2회 동일(결정적)', () {
      final rgba = _solid(8, 8, 240, 220, 40, 255);
      final c1 = dominantColorFromRgba(rgba, 8, 8);
      final c2 = dominantColorFromRgba(rgba, 8, 8);
      expect(c1, isNotNull);
      expect(c1, equals(c2)); // 결정적: 같은 bytes → 같은 Color
      expect(c1!.red, greaterThan(200));
      expect(c1.green, greaterThan(180));
      expect(c1.blue, lessThan(90));
    });

    test('전부 투명 → null(폴백 신호)', () {
      expect(dominantColorFromRgba(_solid(4, 4, 200, 0, 0, 0), 4, 4), isNull);
    });

    test('무채색 다수 + 유채색 소수 → 채도 가중이 유채색 선택', () {
      // 12px 회색(128,128,128,255) + 4px 선명한 파랑(20,80,240,255)
      final u = _solid(4, 4, 128, 128, 128, 255);
      for (int i = 0; i < 4; i++) {
        u[i * 4] = 20; u[i * 4 + 1] = 80; u[i * 4 + 2] = 240; u[i * 4 + 3] = 255;
      }
      final c = dominantColorFromRgba(u, 4, 4);
      expect(c, isNotNull);
      expect(c!.blue, greaterThan(c.red)); // 파랑 우세(채도 가중)
    });
  });
}
