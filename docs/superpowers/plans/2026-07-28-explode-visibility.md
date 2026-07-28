# 폭발 가시화 (렌더) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** explode 발동을 눈에 들어오게 — 진실 반경 링 + 원소 파티클 버스트(자산 재사용) + 코어 플래시.

**Architecture:** 렌더 전용 2태스크. T1=`hit_effect.dart` 원소 페인터를 `drawElementShape`로 추출(동작 불변 리팩터)+결정성 테스트. T2=`battle_game.dart` `_Burst` 확장+`_drawBursts` 3층 재작성. sim 무접촉(골든 자명 불변).

**Tech Stack:** Flutter Canvas(dart:ui), 기존 hit_effect/뷰포트/색캐시 재사용.

## Global Constraints

- sim·battle_controller 무접촉. 스폰 게이트(sim틱당 1회) 유지.
- 결정성: RNG 금지, 시드는 `hitSeed(id, id, tick)`.
- 반경 링 스크린 반경 = `BattleConfig.explodeRadius * vp.scaleAt(y)` (렌더 임의값 금지).
- 색 투명도는 `Color.withValues(alpha:)`.
- 완료 게이트: `flutter test` 전체 그린(271+).

---

### Task 1: `drawElementShape` 추출 (자산 재사용 리팩터)

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/hit_effect.dart` (스위치 본문 추출)
- Test: `apps/mobile/test/battle/hit_effect_test.dart` (그룹 추가)

**Interfaces:**
- Produces: `void drawElementShape(Canvas canvas, CardElement shape, Offset c, {required double r, required double p, required Color color, required double sizeUnit, required int particles, required int seed})` — r=최종 반경, p=진행 0..1, color=알파 적용된 최종색, sizeUnit=입자·굵기 단위(히트이펙트에선 `sc*scale`), particles=입자 수(전자는 3암 고정·mineral/organic/liquid/metal은 입자 수).
- `drawHitEffect` 시그니처 불변(위임).

- [ ] **Step 1: 실패 테스트 작성** — `hit_effect_test.dart`에 추가:

```dart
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
```

(파일 상단 import에 `dart:ui as ui`·`dart:typed_data`가 없으면 추가.)

- [ ] **Step 2: 실패 확인** — Run: `cd apps/mobile && flutter test test/battle/hit_effect_test.dart`
  Expected: FAIL "drawElementShape isn't defined"

- [ ] **Step 3: 추출 구현** — `hit_effect.dart`의 `drawHitEffect` 스위치 본문을 이동:

```dart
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
    // 기존 5케이스 본문 그대로 이동 — 치환 규칙:
    //   sc * scale → sizeUnit   (예: 1.6*sc*scale → 1.6*sizeUnit)
    //   e.seed → seed (j 생성은 위에서)
    // 케이스 내부 로직·상수·수식은 바이트 단위로 보존한다.
  }
}
```

`drawHitEffect`는 스위치 대신 위임:

```dart
void drawHitEffect(Canvas canvas, HitEffect e, BattleViewport vp) {
  final p = (e.age / HitEffect.life).clamp(0.0, 1.0);
  final a = (1 - p).clamp(0.0, 1.0);
  final sc = vp.scaleAt(e.y);
  final ground = vp.logicalToScreen(Vec2(e.x, e.y));
  final c = Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
  final scale = e.mult;
  drawElementShape(canvas, e.shape, c,
      r: kHitBaseRadius * sc * scale,
      p: p,
      color: e.color.withValues(alpha: a),
      sizeUnit: sc * scale,
      particles: kHitParticles + (scale >= 1.3 ? 3 : 0),
      seed: e.seed);
}
```

- [ ] **Step 4: 통과 확인** — Run: `flutter test test/battle/hit_effect_test.dart`
  Expected: 전부 PASS(기존 그룹 포함)

- [ ] **Step 5: Commit**

```bash
git add apps/mobile/lib/features/battle/render/hit_effect.dart apps/mobile/test/battle/hit_effect_test.dart
git commit -m "refactor(vfx): 원소 페인터 drawElementShape 추출 — 히트이펙트·폭발 공용 자산(동작 불변)"
```

---

### Task 2: `_Burst` 3층 폭발 버스트

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_Burst` 클래스·스폰 지점·`_drawBursts`)

