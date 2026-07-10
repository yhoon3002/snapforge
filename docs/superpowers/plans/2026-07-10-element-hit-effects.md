# 원소별 히트이펙트 × 크리처색 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 타격 순간, 공격자 원소별 형태(금속=스파크 등 5종)의 임팩트 이펙트를 피격 지점에 띄우고 색은 공격자 크리처의 스프라이트 대표색으로 칠한다 — 전부 렌더 전용.

**Architecture:** 순수·테스트 가능한 로직(색 추출·시드·HitEffect 디스크립터·5형태 draw·cap)을 신규 `render/hit_effect.dart`(flame 무의존, 유닛 테스트 가능)에 두고, `render/battle_game.dart`는 배선만(캐시·스폰·리스트·draw 호출)한다. sim/`battle_controller.dart`/`EntitySnapshot`/`AttackEvent` **무변경** → 전투 골든 byte-identical.

**Tech Stack:** Flutter/Dart, Flame(FlameGame 렌더), dart:ui Canvas.

## Global Constraints
- **렌더 전용 / sim 무접촉.** `sim/`·`battle_controller.dart`·`EntitySnapshot`·`AttackEvent` 절대 수정 금지. 렌더는 기존 `attacksThisStep()`로 받은 (attackerId,targetId) + 엔티티 lookup + 순수함수만. `test/battle/battle_golden_test.dart` 및 전 `test/battle/*` **무수정 그린**.
- **상성 단일 소스 = `elementMultiplier(attacker, defender)`**([card_element.dart:6]). 1.3/0.8 **하드코딩 금지** — 반드시 이 함수 호출.
- **⭐ 색 추출은 결정적.** `dominantColorFromRgba`는 같은 bytes→항상 같은 Color: 고정 row-major 순서·고정 stride·정수 버킷·인덱스 tie-break, RNG/부동소수-누적/맵순회 의존 없음.
- **명시적 staging.** 각 태스크는 그 태스크 파일만 `git add`. **`git add -A` 금지.** 미커밋 `apps/mobile/lib/data/card_gen_service.dart`(로컬 튜널 URL)는 **절대 건드리거나 스테이지하지 말 것.**
- **spec의 "battle_game.dart 국소" 완화(의도적):** 결정성/시드 **테스트 가능성**(spec 명시 요구)을 위해 순수 함수·디스크립터는 `hit_effect.dart`로 분리. 배선은 battle_game.dart. (사용자 태스크 분해가 "순수 로직 테스트 가능한 부분 분리"를 승인.)
- **작업 디렉터리:** `apps/mobile`. 테스트: `flutter test <path>`. 정적분석: `flutter analyze`.
- 커밋 메시지 끝에: `Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>`
- 브랜치 `feat/element-hit-effects`(이미 체크아웃).

## File Structure
| 파일 | 태스크 | 책임 |
|------|-------|------|
| `apps/mobile/lib/features/battle/render/hit_effect.dart` | T1·T2 | 순수: `dominantColorFromRgba`·`hitSeed`·`enforceHitCap`·`HitEffect`·`drawHitEffect`(5형태)·튜닝상수 |
| `apps/mobile/lib/features/battle/render/battle_game.dart` | T1·T3·T4 | 배선: `_creatureColor` 추출·`_hitEffects`·스폰 2사이트 교체·`_Spark` 제거·상성 |
| `apps/mobile/test/battle/hit_effect_test.dart` | T1·T2 | 색 결정성·시드·cap·상성 스케일 유닛 테스트 |

의존 순서: **T1 → T2 → T3 → T4.**

---

### Task 1: 크리처 색 추출 (`dominantColorFromRgba` + `_creatureColor` 캐시)

**Files:**
- Create: `apps/mobile/lib/features/battle/render/hit_effect.dart`
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (onLoad ~L56-88, onRemove ~L90-105, 필드 ~L50)
- Test: `apps/mobile/test/battle/hit_effect_test.dart`

**Interfaces:**
- Produces: `Color? dominantColorFromRgba(Uint8List rgba, int width, int height)` (RGBA8888 row-major, 불투명 픽셀 없으면 null). `BattleGame._creatureColor: Map<String,Color>`.

