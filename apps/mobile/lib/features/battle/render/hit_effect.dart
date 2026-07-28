import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../../data/models/card_element.dart';
import '../sim/vec2.dart';
import 'battle_viewport.dart';
import 'field_sprite_geometry.dart';

// ── 히트이펙트 튜닝 상수(렌더 전용·핫리로드) ──
const int kColorSampleBudget = 8000; // dominant color 샘플 예산(성능/정확)

/// 결정적: 같은 rgba bytes → 항상 같은 Color. RNG·부동소수 누적·맵 순회순서 의존 없음.
/// rgba = RGBA8888 row-major(ui.Image.toByteData(format: ImageByteFormat.rawRgba)).
/// 불투명(a>=128) 픽셀만, 채도 가중 최빈 12-bit 버킷의 정수-가중평균. 없으면 null(→폴백).
Color? dominantColorFromRgba(Uint8List rgba, int width, int height) {
  final total = width * height;
  if (total <= 0 || rgba.length < total * 4) return null;
  final stride = (total ~/ kColorSampleBudget).clamp(1, total);
  final counts = <int, List<int>>{}; // key12 → [wSum, rSum, gSum, bSum]
  for (int px = 0; px < total; px += stride) {
    final i = px * 4;
    if (rgba[i + 3] < 128) continue; // 투명/배경 제외
    final r = rgba[i], g = rgba[i + 1], b = rgba[i + 2];
    final key = ((r >> 4) << 8) | ((g >> 4) << 4) | (b >> 4);
    final mx = r > g ? (r > b ? r : b) : (g > b ? g : b);
    final mn = r < g ? (r < b ? r : b) : (g < b ? g : b);
    final w = 1 + ((mx - mn) >> 4); // 채도 가중 1..16 (무채색=1)
    final acc = counts.putIfAbsent(key, () => [0, 0, 0, 0]);
    acc[0] += w; acc[1] += r * w; acc[2] += g * w; acc[3] += b * w;
  }
  if (counts.isEmpty) return null;
  int bestKey = -1, bestW = -1;
  for (final e in counts.entries) {
    final w = e.value[0];
    if (w > bestW || (w == bestW && e.key < bestKey)) {
      bestW = w; bestKey = e.key;
    }
  }
  final a = counts[bestKey]!;
  return Color.fromARGB(255, a[1] ~/ a[0], a[2] ~/ a[0], a[3] ~/ a[0]);
}

const double kHitBaseRadius = 14.0; // 기본 반경(px, 뷰포트 스케일 전)
const int kHitParticles = 6; // 기본 입자 수
const int kHitCap = 24; // 전역 동시 상한(oldest drop)

/// 렌더 전용 히트이펙트 디스크립터.
class HitEffect {
  static const double life = 0.25; // 수명(초, 0.2~0.3 범위)
  final CardElement shape; // 형태 = 공격자 원소
  final Color color; // 크리처 대표색
  final double x, y; // 피격자 논리 좌표
  final double mult; // 상성 배수(위계 스케일; elementMultiplier 결과)
  final int seed; // 각도 지터 결정적 시드
  double age = 0;
  HitEffect({
    required this.shape, required this.color,
    required this.x, required this.y,
    required this.mult, required this.seed,
  });
}

/// 결정적 시드(hash 랜덤화 비의존 — 명시 조합). VFX 각도 지터용.
int hitSeed(int attackerId, int targetId, int tick) {
  int h = 17;
  h = h * 31 + attackerId;
  h = h * 31 + targetId;
  h = h * 31 + tick;
  return h & 0x7fffffff;
}

/// 전역 동시 상한: 초과분 앞(oldest)부터 제거.
void enforceHitCap(List<HitEffect> list, int cap) {
  while (list.length > cap) {
    list.removeAt(0);
  }
}

/// 결정적 각도 지터(LCG). 시드 고정 → 형태 재현.
class _Jitter {
  int _s;
  _Jitter(int seed) : _s = (seed & 0x7fffffff) | 1;
  double next() {
    _s = (_s * 1103515245 + 12345) & 0x7fffffff;
    return _s / 0x7fffffff;
  }
}

