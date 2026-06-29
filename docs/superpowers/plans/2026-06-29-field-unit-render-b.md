# 필드 유닛 렌더 B Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 전투 필드의 유닛 빌보드를 "중앙 크롭 원형 토큰"에서 "발밑 앵커 전신 스프라이트 + 2상태 의사 워크"로 바꾼다 — 렌더 전용.

**Architecture:** 모든 변경은 `battle_game.dart` 그리기 경로에 국한. 세로 앵커(feet/bodyMid/top)를 순수 헬퍼 `FieldSpriteGeometry` 한 곳에 모아 좌표 산수를 단위 테스트로 고정한 뒤, 스프라이트 de-crop → 모션 → 13개 오버레이를 그 헬퍼로 순차 이관한다. sim·결정성·생성 파이프라인은 건드리지 않는다.

**Tech Stack:** Flutter `dart:ui` Canvas, 기존 `BattleViewport`(퍼스펙티브 좌표 단일 소스), `flutter_test`.

## Global Constraints

- **렌더 전용**: `sim/`·`battle_controller`의 상태 전이·스냅샷 덤프·결정성 무변경. 기존 `test/battle/*` 시뮬 골든·리플레이·순수성·effects 테스트는 **수정 없이 전부 그린**(회귀 게이트).
- **변경 파일은 단 둘**: 신규 `apps/mobile/lib/features/battle/render/field_sprite_geometry.dart`(+테스트), 수정 `apps/mobile/lib/features/battle/render/battle_game.dart`. 그 외 무변경.
- **구조물(`isStructure`=타워/킹) 무변경**: de-crop·모션은 유닛(`!isStructure`)만. 구조물 분기는 현 코드 그대로.
- **좌표/깊이 단일 소스**: `BattleViewport.logicalToScreen`/`scaleAt` 재사용. 새 퍼스펙티브 상수 금지.
- **공통 기하**: 높이 `H = 3r`(모든 유닛 동일, `r = 14·scaleAt(y)`), `feetY=ground.dy`, `bodyMidY=ground.dy−1.5r`, `topY=ground.dy−3r`. 종횡비는 가로 W만.
- **소유자색(정확값)**: 나 `0xFFEF9F27`, 적 `0xFFD85A30`.
- **수치는 핫리로드 튜닝 상수**: 진폭·주기·임계값·클램프·크기는 named const로.
- **위상 desync**: idle·walk·sway 모든 오실레이터가 `e.id·_kPhaseStep` 항 포함(군무 방지).
- 커밋은 **명시적 staging**만(`git add <경로>`, `add -A` 금지). dev 파일(card_gen_service.dart 터널 URL·coverage·battle-phase1-spec.md)은 미커밋 유지.

---

### Task 1: 순수 앵커 헬퍼 `FieldSpriteGeometry` + 단위 테스트

좌표 산수만 담은 순수 헬퍼. 13개 오버레이가 전부 이걸 호출하므로, 이 테스트가 "앵커 자체가 틀린" 회귀를 잡는다.

**Files:**
- Create: `apps/mobile/lib/features/battle/render/field_sprite_geometry.dart`
- Test: `apps/mobile/test/battle/field_sprite_geometry_test.dart`

**Interfaces:**
- Produces:
  - `FieldSpriteGeometry.feetY(Offset ground) → double`
  - `FieldSpriteGeometry.bodyMidY(Offset ground, double r) → double`
  - `FieldSpriteGeometry.topY(Offset ground, double r) → double`
  - `FieldSpriteGeometry.spriteRect(Offset ground, double r, {required double imgW, required double imgH, double bob = 0, double sway = 0}) → Rect`
  - consts: `heightFactor=3.0`, `midFactor=1.5`, `minWFactor=2.0`, `maxWFactor=5.0`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/battle/field_sprite_geometry_test.dart`:
```dart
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
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/field_sprite_geometry_test.dart`
Expected: FAIL — `field_sprite_geometry.dart` 없음(컴파일 에러).

- [ ] **Step 3: 헬퍼 구현**

`apps/mobile/lib/features/battle/render/field_sprite_geometry.dart`:
```dart
import 'dart:ui';