**Interfaces:**
- Consumes: T1 `drawElementShape`, 기존 `_creatureColor`·`colorForElement`·`hitSeed`·`BattleConfig.explodeRadius`·`FieldSpriteGeometry.bodyMidY`(전부 기존 import).

- [ ] **Step 1: `_Burst` 확장**

```dart
/// 렌더 전용 explode 폭발 버스트: 진실 반경 링 + 원소 파티클 + 코어 플래시.
class _Burst {
  static const double duration = 0.55;
  final double x, y;
  final CardElement element;
  final Color color;
  final int seed;
  double age = 0;
  _Burst(this.x, this.y, this.element, this.color, this.seed);
}
```

- [ ] **Step 2: 스폰 지점 갱신** (removedThisStep ∩ explode — 게이트 불변)

```dart
for (final id in controller.removedThisStep()) {
  final e = prevSnap[id];
  if (e != null && e.effect == EffectId.explode) {
    _bursts.add(_Burst(e.pos.x, e.pos.y, e.element,
        _creatureColor[e.cardId] ?? colorForElement(e.element),
        hitSeed(id, id, controller.state.tick)));
  }
}
```

- [ ] **Step 3: `_drawBursts` 3층 재작성**

```dart
/// explode 3층: ①지면 진실 반경 링(BattleConfig.explodeRadius=AoE 그대로)
/// ②원소 파티클 버스트(drawElementShape 재사용·크리처색) ③초기 백열 코어 플래시.
/// 배율·α·duration은 렌더 상수(핫리로드 튜닝 대상, sim 무관).
void _drawBursts(Canvas canvas, BattleViewport vp) {
  for (final b in _bursts) {
    final prog = b.age / _Burst.duration;
    final a = (1 - prog).clamp(0.0, 1.0);
    final sc = vp.scaleAt(b.y);
    final ground = vp.logicalToScreen(Vec2(b.x, b.y));

    // ① 반경 링: 첫 35% ease-out 급팽창 → AoE 반경 유지·페이드 + 옅은 위험구역.
    final t = (prog / 0.35).clamp(0.0, 1.0);
    final ringR =
        BattleConfig.explodeRadius * sc * (0.3 + 0.7 * (1 - (1 - t) * (1 - t)));
    canvas.drawCircle(ground, ringR,
        Paint()..color = const Color(0xFFFF8A3D).withValues(alpha: a * 0.12));
    canvas.drawCircle(
        ground,
        ringR,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 3.0 * sc
          ..color = const Color(0xFFFF8A3D).withValues(alpha: a));

    // ② 원소 파티클(자산 재사용): 히트이펙트 대비 반경 2.6×·입자 +4·굵기 2.2×.
    final c = Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
    drawElementShape(canvas, b.element, c,
        r: kHitBaseRadius * sc * 2.6,
        p: prog,
        color: b.color.withValues(alpha: a),
        sizeUnit: sc * 2.2,
        particles: kHitParticles + 4,
        seed: b.seed);

    // ③ 코어 플래시: 첫 30% 백열 팝(발동 순간 시선 앵커).
    if (prog < 0.3) {
      final fa = 1 - prog / 0.3;
      canvas.drawCircle(
          c,
          kHitBaseRadius * sc * (0.8 + 1.2 * prog),
          Paint()..color = const Color(0xFFFFF3D6).withValues(alpha: 0.9 * fa));
    }
  }
}
```

- [ ] **Step 4: 전체 그린 확인** — Run: `cd apps/mobile && flutter test`
  Expected: 전부 PASS(골든 포함 — sim 무접촉이라 byte-identical 자명)

- [ ] **Step 5: Commit**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(vfx): 폭발 가시화 — 진실 반경 링 + 원소 파티클 버스트(자산 재사용) + 코어 플래시"
```

---

## Self-Review 결과

- 스펙 커버리지: 설계 1(추출)=T1, 2(_Burst)+3(3층)=T2, 불변 조건=Global Constraints. 갭 없음.
- 플레이스홀더: T1 Step 3 스위치 본문은 "바이트 단위 보존 이동"이 명세(치환 규칙 2줄 명시) — 기존 코드 145~175행이 원본이므로 재전사 생략이 안전(재타이핑이 오히려 드리프트 위험).
- 타입 일관성: `drawElementShape` 시그니처 T1 Produces = T2 Step 3 호출과 일치(named 8파라미터).