/// 히트이펙트 1개 그리기(원소별 형태 × 크리처색, 확장+페이드).
/// vp 투영은 유닛 빌보드와 동일 앵커 규약(bodyMidY).
void drawHitEffect(Canvas canvas, HitEffect e, BattleViewport vp) {
  final p = (e.age / HitEffect.life).clamp(0.0, 1.0);
  final a = (1 - p).clamp(0.0, 1.0);
  final sc = vp.scaleAt(e.y);
  final ground = vp.logicalToScreen(Vec2(e.x, e.y));
  final c = Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
  final scale = e.mult; // 위계: 0.8/1.0/1.3
  drawElementShape(canvas, e.shape, c,
      r: kHitBaseRadius * sc * scale,
      p: p,
      color: e.color.withValues(alpha: a),
      sizeUnit: sc * scale,
      particles: kHitParticles + (scale >= 1.3 ? 3 : 0), // 상성 시 입자 추가(위계)
      seed: e.seed);
}

/// 원소별 파티클 형태 페인터 — 히트이펙트·폭발 버스트 공용 자산.
/// [r]=최종 반경(뷰포트/위계 스케일 적용 후), [p]=진행 0..1, [color]=알파 적용된 최종색,
/// [sizeUnit]=입자 크기·스트로크 굵기 단위(히트이펙트에선 sc*scale), [seed]=결정적 지터.
void drawElementShape(Canvas canvas, CardElement shape, Offset c,
    {required double r,
    required double p,
    required Color color,
    required double sizeUnit,
    required int particles,
    required int seed}) {
  final j = _Jitter(seed);
  final k = particles;
  switch (shape) {
    case CardElement.metal:
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.6 * sizeUnit
        ..strokeCap = StrokeCap.round;
      for (int i = 0; i < k; i++) {
        final ang = (i / k) * 2 * math.pi + j.next() * 0.6;
        final i0 = r * (0.3 + 0.25 * p), o0 = r * (0.6 + 0.7 * p);
        canvas.drawLine(c + Offset(math.cos(ang) * i0, math.sin(ang) * i0),
            c + Offset(math.cos(ang) * o0, math.sin(ang) * o0), paint);
      }
      break;
    case CardElement.liquid:
      final paint = Paint()..color = color;
      for (int i = 0; i < k; i++) {
        final ang = (i / k) * 2 * math.pi + j.next() * 0.8;
        final d = r * (0.2 + 0.9 * p);
        canvas.drawCircle(c + Offset(math.cos(ang) * d, math.sin(ang) * d),
            (2.4 * sizeUnit) * (1 - p * 0.6), paint);
      }
      break;
    case CardElement.electronic:
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * sizeUnit;
      for (int arm = 0; arm < 3; arm++) {
        final base = (arm / 3) * 2 * math.pi + j.next() * 0.5;
        final path = Path()..moveTo(c.dx, c.dy);
        for (int s = 1; s <= 4; s++) {
          final rr = r * (s / 4) * (0.4 + p);
          final perp = ((s.isEven ? 1 : -1) * 0.35 * r) * (j.next());
          path.lineTo(c.dx + math.cos(base) * rr - math.sin(base) * perp,
              c.dy + math.sin(base) * rr + math.cos(base) * perp);
        }
        canvas.drawPath(path, paint);
      }
      break;
    case CardElement.mineral:
      final paint = Paint()..color = color;
      for (int i = 0; i < k; i++) {
        final ang = (i / k) * 2 * math.pi + j.next() * 0.6;
        final d = r * (0.3 + 0.8 * p);
        final cx = c.dx + math.cos(ang) * d, cy = c.dy + math.sin(ang) * d;
        final sz = (3.0 * sizeUnit) * (1 - p * 0.5);
        final rot = j.next() * math.pi;
        final path = Path();
        for (int v = 0; v < 3; v++) {
          final va = rot + v * 2 * math.pi / 3;
          final px = cx + math.cos(va) * sz, py = cy + math.sin(va) * sz;
          v == 0 ? path.moveTo(px, py) : path.lineTo(px, py);
        }
        path.close();
        canvas.drawPath(path, paint);
      }
      break;
    case CardElement.organic:
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.4 * sizeUnit;
      for (int i = 0; i < k; i++) {
        final ang = (i / k) * 2 * math.pi + j.next() * 0.7;
        final d = r * (0.25 + 0.8 * p);
        final cx = c.dx + math.cos(ang) * d, cy = c.dy + math.sin(ang) * d;
        final leaf = (3.2 * sizeUnit) * (1 - p * 0.5);
        canvas.drawArc(
            Rect.fromCircle(center: Offset(cx, cy), radius: leaf),
            ang, math.pi, false, paint);
      }
      break;
  }
}