/// 필드 유닛 스프라이트의 발밑 앵커 기하(렌더 전용·순수).
///
/// 높이 H = [heightFactor]·r 로 모든 유닛 공통 → feet/bodyMid/top 단일 기준.
/// 종횡비는 가로 W만 바꾼다. sim·결정성 무관. 좌표 산수만 담아 단위 테스트로
/// 회귀를 보장한다(오버레이가 이 헬퍼를 쓰는지는 수동 검증).
class FieldSpriteGeometry {
  FieldSpriteGeometry._();

  static const double heightFactor = 3.0; // H = 3r (Medium 시작값)
  static const double midFactor = 1.5; // bodyMid = ground - 1.5r (= H/2)
  static const double minWFactor = 2.0; // W ∈ [2r, 5r]
  static const double maxWFactor = 5.0;

  /// 접지점 y — 베이스 링·그림자·healAura 글로우.
  static double feetY(Offset ground) => ground.dy;

  /// 몸통 중앙 y — 임팩트/투사체/버스트/실드 등 교전 VFX.
  static double bodyMidY(Offset ground, double r) =>
      ground.dy - midFactor * r;

  /// 머리 위 y — HP바·데미지 숫자 기점.
  static double topY(Offset ground, double r) => ground.dy - heightFactor * r;

  /// 발밑 앵커 스프라이트 사각형. 종횡비 보존 + W 클램프 + 치수 가드.
  /// [bob]>0 = 위로 들림(세로), [sway] = 가로 흔들림.
  /// 베이스 링은 이걸 안 쓴다(지면 고정).
  static Rect spriteRect(
    Offset ground,
    double r, {
    required double imgW,
    required double imgH,
    double bob = 0,
    double sway = 0,
  }) {
    final h = heightFactor * r;
    final aspect = (imgW > 0 && imgH > 0) ? imgW / imgH : 1.0;
    final w = (h * aspect).clamp(minWFactor * r, maxWFactor * r).toDouble();
    return Rect.fromLTWH(ground.dx - w / 2 + sway, ground.dy - h - bob, w, h);
  }
}
```

- [ ] **Step 4: 통과 확인**

Run: `cd apps/mobile && flutter test test/battle/field_sprite_geometry_test.dart`
Expected: PASS (6 tests).

- [ ] **Step 5: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/field_sprite_geometry.dart \
        apps/mobile/test/battle/field_sprite_geometry_test.dart
git commit -m "feat(field-render-b): 순수 앵커 헬퍼 FieldSpriteGeometry + 단위 테스트"
```

---

### Task 2: de-crop 스프라이트 + 소유자 베이스 링 (유닛 분기 분리)