- [ ] **Step 1: 실패 테스트 작성**

Create `apps/mobile/test/battle/hit_effect_test.dart`:
```dart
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
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/hit_effect_test.dart`
Expected: FAIL — `hit_effect.dart` 없음(compile error: Target of URI doesn't exist).

- [ ] **Step 3: `hit_effect.dart` 생성 (색 함수만)**

Create `apps/mobile/lib/features/battle/render/hit_effect.dart`:
```dart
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
```

- [ ] **Step 4: 색 테스트 그린**

Run: `cd apps/mobile && flutter test test/battle/hit_effect_test.dart`
Expected: PASS (3 tests).

- [ ] **Step 5: battle_game 배선 — `_creatureColor` 추출**

`battle_game.dart` import 추가(상단, 다른 import 근처):
```dart
import 'hit_effect.dart';
```
필드 추가(`_artCache` 선언 근처, ~L50):
```dart
  final Map<String, Color> _creatureColor = {}; // cardId→대표색(onLoad 1회, 인세션)
```
`onLoad()`에서 `_artCache[c.id] = frame.image;` **바로 다음 줄**에 추출 추가:
```dart
        _artCache[c.id] = frame.image;
        try {
          final bd = await frame.image
              .toByteData(format: ui.ImageByteFormat.rawRgba);
          if (bd != null) {
            final col = dominantColorFromRgba(
                bd.buffer.asUint8List(), frame.image.width, frame.image.height);
            if (col != null) _creatureColor[c.id] = col; // null→ 폴백(미저장)
          }
        } catch (_) {/* 추출 실패 → colorForElement 폴백 */}
```
`onRemove()`에 clear 추가(`_attackCache.clear();` 다음):
```dart
    _creatureColor.clear();
```

- [ ] **Step 6: 전 battle 스위트 회귀(무영향 확인) + analyze**

Run: `cd apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/render/`
Expected: PASS 전부(색 추출은 아직 아무도 안 씀 = 무영향), analyze 클린.

- [ ] **Step 7: Commit**
```bash
git add apps/mobile/lib/features/battle/render/hit_effect.dart \
        apps/mobile/lib/features/battle/render/battle_game.dart \
        apps/mobile/test/battle/hit_effect_test.dart
git commit -m "feat(battle): 크리처 dominant color 결정적 추출 + _creatureColor 캐시(온로드)"
```

---

### Task 2: HitEffect 코어 (디스크립터 + 시드 + cap + 5형태 draw)

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/hit_effect.dart` (추가)
- Test: `apps/mobile/test/battle/hit_effect_test.dart` (추가)

**Interfaces:**
- Consumes: `dominantColorFromRgba`(T1).
- Produces: `class HitEffect{CardElement shape; Color color; double x,y,mult; int seed; double age; static const life}` · `int hitSeed(int a,int t,int tick)` · `void enforceHitCap(List<HitEffect> l, int cap)` · `void drawHitEffect(Canvas c, HitEffect e, BattleViewport vp)` · const `kHitCap`.

- [ ] **Step 1: 실패 테스트 추가**

`test/battle/hit_effect_test.dart` 상단 import에 추가:
```dart
import 'package:snapforge/data/models/card_element.dart';
```
`main()`의 마지막 group 뒤에 추가:
```dart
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
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/hit_effect_test.dart`
Expected: FAIL — `HitEffect`/`hitSeed`/`enforceHitCap` 미정의.

- [ ] **Step 3: hit_effect.dart에 코어 추가**

`hit_effect.dart` import를 교체(맨 위):
```dart
import 'dart:math' as math;
import 'dart:typed_data';
import 'dart:ui';

import '../../../data/models/card_element.dart';
import '../sim/vec2.dart';
import 'battle_viewport.dart';
import 'field_sprite_geometry.dart';
```
(주의: `Color`는 `dart:ui`에 포함 — 기존 `show Color`를 위 전체 import로 대체.)

상수·코어를 파일 끝에 추가:
```dart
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
/// vp 투영은 _drawSparks(구)와 동일 규약(bodyMidY 앵커).
void drawHitEffect(Canvas canvas, HitEffect e, BattleViewport vp) {
  final p = (e.age / HitEffect.life).clamp(0.0, 1.0);
  final a = (1 - p).clamp(0.0, 1.0);
  final sc = vp.scaleAt(e.y);
  final ground = vp.logicalToScreen(Vec2(e.x, e.y));
  final c = Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
  final scale = e.mult; // 위계: 0.8/1.0/1.3
  final r = kHitBaseRadius * sc * scale;
  final color = e.color.withValues(alpha: a);
  final j = _Jitter(e.seed);
  final k = kHitParticles + (scale >= 1.3 ? 3 : 0); // 상성 시 입자 추가(위계)
  switch (e.shape) {
    case CardElement.metal:
      final paint = Paint()
        ..color = color
        ..strokeWidth = 1.6 * sc * scale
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
            (2.4 * sc * scale) * (1 - p * 0.6), paint);
      }
      break;
    case CardElement.electronic:
      final paint = Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5 * sc * scale;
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
        final sz = (3.0 * sc * scale) * (1 - p * 0.5);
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
        ..strokeWidth = 1.4 * sc * scale;
      for (int i = 0; i < k; i++) {
        final ang = (i / k) * 2 * math.pi + j.next() * 0.7;
        final d = r * (0.25 + 0.8 * p);
        final cx = c.dx + math.cos(ang) * d, cy = c.dy + math.sin(ang) * d;
        final leaf = (3.2 * sc * scale) * (1 - p * 0.5);
        canvas.drawArc(
            Rect.fromCircle(center: Offset(cx, cy), radius: leaf),
            ang, math.pi, false, paint);
      }
      break;
  }
}
```

- [ ] **Step 4: 코어 테스트 그린**

Run: `cd apps/mobile && flutter test test/battle/hit_effect_test.dart && flutter analyze lib/features/battle/render/hit_effect.dart`
Expected: PASS(색+시드+cap+필드) · analyze 클린.

- [ ] **Step 5: Commit**
```bash
git add apps/mobile/lib/features/battle/render/hit_effect.dart \
        apps/mobile/test/battle/hit_effect_test.dart
