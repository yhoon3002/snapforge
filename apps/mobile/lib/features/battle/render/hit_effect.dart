import 'dart:typed_data';
import 'dart:ui' show Color;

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