`_drawEntities`를 구조물/유닛 분기로 가른다. 구조물 = 현 코드 그대로. 유닛 = 발밑 앵커 전신 스프라이트(크롭 제거) + 소유자 베이스 타원링 + 기존 idle bob 유지. HP바·폴백 아이콘은 옛 위치 유지(T4·T5에서 이관).

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_drawEntities` 235-268, 신규 `_drawSpriteFullBody`·`_drawOwnerBase`, 파일 상수 블록)

**Interfaces:**
- Consumes: `FieldSpriteGeometry.spriteRect` (Task 1)
- Produces: 유닛 분기 안의 idle `bob`/`phase` 지역값(Task 3가 walk·sway를 여기에 가산), `_drawOwnerBase`/`_drawSpriteFullBody` 메서드

- [ ] **Step 1: import + 튜닝 상수 추가**

`battle_game.dart` 상단 import에 추가:
```dart
import 'field_sprite_geometry.dart';
```
파일 상수 블록(클래스 위 또는 기존 상수 근처):
```dart
// ── 필드 유닛 렌더 B 튜닝 상수(렌더 전용·핫리로드) ──
const double _kIdleOmega = 3.0; // idle bob 각속도(기존값 유지)
const double _kIdleAmp = 3.0; // idle bob 진폭(기존값 유지)
const double _kPhaseStep = 0.7; // id별 위상 desync(기존값 유지) — 군무 방지
```

- [ ] **Step 2: `_drawEntities` 루프 본문을 구조물/유닛 분기로 교체**

현재 235-268의 루프 본문(`for (final e in drawn) { ... }` 내부, `final ground` 계산 직후부터 `_drawHpBar` 까지)을 아래로 교체. (`lx/ly`·`strike` 잽 오프셋·`ground`·`sc`·`r` 계산은 그대로 두고, 그 아래만 교체.)
```dart
      final ground = vp.logicalToScreen(Vec2(lx, ly));
      final sc = vp.scaleAt(ly);
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      _drawShadow(canvas, ground, r); // 그림자 지면 고정
      final color =
          damaged.contains(e.id) ? Colors.white : colorForElement(e.element);
      final card = cardLookup[e.cardId];
      final art = card != null ? _artCache[card.id] : null;

      if (e.isStructure) {
        // 구조물(타워/킹): 기존 빌보드 경로 유지(무변경).
        final bill = Offset(ground.dx, ground.dy - r * 1.6);
        _drawBillboard(canvas, bill, r, color, true, e.owner);
        if (art != null) {
          _drawArtImage(canvas, art, bill, r);
        } else {
          final icon = card?.icon ?? (e.isKing ? Icons.castle : Icons.shield);
          _drawIcon(canvas, icon, bill, r, Colors.white);
        }
        _drawHpBar(canvas, bill, r, e.hp, e.maxHp);
      } else {
        // 유닛: 발밑 앵커 전신 스프라이트 + 소유자 베이스 링.
        _drawOwnerBase(canvas, ground, r, e.owner);
        // idle bob(상시) — id별 위상 desync 유지(군무 방지).
        final bob = math.sin(_elapsed * _kIdleOmega + e.id * _kPhaseStep) *
            _kIdleAmp *
            sc;
        if (art != null) {
          final rect = FieldSpriteGeometry.spriteRect(ground, r,
              imgW: art.width.toDouble(), imgH: art.height.toDouble(), bob: bob);
          _drawSpriteFullBody(canvas, art, rect);
        } else {
          // 폴백 아이콘: 옛 토큰 위치(T5에서 bodyMid로 이관).
          final icon = card?.icon ?? Icons.shield;
          _drawIcon(canvas, icon, Offset(ground.dx, ground.dy - r * 1.6 - bob),
              r, Colors.white);
        }
        // HP바: 옛 위치(T4에서 topY로 이관).
        _drawHpBar(canvas, Offset(ground.dx, ground.dy - r * 1.6 - bob), r,
            e.hp, e.maxHp);
      }
```

- [ ] **Step 3: 신규 드로우 메서드 2개 추가**

`battle_game.dart`에 추가(예: `_drawBillboard` 근처):
```dart
  /// 유닛 소유자 베이스 타원링(발밑 지면 고정). 디스크+링 대체.
  void _drawOwnerBase(Canvas canvas, Offset ground, double r, Owner owner) {
    final c = owner == Owner.me
        ? const Color(0xFFEF9F27)
        : const Color(0xFFD85A30);
    canvas.drawOval(
        Rect.fromCenter(center: ground, width: r * 2.2, height: r * 0.9),
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2.0
          ..color = c.withValues(alpha: 0.85));
  }

  /// 크롭 없는 전신 스프라이트(발밑 앵커 rect에 직접). 정사각 크롭·외곽 원 제거.
  void _drawSpriteFullBody(Canvas canvas, ui.Image img, Rect dst) {
    final src = Rect.fromLTWH(
        0, 0, img.width.toDouble(), img.height.toDouble());
    canvas.drawImageRect(img, src, dst, Paint());
  }
```

- [ ] **Step 4: 정적 분석 + 회귀 스위트**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: analyze 클린, `flutter test` 전부 PASS(시뮬 골든/순수성/스모크 불변).

- [ ] **Step 5: 수동 확인(핫리로드)**

홈 "전투 시작" → 유닛이 **발밑으로 서고**(원형 토큰 아님) 소유자색 발밑 링이 보이는지, 정지 시 idle bob 유지. 구조물은 그대로.

- [ ] **Step 6: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): de-crop 전신 스프라이트 + 소유자 베이스 링(유닛 분기)"
```

---