git commit -m "feat(battle): HitEffect 디스크립터 + 결정적 시드 + cap + 원소 5형태 draw"
```

---

### Task 3: 스폰 배선 + `_Spark` 완전 제거 (⭐ 골든 byte-identical · grep 0)

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (필드·update spawn ~L133-197·render ~L229·`_drawSparks`·`_Spark`·`_Projectile`)

**Interfaces:**
- Consumes: `HitEffect`·`hitSeed`·`enforceHitCap`·`drawHitEffect`·`kHitCap`(T2), `_creatureColor`(T1).
- Produces: `_hitEffects: List<HitEffect>`, `_pushHit(HitEffect)`, `_drawHitEffects`. `_Projectile.hit: HitEffect`.

> 이 태스크는 **mult=1.0 고정**(중립)으로 스폰한다. 상성 확대는 T4. 이 분리로 "스폰 배선이 렌더 상태만 만짐(골든 무변)"을 T3에서 독립 증명.

- [ ] **Step 1: 필드 교체 — `_sparks` 삭제, `_hitEffects` 추가**

`battle_game.dart`에서 `final List<_Spark> _sparks = []; // 임팩트 스파크` 줄을 삭제하고 그 자리에:
```dart
  final List<HitEffect> _hitEffects = []; // 원소별 타격 이펙트(전역 cap)
```

- [ ] **Step 2: `_Projectile`에 hit 필드 캐리**

`_Projectile` 클래스(파일 하단)를 교체:
```dart
/// 렌더 전용 투사체(구조물 발사). 머즐→타깃 비행 후 도착 시 히트이펙트.
class _Projectile {
  static const double travel = 0.16; // 초
  final double sx, sy, tx, ty;
  final Color color; // 투사체 글로우 색(기존)
  final HitEffect hit; // 도착 시 스폰할 히트이펙트(attacker 정보 캐리)
  double age = 0;
  _Projectile(this.sx, this.sy, this.tx, this.ty, this.color, this.hit);
  double get t => (age / travel).clamp(0.0, 1.0);
  bool get done => age >= travel;
}
```

- [ ] **Step 3: 스폰 사이트 교체 (근접 152 · 원거리 146)**

