import 'dart:typed_data';
import 'dart:ui' as ui;
import 'dart:ui' show Canvas, Color, Offset;
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/hit_effect.dart';
import 'package:snapforge/data/models/card_element.dart';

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
      expect(c1!.r, greaterThan(200 / 255)); // .r/.g/.b = 0.0~1.0(신 Color API)
      expect(c1.g, greaterThan(180 / 255));
      expect(c1.b, lessThan(90 / 255));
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
      expect(c!.b, greaterThan(c.r)); // 파랑 우세(채도 가중)
    });
  });

  group('hitSeed 결정성', () {
    test('같은 입력 동일 · 다른 입력 상이', () {
      expect(hitSeed(3, 7, 12), equals(hitSeed(3, 7, 12)));
      expect(hitSeed(3, 7, 12), isNot(equals(hitSeed(3, 7, 13))));
      expect(hitSeed(3, 7, 12), isNot(equals(hitSeed(4, 7, 12))));
    });
  });

  group('enforceHitCap', () {
    test('cap 초과 시 length==cap · oldest drop', () {
      final l = <HitEffect>[];
      for (int i = 0; i < 30; i++) {
        l.add(HitEffect(
            shape: CardElement.metal,
            color: const Color(0xFFFFFFFF),
            x: i.toDouble(), y: 0, mult: 1.0, seed: i));
        enforceHitCap(l, 24);
      }
      expect(l.length, 24);
      expect(l.first.x, 6.0); // 0~5 드롭, 6부터 유지(oldest drop)
    });
  });

  group('HitEffect 상성 필드', () {
    test('mult 그대로 보존(위계 스케일 소스)', () {
      final e = HitEffect(
          shape: CardElement.liquid, color: const Color(0xFF3050F0),
          x: 0, y: 0, mult: 1.3, seed: 1);
      expect(e.mult, 1.3);
      expect(e.age, 0);
    });
  });

  group('상성 위계 (elementMultiplier 단일 소스)', () {
    test('super/neutral/weak → 1.3/1.0/0.8 (HitEffect.mult 소스)', () {
      // 금속>유기물(super), 금속vs금속(neutral), 유기물vs금속(weak)
      expect(elementMultiplier(CardElement.metal, CardElement.organic), 1.3);
      expect(elementMultiplier(CardElement.metal, CardElement.metal), 1.0);
      expect(elementMultiplier(CardElement.organic, CardElement.metal), 0.8);
    });
  });

  group('drawElementShape 결정성(자산 재사용)', () {
    Future<Uint8List> raster(int seed) async {
      final rec = ui.PictureRecorder();
      final canvas = Canvas(rec);
      drawElementShape(canvas, CardElement.metal, const Offset(50, 50),
          r: 30, p: 0.5, color: const Color(0xFFFF8A3D),
          sizeUnit: 2.0, particles: 10, seed: seed);
      final img = await rec.endRecording().toImage(100, 100);
      final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
      return bd!.buffer.asUint8List();
    }

    test('같은 시드 → 픽셀 동일, 다른 시드 → 상이', () async {
      final a = await raster(7), b = await raster(7), c = await raster(8);
      expect(a, equals(b));
      expect(a, isNot(equals(c)));
    });

    test('5원소 전부 그려짐(스모크: 비어있지 않음)', () async {
      for (final el in CardElement.values) {
        final rec = ui.PictureRecorder();
        drawElementShape(Canvas(rec), el, const Offset(50, 50),
            r: 30, p: 0.5, color: const Color(0xFFFFFFFF),
            sizeUnit: 2.0, particles: 8, seed: 1);
        final img = await rec.endRecording().toImage(100, 100);
        final bd = await img.toByteData(format: ui.ImageByteFormat.rawRgba);
        expect(bd!.buffer.asUint8List().any((v) => v != 0), isTrue,
            reason: '$el 페인터가 아무것도 안 그림');
      }
    });
  });
}