### Task 3: 2상태 의사 워크(idle bob + 이동 시 walk bob/sway)

이동 판정을 sim prev/current 틱 변위로 도출(렌더 전용 읽기), 이동 중에만 walk bob + 가로 sway를 idle에 가산. 전부 `e.id` 위상 desync.

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_drawEntities` 유닛 분기 + 루프 앞 sim 위치 맵 + 상수)

**Interfaces:**
- Consumes: `controller.state.entities`/`controller.prevState.entities`(각 `EntitySnapshot.id`·`.pos.x`·`.pos.y`), Task 2의 유닛 분기 `bob`/`phase`
- Produces: 유닛 분기의 `sway` 지역값(T4~T9에는 영향 없음 — 오버레이는 `ground` 기준)

- [ ] **Step 1: walk/sway 튜닝 상수 추가**

Task 2의 상수 블록에 추가:
```dart
const double _kWalkOmega = 8.0; // walk bob 각속도
const double _kWalkAmp = 2.5; // walk bob 추가 진폭
const double _kSwayOmega = 8.0; // sway 각속도
const double _kSwayAmp = 4.0; // sway 가로 진폭
const double _kSwayPhase = 1.5708; // bob↔sway 위상차(π/2)
const double _kMoveEps = 0.05; // 이동 판정 임계(틱당 논리 변위)
```

- [ ] **Step 2: 루프 앞에 sim 위치 맵 구축**

`_drawEntities`의 `final positions = ...` 다음 줄에 추가:
```dart
    // 이동 판정용 sim 틱 위치(prev/current). 렌더 전용 읽기 — sim 무변경.
    final curSim = {for (final e in controller.state.entities) e.id: e.pos};
    final prevSim = {for (final e in controller.prevState.entities) e.id: e.pos};
```

- [ ] **Step 3: 유닛 분기에 이동 판정 + walk/sway 가산**

Task 2의 유닛 분기에서 `final bob = math.sin(...) * _kIdleAmp * sc;` 줄을 아래로 교체하고, 스프라이트 호출에 `sway` 전달:
```dart
        // 이동 판정: sim prev/current 틱 위치차(틱당 변위 > 임계).
        final cur = curSim[e.id];
        final prv = prevSim[e.id];
        final moving = cur != null &&
            prv != null &&
            ((cur.x - prv.x) * (cur.x - prv.x) +
                    (cur.y - prv.y) * (cur.y - prv.y)) >
                _kMoveEps * _kMoveEps;
        final phase = e.id * _kPhaseStep; // 군무 방지(모든 오실레이터 공유)
        var bob = math.sin(_elapsed * _kIdleOmega + phase) * _kIdleAmp * sc;
        var sway = 0.0;
        if (moving) {
          bob += math.sin(_elapsed * _kWalkOmega + phase) * _kWalkAmp * sc;
          sway = math.sin(_elapsed * _kSwayOmega + phase + _kSwayPhase) *
              _kSwayAmp *
              sc;
        }
```
그리고 스프라이트 rect 호출을 `sway` 포함으로:
```dart
          final rect = FieldSpriteGeometry.spriteRect(ground, r,
              imgW: art.width.toDouble(),
              imgH: art.height.toDouble(),
              bob: bob,
              sway: sway);
```

- [ ] **Step 4: 정적 분석 + 회귀 스위트**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: analyze 클린, 전부 PASS.

- [ ] **Step 5: 수동 확인(핫리로드)**

이동하는 유닛이 좌우 sway+큰 bob(걷는 느낌), 정지 시 잔잔한 idle bob. **8장 군집이 동시에 흔들리지 않음**(위상 desync 확인).

- [ ] **Step 6: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): 2상태 의사 워크 — 이동 시 walk bob/sway(id 위상 desync)"
```

---

### Task 4: 오버레이 이관 — HP바 → topY

