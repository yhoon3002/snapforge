import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/field_sprite_geometry.dart';

void main() {
  const ground = Offset(100, 200);
  const r = 14.0;

  test('feet/bodyMid/top 앵커 좌표', () {
    expect(FieldSpriteGeometry.feetY(ground), 200);
    expect(FieldSpriteGeometry.bodyMidY(ground, r), 179); // 200 - 1.5*14
    expect(FieldSpriteGeometry.topY(ground, r), 158); // 200 - 3*14
  });

  test('spriteRect: 정사각(aspect 1) → H=3r·W=3r·발밑 정합', () {
    final rect =
        FieldSpriteGeometry.spriteRect(ground, r, imgW: 10, imgH: 10);
    expect(rect.height, 42); // 3*14
    expect(rect.width, 42); // 3*14, [28,70] 안
    expect(rect.bottom, 200); // 발밑 = ground.dy
    expect(rect.center.dx, 100);
  });

  test('spriteRect: 가로로 긴 비율 → W 상한 5r 클램프', () {
    final rect =
        FieldSpriteGeometry.spriteRect(ground, r, imgW: 30, imgH: 10);
    expect(rect.width, 70); // 5*14 (126 클램프)
    expect(rect.height, 42);
  });

  test('spriteRect: 세로로 긴 비율 → W 하한 2r 클램프', () {
    final rect =
        FieldSpriteGeometry.spriteRect(ground, r, imgW: 5, imgH: 20);
    expect(rect.width, 28); // 2*14 (10.5 클램프)
  });

  test('spriteRect: 치수 0/음수 → 정사각 폴백(W=3r)', () {
    expect(FieldSpriteGeometry.spriteRect(ground, r, imgW: 0, imgH: 0).width,
        42);
    expect(FieldSpriteGeometry.spriteRect(ground, r, imgW: -5, imgH: 10).width,
        42);
  });

  test('spriteRect: bob 위로 들림 + sway 가로 이동', () {
    final rect = FieldSpriteGeometry.spriteRect(ground, r,
        imgW: 10, imgH: 10, bob: 5, sway: 3);
    expect(rect.bottom, 195); // 200 - 5(bob)
    expect(rect.center.dx, 103); // 100 + 3(sway)
  });

  // 경계값 테스트: 클램프 경계 포함 확인 (off-by-one 방지)
  test('spriteRect: aspect=5/3 → W=5r 경계(클램프 없음)', () {
    // imgW:5, imgH:3 → aspect=5/3 → W = 3r*(5/3) = 5r = 70 (ON upper bound)
    final rect =
        FieldSpriteGeometry.spriteRect(ground, r, imgW: 5, imgH: 3);
    expect(rect.width, 70); // 5*14 = 70 (exactly on boundary, not clamped past)
  });

  test('spriteRect: aspect=2/3 → W=2r 경계(클램프 없음)', () {
    // imgW:2, imgH:3 → aspect=2/3 → W = 3r*(2/3) = 2r = 28 (ON lower bound)
    final rect =
        FieldSpriteGeometry.spriteRect(ground, r, imgW: 2, imgH: 3);
    expect(rect.width, 28); // 2*14 = 28 (exactly on boundary, not clamped past)
  });
}