`update()`의 attacksThisStep 루프(현 ~L138-155)에서 히트이펙트를 구성해 스폰. 블록을 교체:
```dart
      for (final ev in controller.attacksThisStep()) {
        final atk = snap[ev.attackerId] ?? prevSnap[ev.attackerId];
        if (atk == null) continue;
        final tgt = snap[ev.targetId] ?? prevSnap[ev.targetId];
        if (!atk.isStructure) _attackPose[ev.attackerId] = _AttackPose();
        if (tgt == null) {
          if (!firesProjectile(atk)) _strikes[ev.attackerId] = _Strike();
          continue;
        }
        final hit = HitEffect(
          shape: atk.element,
          color: _creatureColor[atk.cardId] ?? colorForElement(atk.element),
          x: tgt.pos.x, y: tgt.pos.y,
          mult: 1.0, // T4에서 elementMultiplier로 교체(위계)
          seed: hitSeed(ev.attackerId, ev.targetId, controller.state.tick),
        );
        if (firesProjectile(atk)) {
          _projectiles.add(_Projectile(
              atk.pos.x, atk.pos.y, tgt.pos.x, tgt.pos.y,
              colorForElement(atk.element), hit)); // 투사체 글로우는 원소색 유지
        } else {
          _strikes[ev.attackerId] = _Strike();
          _pushHit(hit); // 근접 즉시 임팩트
        }
      }
```

- [ ] **Step 4: 원거리 도착 스폰 + 에이징 교체**

`update()`의 에이징 블록에서 `_projectiles` 루프의 도착 처리(현 L189-197)를 교체:
```dart
    for (final p in _projectiles) {
      p.age += dt;
      if (p.done) _pushHit(p.hit); // 도착 임팩트(캐리한 히트이펙트)
    }
    _projectiles.removeWhere((p) => p.done);
    for (final h in _hitEffects) {
      h.age += dt;
    }
    _hitEffects.removeWhere((h) => h.age >= HitEffect.life);
```
그리고 `_pushHit` 메서드 추가(클래스 내 아무 곳, 예: update 아래):
```dart
  void _pushHit(HitEffect h) {
    _hitEffects.add(h);
    enforceHitCap(_hitEffects, kHitCap);
  }
```

- [ ] **Step 5: render() 디스패치 교체 + `_drawSparks`/`_Spark` 제거**

`render()`에서 `_drawSparks(canvas, vp);`(L229)를 교체:
```dart
    _drawHitEffects(canvas, vp);
```
`_drawSparks` 메서드 전체(현 L435-451)를 삭제하고 그 자리에:
```dart
  void _drawHitEffects(Canvas canvas, BattleViewport vp) {
    for (final h in _hitEffects) {
      drawHitEffect(canvas, h, vp);
    }
  }
```
`_Spark` 클래스(파일 하단, `static const double duration = 0.22;` 보유)를 **완전 삭제**.

- [ ] **Step 6: ⭐ `_Spark` 참조 0 확인**

Run: `cd apps/mobile && grep -rn '_Spark\b\|_sparks\|_drawSparks' lib/`
Expected: **출력 없음(0건)** — dead code 미잔존.

- [ ] **Step 7: ⭐ 골든 byte-identical + 전 battle 스위트 + analyze**

Run: `cd apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/`
Expected: **PASS 전부** — 특히 `battle_golden_test.dart`·`sim_purity_test.dart`·`battle_vfx_signals_test.dart` **무수정 그린**(렌더 상태만 변경 = sim 골든 불변 증명).

- [ ] **Step 8: Commit**
```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(battle): 히트이펙트 스폰 배선(근접·원거리 도착)+_Spark 완전 제거(골든 불변)"
```

---

### Task 4: 상성 확대 (`elementMultiplier` 단일 소스 · 위계)

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (import + 스폰 mult)

**Interfaces:**
- Consumes: `elementMultiplier`([card_element.dart:6]), `HitEffect.mult`(스케일 소스, T2 draw가 이미 사용).

- [ ] **Step 1: import 추가 + mult 교체**