`_drawHpBar`를 바 상단 y를 명시 받도록 리팩터(구조물은 동일값 전달로 무변경), 유닛은 `topY` 기준.

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_drawHpBar` 428-435 + 두 호출처)

**Interfaces:**
- Consumes: `FieldSpriteGeometry.topY`
- Produces: `_drawHpBar(Canvas, double cx, double barTop, double r, double hp, double maxHp)`(시그니처 변경)

- [ ] **Step 1: `_drawHpBar` 시그니처를 바 상단 y 명시로 변경**

현재:
```dart
  void _drawHpBar(
      Canvas canvas, Offset c, double r, double hp, double maxHp) {
    final hpFrac = (maxHp <= 0 ? 0.0 : (hp / maxHp)).clamp(0.0, 1.0);
    final top = c.dy - r - 6;
    canvas.drawRect(Rect.fromLTWH(c.dx - r, top, r * 2, 3),
        Paint()..color = Colors.black54);
    canvas.drawRect(Rect.fromLTWH(c.dx - r, top, r * 2 * hpFrac, 3),
        Paint()..color = const Color(0xFF1D9E75));
  }
```
교체:
```dart
  void _drawHpBar(Canvas canvas, double cx, double barTop, double r,
      double hp, double maxHp) {
    final hpFrac = (maxHp <= 0 ? 0.0 : (hp / maxHp)).clamp(0.0, 1.0);
    canvas.drawRect(Rect.fromLTWH(cx - r, barTop, r * 2, 3),
        Paint()..color = Colors.black54);
    canvas.drawRect(Rect.fromLTWH(cx - r, barTop, r * 2 * hpFrac, 3),
        Paint()..color = const Color(0xFF1D9E75));
  }
```

- [ ] **Step 2: 구조물 호출처 — 동일 동작 보존**

구조물 분기의 `_drawHpBar(canvas, bill, r, e.hp, e.maxHp);` →
```dart
        _drawHpBar(canvas, bill.dx, bill.dy - r - 6, r, e.hp, e.maxHp);
```
(이전 `top = c.dy - r - 6`과 동일 → 픽셀 무변경.)

- [ ] **Step 3: 유닛 호출처 — topY 기준으로 이관**

유닛 분기의 `_drawHpBar(canvas, Offset(ground.dx, ground.dy - r * 1.6 - bob), r, e.hp, e.maxHp);` →
```dart
        _drawHpBar(canvas, ground.dx,
            FieldSpriteGeometry.topY(ground, r) - 6 - bob, r, e.hp, e.maxHp);
```

- [ ] **Step 4: 정적 분석 + 회귀 + 수동**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: PASS. 수동: HP바가 **머리 위**에 붙고 bob 따라 움직임(구조물 HP바는 그대로).

- [ ] **Step 5: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): HP바 앵커 → topY(머리 위), _drawHpBar 시그니처 명시화"
```

---

### Task 5: 오버레이 이관 — 폴백 아이콘 → bodyMid

생성아트 없는 유닛의 폴백 아이콘을 옛 토큰 중심에서 `bodyMidY`로.

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (유닛 분기 폴백 아이콘 호출)

**Interfaces:**
- Consumes: `FieldSpriteGeometry.bodyMidY`

- [ ] **Step 1: 폴백 아이콘 앵커 교체**

유닛 분기 `else` (art==null)의
```dart
          _drawIcon(canvas, icon, Offset(ground.dx, ground.dy - r * 1.6 - bob),
              r, Colors.white);
```
→
```dart
          _drawIcon(
              canvas,
              icon,
              Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, r) - bob),
              r,
              Colors.white);
```

- [ ] **Step 2: 정적 분석 + 회귀 + 수동**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: PASS. 수동: 아트 없는 유닛(목 데이터 일부)의 아이콘이 베이스 링 위 몸통 위치에 정합.

- [ ] **Step 3: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): 폴백 아이콘 앵커 → bodyMid"
```

---

### Task 6: 오버레이 이관 — 사망 고스트(유닛) → bodyMid

유닛 고스트 fade 앵커를 옛 `ground−1.6r`에서 `bodyMidY`로(구조물 고스트는 무변경).

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_drawGhosts` 279-300)

**Interfaces:**
- Consumes: `FieldSpriteGeometry.bodyMidY`

- [ ] **Step 1: 고스트 앵커 분기 교체**

`_drawGhosts`의
```dart
      final c = Offset(ground.dx, ground.dy - r * 1.6);
```
→
```dart
      final c = g.isStructure
          ? Offset(ground.dx, ground.dy - r * 1.6) // 구조물: 기존 유지
          : Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, r));
```

