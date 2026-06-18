# 전투 사이클 E (풀 2.5D 비주얼) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. 본 사이클은 **inline 실행**(렌더 시각 튜닝 반복). E1은 TDD(테스트 가능), E2~E3은 빌드+`flutter run` 수동 튜닝. Steps use checkbox (`- [ ]`).

**Goal:** 평면 플레이스홀더 전투 렌더를 2.5D 룩으로 — 사다리꼴 퍼스펙티브 보드 + 그림자 깔린 아이콘 빌보드 + y 깊이 정렬 + idle bob + 사망 fade. sim·BattleState·결정성 무변경.

**Architecture:** `BattleViewport`를 가역 사다리꼴 퍼스펙티브 변환으로 교체(렌더·탭 공유 → 배치 탭 정합). `battle_game`이 깊이 정렬 빌보드+그림자를 그림. 사망 fade는 컨트롤러 `removedThisStep`(읽기 전용) + 렌더 고스트. idle bob은 아이콘만(그림자 지면 고정), 렌더 시간 기반. sim/HUD/어댑터 재사용.

**Tech Stack:** Flutter/Flame 렌더, 순수 Dart viewport, `flutter_test`.

설계: `docs/superpowers/specs/2026-06-18-battle-visual-cycle-e-design.md`. 경로는 `apps/mobile/` 기준. 브랜치: E1 시작 전 `feat/battle-visual-cycle-e`(현재 main).

---

## File Structure
- `render/battle_viewport.dart` — 퍼스펙티브 변환(가역) + `scaleAt(y)`.
- `render/battle_game.dart` — 퍼스펙티브 보드 + 깊이 정렬 아이콘 빌보드 + 그림자 + bob + fade 고스트(+lunge/flash 유지).
- `battle_controller.dart` — `removedThisStep()`.
- `battle_screen.dart` — 배치존 하이라이트(선택, 퍼스펙티브).
- 테스트: `test/battle/battle_viewport_test.dart`(왕복·깊이·사다리꼴), `battle_controller_test.dart`(removedThisStep).

---

## Task 1: 브랜치 생성

- [ ] **Step 1**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git checkout -b feat/battle-visual-cycle-e
git branch --show-current
```
Expected: `feat/battle-visual-cycle-e`

---

## Task 2 (E1): BattleViewport 퍼스펙티브 (TDD) — 탭 정합 확정

**Files:** Modify `lib/features/battle/render/battle_viewport.dart`, `test/battle/battle_viewport_test.dart`

- [ ] **Step 1: 왕복/깊이/사다리꼴 테스트로 교체**

`apps/mobile/test/battle/battle_viewport_test.dart` 전체 교체:
```dart
import 'dart:ui';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/render/battle_viewport.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';