`battle_game.dart` import에 추가(다른 import 근처):
```dart
import '../../../data/models/card_element.dart' show elementMultiplier;
```
T3에서 넣은 `mult: 1.0, // T4에서 ...` 줄을 교체:
```dart
          mult: elementMultiplier(atk.element, tgt.element),
```

- [ ] **Step 2: ⭐ 하드코딩 금지 확인**

Run: `cd apps/mobile && grep -n '1\.3\|0\.8' lib/features/battle/render/battle_game.dart lib/features/battle/render/hit_effect.dart | grep -iv 'scale >= 1.3'`
Expected: 상성 배수 1.3/0.8 **하드코딩 없음**(있으면 `elementMultiplier`로 대체). (draw의 `scale >= 1.3` 위계 임계는 배수 판정이 아니라 스케일 비교이므로 허용 — grep에서 제외됨.)

- [ ] **Step 3: 상성 스케일 계약 테스트(순수)**

`test/battle/hit_effect_test.dart`에 추가:
```dart
  group('상성 위계 (elementMultiplier 단일 소스)', () {
    test('super/neutral/weak → 1.3/1.0/0.8 (HitEffect.mult 소스)', () {
      // 금속>유기물(super), 금속vs금속(neutral), 유기물vs금속(weak)
      expect(elementMultiplier(CardElement.metal, CardElement.organic), 1.3);
      expect(elementMultiplier(CardElement.metal, CardElement.metal), 1.0);
      expect(elementMultiplier(CardElement.organic, CardElement.metal), 0.8);
    });
  });
```
(import에 이미 `card_element.dart` 있음 — 없으면 추가.)

- [ ] **Step 4: 그린 + 골든 재확인 + analyze**

Run: `cd apps/mobile && flutter test test/battle/ && flutter analyze lib/features/battle/`
Expected: PASS 전부(골든 여전히 불변 — mult는 렌더 draw 스케일만 바꿈, sim 무관).

- [ ] **Step 5: Commit**
```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart \
        apps/mobile/test/battle/hit_effect_test.dart
git commit -m "feat(battle): 히트이펙트 상성 위계(elementMultiplier 단일소스·평타小 상성大)"
```

---

## Self-Review (완료)
**Spec 커버리지:** A(5형태 draw)=T2 ✓ · B(dominant 추출 결정적+캐시+재생성자동갱신)=T1 ✓ · C(엔티티 lookup+elementMultiplier 단일소스, sim무변경)=T3·T4 ✓ · D(수명 0.25·틱게이트기존·cap·시드)=T2·T3 ✓ · E(골든 byte-identical)=T3 게이트 ✓ · `_Spark` 제거=T3 ✓ · 팝 비대칭=비목표(코드 무변경, spec 백로그).

**⭐ 체크포인트↔태스크:** 색 결정성=T1 Step1·4 / `_Spark` grep 0=T3 Step6 / 골든 byte-identical=T3 Step7 / cap oldest-drop=T2(enforceHitCap 테스트).

**타입 일관성:** `HitEffect`(shape·color·x·y·mult·seed·age·life) T2 정의 → T3 생성·T4 mult 교체 일관. `dominantColorFromRgba(Uint8List,int,int)→Color?` T1↔battle_game onLoad 일치. `_Projectile(...,color,hit)` T3 생성자↔스폰 일치. `enforceHitCap(list,cap)`·`kHitCap` 일관.

**Placeholder 스캔:** 없음(전 스텝 실제 코드). 튜닝 상수(kHitBaseRadius·kHitParticles·kHitCap·life)는 구체 기본값 부여(핫리로드 조정 대상, 플레이스홀더 아님).

## 실행 핸드오프
- **권장: Subagent-Driven** — T당 fresh 서브에이전트 + 2단계 리뷰, ⭐ 체크포인트를 리뷰 게이트로.
- 전제: `cd apps/mobile && flutter test`(Flutter 3.32.5). 렌더 픽셀 미감은 기기 핫리로드 튜닝(코드 계약만 검증).
- 완료 후 기기 검증: **색 특징적 물체 1개**로 촬영 → P2 Step B(신규 인식 색 채택) 동시 해소(히트이펙트 색=크리처 dominant → "인식 색 + 이펙트 색" 한 번에 확인).