- [ ] **Step 2: 정적 분석 + 회귀 + 수동**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: PASS. 수동: 유닛 사망 시 페이드 잔상이 살아있던 몸통 높이에서 사라짐(머리/무릎 어긋남 없음).

- [ ] **Step 3: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): 사망 고스트(유닛) 앵커 → bodyMid"
```

---

### Task 7: 오버레이 이관 — 데미지 숫자 → topY 위 상승

떠오르는 데미지/회복 숫자 기점을 옛 `ground−22sc`에서 `topY`(유닛 r=14·sc 기준) 위로.

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_drawDamageNumbers` 333-354)

**Interfaces:**
- Consumes: `FieldSpriteGeometry.topY`

- [ ] **Step 1: 데미지 숫자 기점 교체**

`_drawDamageNumbers`의
```dart
      final c = Offset(ground.dx, ground.dy - 22 * sc - 26 * prog * sc); // 상승
```
→
```dart
      final r = 14 * sc; // 유닛 기준(데미지 숫자는 소스 타입 미보유 — 기존도 단일 근사)
      final c = Offset(ground.dx,
          FieldSpriteGeometry.topY(ground, r) - 6 * sc - 26 * prog * sc); // 상승
```

- [ ] **Step 2: 정적 분석 + 회귀 + 수동**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: PASS. 수동: 피해/회복 숫자가 캐릭터 **머리 위**에서 떠오름.

- [ ] **Step 3: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): 데미지 숫자 기점 → topY 위 상승"
```

---

### Task 8: 오버레이 이관 — 교전 VFX(스파크·투사체·버스트) → bodyMid

옛 `ground−14sc`(부유 토큰 중심 근사) 3곳을 전부 `bodyMidY`로. **세 군데 모두** 바꿔야 함(누락 검토).

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_drawSparks` 321, `_drawProjectiles` 308, `_drawBursts` 363)

**Interfaces:**
- Consumes: `FieldSpriteGeometry.bodyMidY`

- [ ] **Step 1: `_drawSparks` 앵커 교체**

```dart
      final c = Offset(ground.dx, ground.dy - 14 * sc);
```
→
```dart
      final c = Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
```

- [ ] **Step 2: `_drawProjectiles` 앵커 교체**

```dart
      final c = Offset(ground.dx, ground.dy - 14 * sc); // 빌보드 높이 근사
```
→
```dart
      final c =
          Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
```

- [ ] **Step 3: `_drawBursts` 앵커 교체**

```dart
      final c = Offset(ground.dx, ground.dy - 14 * sc);
```
→
```dart
      final c = Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
```

- [ ] **Step 4: 정적 분석 + 회귀 + 수동**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: PASS. 수동: 근접 스파크·구조물 투사체 도착·explode 버스트가 캐릭터 **몸통**에 붙음.

- [ ] **Step 5: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): 교전 VFX(스파크·투사체·버스트) 앵커 → bodyMid"
```

---

### Task 9: 오버레이 이관 — shield 버블 → bodyMid 감쌈

실드 버블을 유닛은 `bodyMidY` 중심·몸 감싸는 크기로(구조물은 기존 유지).

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` (`_drawShields` 389-404)

**Interfaces:**
- Consumes: `FieldSpriteGeometry.bodyMidY`

- [ ] **Step 1: 실드 중심/크기 분기 교체**

`_drawShields`의
```dart
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      final c = Offset(ground.dx, ground.dy - r * 1.6);
      canvas.drawCircle(
          c,
          r * 1.35,
```
→
```dart
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      final c = e.isStructure
          ? Offset(ground.dx, ground.dy - r * 1.6) // 구조물: 기존 유지
          : Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, r));
      final rad = e.isStructure ? r * 1.35 : r * 1.8; // 유닛: 전신 감쌈
      canvas.drawCircle(
          c,
          rad,
```

- [ ] **Step 2: 정적 분석 + 회귀 + 수동**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test`
Expected: PASS. 수동: shield 카드 배치 시 버블이 유닛 전신을 감쌈.

- [ ] **Step 3: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(field-render-b): shield 버블 → bodyMid 중심·전신 감쌈"
```