void main() {
  test('왕복 가역: 내부·강·배치존경계·모서리(퍼스펙티브)', () {
    final vp = BattleViewport(screenSize: const Size(720, 1280));
    const pts = [
      Vec2(180, 320), // 강 중앙
      Vec2(180, 344), // 배치존(me) 경계 근처
      Vec2(180, 296), // 배치존(ai) 경계 근처
      Vec2(72, 400), // 좌 다리·me측
      Vec2(288, 240), // 우 다리·ai측
      Vec2(0, 0), // 모서리(먼/좌)
      Vec2(360, 0),
      Vec2(0, 640),
      Vec2(360, 640),
      Vec2(180, 640), // 근거리 중앙
    ];
    for (final p in pts) {
      final back = vp.screenToLogical(vp.logicalToScreen(p));
      expect(back.x, closeTo(p.x, 1e-6), reason: '$p');
      expect(back.y, closeTo(p.y, 1e-6), reason: '$p');
    }
  });

  test('깊이 스케일 단조: 먼 y가 더 작음', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    expect(vp.scaleAt(0), lessThan(vp.scaleAt(640)));
    expect(vp.scaleAt(100), lessThan(vp.scaleAt(500)));
  });

  test('보드 사다리꼴: 위(먼) 좁고 아래(가까운) 넓음', () {
    final vp = BattleViewport(screenSize: const Size(360, 640));
    final topL = vp.logicalToScreen(const Vec2(0, 0));
    final topR = vp.logicalToScreen(const Vec2(360, 0));
    final botL = vp.logicalToScreen(const Vec2(0, 640));
    final botR = vp.logicalToScreen(const Vec2(360, 640));
    expect(topR.dx - topL.dx, lessThan(botR.dx - botL.dx)); // 위가 좁음
    expect(topL.dy, lessThan(botL.dy)); // 위가 위쪽
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/battle/battle_viewport_test.dart`
Expected: FAIL (현재 선형 viewport엔 `scaleAt` 없음, 사다리꼴 단언 실패).

- [ ] **Step 3: 퍼스펙티브 viewport 구현**

`apps/mobile/lib/features/battle/render/battle_viewport.dart` 전체 교체:
```dart
import 'dart:ui';

import '../sim/battle_config.dart';
import '../sim/vec2.dart';

/// 논리 필드 ↔ 화면 **사다리꼴 퍼스펙티브** 변환(가역). 렌더는 logicalToScreen,
/// 탭 입력은 screenToLogical을 공유해 퍼스펙티브에서도 배치 탭 정합.
class BattleViewport {
  final Size screenSize;

  /// 먼 쪽(위) 폭/스케일 비율(0~1). 작을수록 원근 강함. 시작값(튜닝).
  static const double farScale = 0.6;
  static const double _margin = 0.04; // 화면 여백 비율

  late final double boardTop;
  late final double boardBottom;
  late final double centerX;
  late final double halfWidthNear; // 가까운(아래) 쪽 반폭

  BattleViewport({required this.screenSize}) {
    final w = screenSize.width;
    final h = screenSize.height;
    boardTop = h * _margin;
    boardBottom = h - h * _margin;
    centerX = w / 2;
    halfWidthNear = (w - 2 * w * _margin) / 2;
  }

  // 퍼스펙티브 보정: p(t)=a·t/(1+(a−1)t), 먼(t작음) 압축. 가역.
  double _p(double t) => farScale * t / (1 + (farScale - 1) * t);
  double _invP(double p) => p / (farScale * (1 - p) + p);
  double _rowScale(double p) => farScale + (1 - farScale) * p; // lerp(a,1,p)

  /// 근거리(아래) 기준 논리→화면 길이 배율.
  double get baseScale => halfWidthNear * 2 / BattleConfig.fieldW;

  Offset logicalToScreen(Vec2 v) {
    final t = (v.y / BattleConfig.fieldH).clamp(0.0, 1.0);
    final p = _p(t);
    final sy = boardTop + (boardBottom - boardTop) * p;
    final hw = halfWidthNear * _rowScale(p);
    final sx = centerX + (v.x / BattleConfig.fieldW - 0.5) * 2 * hw;
    return Offset(sx, sy);
  }

  Vec2 screenToLogical(Offset s) {
    final p =
        ((s.dy - boardTop) / (boardBottom - boardTop)).clamp(0.0, 1.0);
    final t = _invP(p);
    final hw = halfWidthNear * _rowScale(p);
    final x = ((s.dx - centerX) / (2 * hw) + 0.5) * BattleConfig.fieldW;
    return Vec2(x, t * BattleConfig.fieldH);
  }

  /// 깊이(y) 의존 스케일 — 멀수록 작음(빌보드/그림자 크기용).
  double scaleAt(double y) {
    final p = _p((y / BattleConfig.fieldH).clamp(0.0, 1.0));
    return baseScale * _rowScale(p);
  }

  /// 하위호환(깊이 무관). E2에서 scaleAt로 교체될 때까지 battle_game 컴파일 유지.
  double lengthToScreen(double logical) => logical * baseScale;
}
```

- [ ] **Step 4: 통과 + 전체 그린(앱 컴파일·스모크)**

Run: `cd apps/mobile && flutter test test/battle/battle_viewport_test.dart && flutter test && flutter analyze lib/features/battle`
Expected: viewport 3 tests PASS; 전체 PASS(기존 battle_screen/hud 스모크는 퍼스펙티브여도 빌드·렌더만 검증하므로 통과); analyze No issues. (battle_game은 아직 `lengthToScreen` 사용 — 컴파일 OK. 위치는 퍼스펙티브, 크기는 균일 → 일시적 룩, E2에서 정리.)

- [ ] **Step 5: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/render/battle_viewport.dart test/battle/battle_viewport_test.dart
git commit -m "feat(battle): BattleViewport 사다리꼴 퍼스펙티브(가역, scaleAt) — 탭 정합"
```

---

## Task 3 (E2): 퍼스펙티브 보드 + 깊이 정렬 아이콘 빌보드 + 그림자

**Files:** Modify `lib/features/battle/render/battle_game.dart`

- [ ] **Step 1: battle_game 렌더 교체**

`apps/mobile/lib/features/battle/render/battle_game.dart`의 `_drawField`와 `_drawEntities`를 아래로 교체(클래스 골격·`update`·`render`·`_drawIcon`·import는 유지하되 `_drawField`/`_drawEntities` 본문 교체). `render`는 기존대로 `final cs = canvasSize; final vp = BattleViewport(screenSize: Size(cs.x, cs.y)); _drawField(...); _drawEntities(...)` 호출.

`_drawField`(퍼스펙티브 보드 — 배경·강 띠·다리 쿼드):
```dart
  void _drawField(Canvas canvas, BattleViewport vp, double w, double h) {
    canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF0E1016));
    // 보드(잔디) 사다리꼴
    final board = Path()
      ..moveTo(vp.logicalToScreen(const Vec2(0, 0)).dx,
          vp.logicalToScreen(const Vec2(0, 0)).dy)
      ..lineTo(vp.logicalToScreen(const Vec2(BattleConfig.fieldW, 0)).dx,
          vp.logicalToScreen(const Vec2(BattleConfig.fieldW, 0)).dy)
      ..lineTo(
          vp.logicalToScreen(const Vec2(BattleConfig.fieldW, BattleConfig.fieldH)).dx,
          vp.logicalToScreen(const Vec2(BattleConfig.fieldW, BattleConfig.fieldH)).dy)
      ..lineTo(vp.logicalToScreen(const Vec2(0, BattleConfig.fieldH)).dx,
          vp.logicalToScreen(const Vec2(0, BattleConfig.fieldH)).dy)
      ..close();
    canvas.drawPath(board, Paint()..color = const Color(0xFF1B2436));
    // 강 띠(퍼스펙티브 쿼드)
    _fillQuad(
        canvas,
        const Vec2(0, BattleConfig.riverY - BattleField.riverHalf),
        const Vec2(BattleConfig.fieldW, BattleConfig.riverY + BattleField.riverHalf),
        vp,
        const Color(0x553A6EA5));
    // 다리 2칸
    for (final bx in BattleField.bridgesX) {
      _fillQuad(
          canvas,
          Vec2(bx - BattleField.bridgeHalfWidth, BattleConfig.riverY - 16),
          Vec2(bx + BattleField.bridgeHalfWidth, BattleConfig.riverY + 16),
          vp,
          const Color(0xFF6B5836));
    }
  }

  /// 논리 사각(좌상~우하)을 퍼스펙티브 쿼드로 채움.
  void _fillQuad(Canvas canvas, Vec2 tl, Vec2 br, BattleViewport vp, Color c) {
    final p = Path()
      ..moveTo(vp.logicalToScreen(Vec2(tl.x, tl.y)).dx,
          vp.logicalToScreen(Vec2(tl.x, tl.y)).dy)
      ..lineTo(vp.logicalToScreen(Vec2(br.x, tl.y)).dx,
          vp.logicalToScreen(Vec2(br.x, tl.y)).dy)
      ..lineTo(vp.logicalToScreen(Vec2(br.x, br.y)).dx,
          vp.logicalToScreen(Vec2(br.x, br.y)).dy)
      ..lineTo(vp.logicalToScreen(Vec2(tl.x, br.y)).dx,
          vp.logicalToScreen(Vec2(tl.x, br.y)).dy)
      ..close();
    canvas.drawPath(p, Paint()..color = c);
  }
```

`_drawEntities`(깊이 정렬 + 그림자 + 아이콘 빌보드, lunge/flash 유지):
```dart
  void _drawEntities(Canvas canvas, BattleViewport vp) {
    final positions = {for (final r in controller.renderEntities()) r.id: r};
    final damaged = controller.damagedThisStep();
    // 보간 위치 보유 + 메타 결합, 논리 y 오름차순(먼 것 먼저)
    final drawList = <(EntitySnapshot, double, double)>[];
    for (final e in controller.state.entities) {
      final r = positions[e.id];
      if (r == null) continue;
      drawList.add((e, r.x, r.y));
    }
    drawList.sort((a, b) => a.$3.compareTo(b.$3));
    for (final (e, lxRaw, lyRaw) in drawList) {
      // lunge: attacking이면 facing 방향 돌출
      var lx = lxRaw, ly = lyRaw;
      if (e.state == 'attacking') {
        lx += e.facing.x * 4;
        ly += e.facing.y * 4;
      }
      final ground = vp.logicalToScreen(Vec2(lx, ly));
      final sc = vp.scaleAt(ly);
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      _drawShadow(canvas, ground, r);
      // 빌보드: 접지점 위로 세움(높이 ~ r*1.6)
      final bill = Offset(ground.dx, ground.dy - r * 1.6);
      final color =
          damaged.contains(e.id) ? Colors.white : colorForElement(e.element);
      _drawBillboard(canvas, e, bill, r, color);
      _drawHpBar(canvas, e, bill, r);
    }
  }

  void _drawShadow(Canvas canvas, Offset ground, double r) {
    canvas.drawOval(
        Rect.fromCenter(center: ground, width: r * 2.0, height: r * 0.8),
        Paint()..color = Colors.black.withValues(alpha: 0.3));
  }

  void _drawBillboard(
      Canvas canvas, EntitySnapshot e, Offset c, double r, Color color) {
    if (e.isStructure) {
      canvas.drawRRect(
          RRect.fromRectAndRadius(
              Rect.fromCenter(center: c, width: r * 2, height: r * 2.4),
              Radius.circular(r * 0.3)),
          Paint()..color = color.withValues(alpha: 0.9));
    } else {
      canvas.drawCircle(c, r, Paint()..color = color.withValues(alpha: 0.92));
    }
    canvas.drawCircle(
        c,
        r,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..color = e.owner == Owner.me
              ? const Color(0xFFEF9F27)
              : const Color(0xFFD85A30));
    final card = cardLookup[e.cardId];
    final icon = card?.icon ?? (e.isKing ? Icons.castle : Icons.shield);
    _drawIcon(canvas, icon, c, r, Colors.white);
  }

  void _drawHpBar(Canvas canvas, EntitySnapshot e, Offset c, double r) {
    final hpFrac = (e.maxHp <= 0 ? 0.0 : (e.hp / e.maxHp)).clamp(0.0, 1.0);
    final top = c.dy - r - 6;
    canvas.drawRect(Rect.fromLTWH(c.dx - r, top, r * 2, 3),
        Paint()..color = Colors.black54);
    canvas.drawRect(Rect.fromLTWH(c.dx - r, top, r * 2 * hpFrac, 3),
        Paint()..color = const Color(0xFF1D9E75));
  }
```

(import에 `import '../sim/battle_state.dart';`(EntitySnapshot) 필요 시 추가. `BattleField`/`BattleConfig`/`Vec2`/`Owner`/`colorForElement`는 기존 import.)

- [ ] **Step 2: 분석 + 스모크**

Run: `cd apps/mobile && flutter analyze lib/features/battle/render/battle_game.dart && flutter test test/battle/battle_screen_test.dart`
Expected: No issues; 스모크 통과. (Flame `canvasSize`·Records `(a,b,c)` 문법은 Dart 3 OK. 레코드/패턴이 분석 에러면 일반 클래스/리스트로 대체하되 동작 유지.)

- [ ] **Step 3: 수동 확인(시뮬레이터)** — `flutter run`: 보드가 사다리꼴, 유닛이 그림자 위 빌보드로 서고, 멀수록 작고, 가까운 게 위에 겹침. **탭 배치가 퍼스펙티브에서도 정확한 위치에**(E1 정합). 어색하면 `BattleViewport.farScale`·빌보드 높이·그림자 비율 핫리로드 튜닝.

- [ ] **Step 4: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/render/battle_game.dart
git commit -m "feat(battle): 퍼스펙티브 보드 + 깊이 정렬 아이콘 빌보드 + 그림자"
```

---

## Task 4 (E3): idle bob(아이콘만) + 사망 fade + 배치존 하이라이트

**Files:** Modify `battle_controller.dart`, `render/battle_game.dart`, `battle_screen.dart`. Test `test/battle/battle_controller_test.dart`.

- [ ] **Step 1: controller.removedThisStep (실패 테스트)**

`test/battle/battle_controller_test.dart`에 추가:
```dart
  test('removedThisStep: 직전 틱 제거된 엔티티 id 검출', () {
    final c = _ctrl();
    // 약한 적 진영을 강한 me 유닛으로 밀어 사망 유도 — 충분히 진행
    var sawRemoved = false;
    for (var i = 0; i < 4; i++) {
      c.enqueueDeploy(c.state.meHand.first, const Vec2(72, 400));
      c.advance(1 / 30);
    }
    for (var i = 0; i < 1500; i++) {
      c.advance(1 / 30);
      if (c.removedThisStep().isNotEmpty) {
        sawRemoved = true;
        break;
      }
    }
    expect(sawRemoved, isTrue);
  });
```

- [ ] **Step 2: 실패 확인** — `cd apps/mobile && flutter test test/battle/battle_controller_test.dart` → FAIL (`removedThisStep` 없음).

- [ ] **Step 3: controller.removedThisStep 구현**

`battle_controller.dart`의 `damagedThisStep` 아래에 추가:
```dart
  /// 직전 스텝에서 제거(사망)된 엔티티 id 집합. 렌더 사망 fade용(sim 무변경).
  /// 마지막 틱 제거만 잡힘(damagedThisStep와 동형) — v1 충분.
  Set<int> removedThisStep() {
    final curIds = {for (final e in _current.entities) e.id};
    return {
      for (final e in _prev.entities)
        if (!curIds.contains(e.id)) e.id
    };
  }
```

- [ ] **Step 4: 통과 확인** — `cd apps/mobile && flutter test test/battle/battle_controller_test.dart` → PASS.

- [ ] **Step 5: battle_game — idle bob(아이콘만) + 사망 fade 고스트**

`battle_game.dart`에 렌더 시간 누적 필드와 고스트 상태 추가(클래스 필드):
```dart
  double _elapsed = 0; // 렌더 시간(bob 위상용, 렌더 전용)
  final Map<int, _Ghost> _ghosts = {}; // 사망 fade 고스트(렌더 전용)
```
`update`에서 `_elapsed += dt;` 추가, 그리고 매 프레임 제거 엔티티를 고스트로 등록·만료 정리:
```dart
  @override
  void update(double dt) {
    super.update(dt);
    controller.advance(dt);
    _elapsed += dt;
    // 사망 fade 등록(직전 스냅샷 위치/메타)
    final prev = {for (final e in controller.prevState.entities) e.id: e};
    for (final id in controller.removedThisStep()) {
      final e = prev[id];
      if (e != null && !_ghosts.containsKey(id)) {
        _ghosts[id] = _Ghost(e.pos.x, e.pos.y, e.element, e.cardId, e.isStructure, e.isKing);
      }
    }
    _ghosts.removeWhere((_, g) {
      g.age += dt;
      return g.age >= _Ghost.fadeDuration;
    });
  }
```
`_drawEntities`의 빌보드 중심 계산에서 **아이콘만 bob**(그림자는 ground 고정):
```dart
      _drawShadow(canvas, ground, r); // 그림자 지면 고정
      final bob = (e.isStructure ? 0.0 : 1.0) *
          (3.0 * sc) *
          sinBob(_elapsed * 3.0 + e.id * 0.7);
      final bill = Offset(ground.dx, ground.dy - r * 1.6 - bob);
```
(상단 import에 `import 'dart:math' as math;` 추가, `double sinBob(double x) => math.sin(x);` 또는 인라인 `math.sin(...)`.)
그리고 `render`의 엔티티 그리기 뒤에 고스트 페이드 그리기 추가:
```dart
    _drawGhosts(canvas, vp);
```
`_drawGhosts`:
```dart
  void _drawGhosts(Canvas canvas, BattleViewport vp) {
    for (final g in _ghosts.values) {
      final ground = vp.logicalToScreen(Vec2(g.x, g.y));
      final sc = vp.scaleAt(g.y);
      final r = (g.isStructure ? 26.0 : 14.0) * sc;
      final a = (1 - g.age / _Ghost.fadeDuration).clamp(0.0, 1.0);
      _drawShadow(canvas, ground, r * a);
      final c = Offset(ground.dx, ground.dy - r * 1.6);
      canvas.drawCircle(
          c, r, Paint()..color = colorForElement(g.element).withValues(alpha: 0.6 * a));
      final card = cardLookup[g.cardId];
      _drawIcon(canvas, card?.icon ?? Icons.close, c, r,
          Colors.white.withValues(alpha: a));
    }
  }
```
파일 끝에 고스트 데이터 클래스:
```dart
class _Ghost {
  static const double fadeDuration = 0.45;
  final double x;
  final double y;
  final CardElement element;
  final String cardId;
  final bool isStructure;
  final bool isKing;
  double age = 0;
  _Ghost(this.x, this.y, this.element, this.cardId, this.isStructure, this.isKing);
}
```
(import에 `import '../../../data/models/game_models.dart';`로 `CardElement`/`colorForElement` 이미 있음 — 확인.)

- [ ] **Step 6: 배치존 하이라이트(선택, 퍼스펙티브) — battle_screen**

`battle_screen.dart` `build`의 Stack에서 `GameWidget` 위(엔티티 아래는 불가하므로 게임 위 오버레이로) 또는 game 내부에 그리기. 간단히 **game 내부**에 그린다: `battle_game`에 `String? Function() selectedCardIdGetter` 주입 대신, v1은 **생략 가능**. 시간 여유 시 game에 `bool showDeployZone` 플래그를 외부 setter로 두고 `_drawField` 끝에 me 배치존(y>riverY) 사다리꼴 반투명 오버레이를 `_fillQuad(Vec2(0,riverY), Vec2(fieldW,fieldH), vp, Color(0x2200FF88))`로 그린다. **퍼스펙티브로 그려 탭 매핑과 일치.** (선택 사항 — 안 해도 E 완료.)

- [ ] **Step 7: 분석 + 스모크 + 수동**

Run: `cd apps/mobile && flutter analyze lib/features/battle && flutter test test/battle/battle_screen_test.dart test/battle/battle_controller_test.dart`
Expected: No issues; 통과. **수동(`flutter run`)**: 유닛 아이콘이 살짝 bob(그림자 안 흔들림), 사망 시 팝 대신 페이드. bob 빈도/진폭·fade 길이 핫리로드 튜닝.

- [ ] **Step 8: 커밋**
```bash
cd apps/mobile
git add lib/features/battle/battle_controller.dart lib/features/battle/render/battle_game.dart lib/features/battle/battle_screen.dart test/battle/battle_controller_test.dart
git commit -m "feat(battle): idle bob(아이콘만) + 사망 fade(removedThisStep 고스트)"
```

---

## Task 5 (E4): 전체 검증 + 수동 + CLAUDE.md

- [ ] **Step 1: 전체 테스트 + 분석**
Run: `cd apps/mobile && flutter test && flutter analyze lib/features/battle lib/data`
Expected: All pass; No issues. (순수성 가드 포함 — viewport/game은 render라 sim/ 밖, 영향 없음.)

- [ ] **Step 2: 수동 플레이(시뮬레이터)** — `flutter run`: 2.5D 보드·빌보드·그림자·깊이 정렬·bob·fade 종합 확인. **탭 배치 정합**(퍼스펙티브). farScale·빌보드 높이·bob·그림자·fade 핫리로드 튜닝. lunge/flash 가독성 유지 확인.

- [ ] **Step 3: CLAUDE.md 갱신** — `features/battle/` 렌더 설명에 2.5D(사다리꼴 퍼스펙티브 BattleViewport·아이콘 빌보드·그림자·y 깊이정렬·idle bob·사망 fade) 추가. "다음 작업"에서 사이클 E 제거(완료), 사이클 C(효과)·카드별 생성아트 워크스트림 명시. 커밋:
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md
git commit -m "docs: 전투 사이클 E(2.5D 비주얼) 완료 반영 (CLAUDE.md)"
```

---

## Self-Review 메모
- **스펙 커버리지**: 퍼스펙티브 viewport §2→E1(왕복·강/배치존경계·모서리·깊이 단조 테스트) / 보드·빌보드·그림자·깊이정렬 §3→E2 / idle bob(아이콘만)·사망 fade §3-4→E3 / 탭 정합 §5→E1(같은 viewport) / 배치존 하이라이트 §5→E3 Step6(선택). HUD/sim 무변경 §1→viewport·controller(removedThisStep 읽기전용)만.
- **[보강]**: 왕복 테스트 강/배치존 경계 점(E1) · bob 아이콘만·그림자 고정(E3 Step5) · 배치존 하이라이트 퍼스펙티브(E3 Step6) · removedThisStep 마지막틱(주석).
- **불변**: sim/BattleState/Commander/결정성 무변경. 컨트롤러는 read-only 파생(removedThisStep)만. bob/fade는 렌더 전용 상태(결정성 무관).
- **플레이스홀더 스캔**: E2/E3 Step6은 선택/대체 명시 외 모두 실제 코드. E1은 완전 TDD.
- **타입 일관성**: `BattleViewport.logicalToScreen/screenToLogical/scaleAt/baseScale/lengthToScreen` · `controller.removedThisStep/prevState/damagedThisStep` · `battle_game _drawField/_drawEntities/_fillQuad/_drawShadow/_drawBillboard/_drawHpBar/_drawGhosts/_Ghost`. 정의·사용 일치.
- **범위**: E만. 생성아트·효과(C)·풀카메라 제외.