---

### Task 10: 완결성 게이트 — 누락 검토 + 전체 검증

스펙 §6 이관표의 모든 행이 처리됐는지 코드로 교차 확인(수동 핫리로드만으로는 누락을 못 잡으므로).

**Files:**
- 없음(검증 전용). 발견 시 해당 Task로 복귀.

- [ ] **Step 1: 유닛 경로에 옛 토큰 앵커 잔재가 없는지 grep**

```bash
cd apps/mobile
grep -n "ground.dy - 14 \* sc\|ground.dy - 22 \* sc\|- r \* 1.6" lib/features/battle/render/battle_game.dart
```
Expected: 남은 `- r * 1.6`/`- r*1.6`는 **구조물 분기/구조물 고스트/구조물 실드뿐**(유닛 경로엔 없음). `14 * sc`·`22 * sc` 옛 앵커는 0건. 유닛 경로에 잔존 시 → 해당 Task로 복귀.

- [ ] **Step 2: 스펙 §6 표 13행 체크리스트 대조**

스펙 [2026-06-29-field-unit-render-b-design.md](../specs/2026-06-29-field-unit-render-b-design.md) §6 각 행의 "새 앵커"가 실제 코드와 일치하는지 1:1 확인: 스프라이트(T2)·소유자(T2)·그림자(불변)·HP바(T4)·폴백(T5)·고스트(T6)·데미지숫자(T7)·스파크(T8)·투사체(T8)·버스트(T8)·실드(T9)·healAura(불변)·잽(불변)·선택링(없음).

- [ ] **Step 3: 전체 스위트 + 분석**

Run: `cd apps/mobile && flutter analyze && flutter test`
Expected: analyze 클린, **전부 PASS**(시뮬 골든·리플레이·순수성·effects·스모크 불변 — 회귀 게이트).

- [ ] **Step 4: 수동 종합 체크(스펙 §7)**

핫리로드 1판: ①발밑 정합 ②VFX가 몸통/머리에 붙음 ③이동 시 워크·정지 시 idle ④8장 군집 "군무" 없음 ⑤극단 비율 스프라이트 안 깨짐 ⑥소유자색 한눈 식별 ⑦구조물 무변경.

- [ ] **Step 5: (필요 시) 잔여 커밋**

검증 중 수정이 있었으면 해당 파일만 명시적 staging 후 커밋.

---

## Self-Review

**Spec coverage (§별 대조):**
- §2 불변식(렌더 전용·구조물 무변경·viewport 재사용) → Global Constraints + T2 구조물 분기 보존 + T10 회귀 게이트. ✓
- §3 공통 앵커(feet/bodyMid/top, H=3r) → T1 헬퍼 + 테스트. ✓
- §4 de-crop(크롭 제거·발밑 rect·W클램프·치수 가드·소유자 베이스링) → T1(spriteRect 가드) + T2(드로우). ✓
- §5 2상태 모션(이동판정 b·idle/walk/sway·위상 desync) → T3. ✓
- §6 오버레이 13행 이관 → T2(스프라이트·소유자)·T4(HP바)·T5(폴백)·T6(고스트)·T7(데미지숫자)·T8(스파크·투사체·버스트)·T9(실드); 불변(그림자·healAura·잽)·없음(선택링) 명시; T10 완결성 게이트. ✓
- §7 테스트(sim 불변·스모크·수동) → 각 Task Step + T10. ✓

**Placeholder scan:** TBD/TODO 없음. 모든 코드 스텝에 실제 코드 포함.

**Type consistency:** `FieldSpriteGeometry.{feetY,bodyMidY,topY,spriteRect}` 시그니처가 T1 정의와 T2~T9 호출에서 일치. `_drawHpBar` 시그니처 변경(T4)은 두 호출처(구조물·유닛) 모두 갱신. `_drawSpriteFullBody(Canvas, ui.Image, Rect)`·`_drawOwnerBase(Canvas, Offset, double, Owner)` T2 정의=사용 일치. 상수명(`_kIdleOmega` 등) T2/T3 도입=사용 일치.
