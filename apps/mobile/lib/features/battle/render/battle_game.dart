import 'dart:math' as math;
import 'dart:ui' as ui;

import 'package:flame/game.dart';
import 'package:flutter/material.dart';

import '../../../data/models/game_models.dart';
import '../battle_controller.dart';
import '../sim/battle_config.dart';
import '../sim/battle_field.dart';
import '../sim/vec2.dart';
import 'battle_viewport.dart';
import 'field_sprite_geometry.dart';
import 'hit_effect.dart';
import 'pose_select.dart';

// ── 필드 유닛 렌더 B 튜닝 상수(렌더 전용·핫리로드) ──
const double _kIdleOmega = 3.0; // idle bob 각속도(기존값 유지)
const double _kIdleAmp = 3.0; // idle bob 진폭(기존값 유지)
const double _kPhaseStep = 0.7; // id별 위상 desync(기존값 유지) — 군무 방지
const double _kWalkOmega = 8.0; // walk bob 각속도
const double _kWalkAmp = 2.5; // walk bob 추가 진폭
const double _kSwayOmega = 8.0; // sway 각속도
const double _kSwayAmp = 2.5; // sway 가로 진폭(4.0→2.5: 도는 느낌 완화, 약간은 유지=토큰보다 나음)
const double _kSwayPhase = 1.5708; // bob↔sway 위상차(π/2)
const double _kMoveEps = 0.05; // 이동 판정 임계(틱당 논리 변위)
const double _kWalkFrameInterval =
    0.18; // 2프레임 워크사이클 idle↔walk 교대 간격(초). 핫리로드 튜닝(0.12~0.25 권장)
const double _kAttackPoseLungeScale =
    0.4; // attack 포즈 표시 중 근접 strike 오프셋 축소(전신 스프라이트가 이미 공격 자세 → 잽 과장 완화)

/// 2.5D 전투 렌더. 사다리꼴 퍼스펙티브 보드 + 그림자 깔린 아이콘 빌보드 +
/// y 깊이 정렬. lunge/flash 유지. sim·BattleState 무변경(읽기 전용).
class BattleGame extends FlameGame {
  final BattleController controller;
  final Map<String, OwnedCard> cardLookup; // cardId → 아이콘/원소

  BattleGame({required this.controller, required this.cardLookup});

  // 렌더 전용 상태(결정성/sim과 무관).
  double _elapsed = 0; // bob 위상용 누적 렌더 시간
  final Map<int, _Ghost> _ghosts = {}; // 사망 fade 고스트(id별)
  final List<_Projectile> _projectiles = []; // 구조물 발사 투사체
  final List<HitEffect> _hitEffects = []; // 원소별 타격 이펙트(전역 cap)
  final Map<int, _Strike> _strikes = {}; // 근접 잽 모션(id별)
  final Map<int, _AttackPose> _attackPose = {}; // attack 포즈 창(id별, 병종 무관·비구조물)
  final List<_DamageNumber> _damageNumbers = []; // 떠오르는 -X/+X
  final List<_Burst> _bursts = []; // explode 폭발 버스트
  final Map<int, double> _healAccum = {}; // 회복 누적(틱당 <1이라 누적해 +X 1회 표시)
  int _lastVfxTick = -1; // VFX 스폰을 sim 틱당 1회로 게이트(렌더 프레임 중복 방지)
  final Map<String, ui.Image> _artCache = {}; // cardId→스프라이트 1회 디코드(프레임당 디코드 금지)
  final Map<String, Color> _creatureColor = {}; // cardId→대표색(onLoad 1회, 인세션)
  final Map<String, ui.Image> _walkCache = {}; // cardId→walk 스프라이트 1회 디코드
  final Map<String, ui.Image> _attackCache = {}; // cardId→attack 스프라이트 1회 디코드

  /// 생성 스프라이트(artBytes)를 cardId당 1회 디코드해 캐시. draw는 read만.
  @override
  Future<void> onLoad() async {
    for (final c in cardLookup.values) {
      final bytes = c.artBytes;
      if (bytes == null) continue;
      try {
        final codec = await ui.instantiateImageCodec(bytes);
        final frame = await codec.getNextFrame();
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
      } catch (_) {
        // 손상 스프라이트 1장이 전투 진입을 막지 않게 — 아이콘 폴백 유지
      }
      final wbytes = c.walkArtBytes;
      if (wbytes != null) {
        try {
          final wcodec = await ui.instantiateImageCodec(wbytes);
          final wframe = await wcodec.getNextFrame();
          _walkCache[c.id] = wframe.image;
        } catch (_) {
          // 손상 walk 1장이 전투 진입 막지 않게 — idle/아이콘 폴백
        }
      }
      final abytes = c.attackArtBytes;
      if (abytes != null) {
        try {
          final acodec = await ui.instantiateImageCodec(abytes);
          final aframe = await acodec.getNextFrame();
          _attackCache[c.id] = aframe.image;
        } catch (_) {
          // 손상 attack 1장이 전투 진입 막지 않게 — walk/idle 폴백
        }
      }
    }
  }

  @override
  void onRemove() {
    for (final img in _artCache.values) {
      img.dispose(); // 네이티브 이미지 정리(전투 반복 시 누수 방지)
    }
    _artCache.clear();
    for (final img in _walkCache.values) {
      img.dispose();
    }
    _walkCache.clear();
    for (final img in _attackCache.values) {
      img.dispose();
    }
    _attackCache.clear();
    _creatureColor.clear();
    super.onRemove();
  }

  @override
  void update(double dt) {
    super.update(dt);
    controller.advance(dt);
    _elapsed += dt;
    // 사망 fade 등록: 직전 스텝 제거된 엔티티를 prev 스냅샷으로 캡처.
    final removed = controller.removedThisStep();
    if (removed.isNotEmpty) {
      final prev = {for (final e in controller.prevState.entities) e.id: e};
      for (final id in removed) {
        if (_ghosts.containsKey(id)) continue;
        final e = prev[id];
        if (e == null) continue;
        final card = cardLookup[e.cardId];
        final icon = card?.icon ?? (e.isKing ? Icons.castle : Icons.shield);
        _ghosts[id] = _Ghost(
            e.pos.x, e.pos.y, colorForElement(e.element), icon, e.isStructure);
      }
    }
    _ghosts.removeWhere((_, g) {
      g.age += dt;
      return g.age >= _Ghost.fadeDuration;
    });
    // VFX 스폰은 **sim 틱이 실제 진행한 프레임에만**(렌더 프레임마다 advance가 불려도
    // 틱 미진행 시 _prev/_current 동일 → 같은 발사 이벤트 중복 스폰·잽 리셋 방지). 에이징은 매 프레임.
    final curTick = controller.state.tick;
    if (curTick != _lastVfxTick) {
      _lastVfxTick = curTick;
      final snap = {for (final e in controller.state.entities) e.id: e};
      final prevSnap = {for (final e in controller.prevState.entities) e.id: e};
      // 실제 발사 이벤트 → 구조물 투사체 / 유닛 strike + 근접 스파크.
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
          mult: elementMultiplier(atk.element, tgt.element),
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
      // 데미지 숫자: 피격 즉시(HP바 동기) victim 위치에.
      controller.damageAmountsThisStep().forEach((id, amt) {
        final e = snap[id] ?? prevSnap[id];
        if (e != null && amt >= 1) {
          _damageNumbers.add(_DamageNumber(e.pos.x, e.pos.y, amt.round()));
        }
      });
      // explode 사망 → 폭발 버스트(removedThisStep ∩ effect==explode, 직전 pos).
      for (final id in controller.removedThisStep()) {
        final e = prevSnap[id];
        if (e != null && e.effect == EffectId.explode) {
          _bursts.add(_Burst(e.pos.x, e.pos.y, e.element,
              _creatureColor[e.cardId] ?? colorForElement(e.element),
              hitSeed(id, id, controller.state.tick)));
        }
      }
      // 회복 → 초록 +X. 틱당 회복이 <1이라(special·K/tickRate) 누적해 정수 도달 시 1회 표시.
      controller.healAmountsThisStep().forEach((id, amt) {
        final acc = (_healAccum[id] ?? 0) + amt;
        final whole = acc.floor();
        if (whole >= 1) {
          final e = snap[id] ?? prevSnap[id];
          if (e != null) {
            _damageNumbers
                .add(_DamageNumber(e.pos.x, e.pos.y, whole, heal: true));
          }
          _healAccum[id] = acc - whole; // 잔여 이월
        } else {
          _healAccum[id] = acc;
        }
      });
      // 사라진 엔티티 누적 정리(맵 무한 증가 방지)
      _healAccum.removeWhere((id, _) => !snap.containsKey(id));
    }
    // 에이징·만료(매 프레임, 렌더 타이머).
    for (final p in _projectiles) {
      p.age += dt;
      if (p.done) _pushHit(p.hit); // 도착 임팩트(캐리한 히트이펙트)
    }
    _projectiles.removeWhere((p) => p.done);
    for (final h in _hitEffects) {
      h.age += dt;
    }
    _hitEffects.removeWhere((h) => h.age >= HitEffect.life);
    _strikes.removeWhere((_, st) {
      st.age += dt;
      return st.age >= _Strike.duration;
    });
    _attackPose.removeWhere((_, ap) {
      ap.age += dt;
      return ap.age >= _AttackPose.duration;
    });
    for (final n in _damageNumbers) {
      n.age += dt;
    }
    _damageNumbers.removeWhere((n) => n.age >= _DamageNumber.duration);
    for (final b in _bursts) {
      b.age += dt;
    }
    _bursts.removeWhere((b) => b.age >= _Burst.duration);
  }

  void _pushHit(HitEffect h) {
    _hitEffects.add(h);
    enforceHitCap(_hitEffects, kHitCap);
  }

  @override
  void render(Canvas canvas) {
    super.render(canvas);
    // canvasSize = LayoutBuilder constraints(논리 픽셀, device-independent) — 위젯 박스 크기.
    // FlameGame.size는 camera.viewport.virtualSize(카메라 공간)로 오버라이드되므로
    // 실제 위젯 박스 크기에는 canvasSize를 쓴다. (입력 측 context.size와 동일 논리 좌표계)
    final cs = canvasSize;
    final vp = BattleViewport(screenSize: Size(cs.x, cs.y));
    _drawField(canvas, vp, cs.x, cs.y);
    _drawAura(canvas, vp); // healAura 지면 글로우(유닛 아래)
    _drawEntities(canvas, vp);
    _drawGhosts(canvas, vp);
    _drawProjectiles(canvas, vp);
    _drawHitEffects(canvas, vp);
    _drawBursts(canvas, vp);
    _drawShields(canvas, vp);
    _drawDamageNumbers(canvas, vp);
  }

  void _drawField(Canvas canvas, BattleViewport vp, double w, double h) {
    canvas.drawRect(
        Rect.fromLTWH(0, 0, w, h), Paint()..color = const Color(0xFF0E1016));
    // 보드(잔디) 사다리꼴
    _fillQuad(canvas, const Vec2(0, 0),
        const Vec2(BattleConfig.fieldW, BattleConfig.fieldH), vp,
        const Color(0xFF1B2436));
    // 강 띠(퍼스펙티브 쿼드)
    _fillQuad(
        canvas,
        const Vec2(0, BattleConfig.riverY - BattleField.riverHalf),
        const Vec2(
            BattleConfig.fieldW, BattleConfig.riverY + BattleField.riverHalf),
        vp,
        const Color(0x553A6EA5));
    // 다리 2칸
    const bridgePaint = Color(0xFF6B5836);
    for (final bx in BattleField.bridgesX) {
      _fillQuad(
          canvas,
          Vec2(bx - BattleField.bridgeHalfWidth, BattleConfig.riverY - 16),
          Vec2(bx + BattleField.bridgeHalfWidth, BattleConfig.riverY + 16),
          vp,
          bridgePaint);
    }
  }

  /// 논리 사각(좌상~우하)을 퍼스펙티브 쿼드로 채움.
  void _fillQuad(Canvas canvas, Vec2 tl, Vec2 br, BattleViewport vp, Color c) {
    final p0 = vp.logicalToScreen(Vec2(tl.x, tl.y));
    final p1 = vp.logicalToScreen(Vec2(br.x, tl.y));
    final p2 = vp.logicalToScreen(Vec2(br.x, br.y));
    final p3 = vp.logicalToScreen(Vec2(tl.x, br.y));
    final path = Path()
      ..moveTo(p0.dx, p0.dy)
      ..lineTo(p1.dx, p1.dy)
      ..lineTo(p2.dx, p2.dy)
      ..lineTo(p3.dx, p3.dy)
      ..close();
    canvas.drawPath(path, Paint()..color = c);
  }

  void _drawEntities(Canvas canvas, BattleViewport vp) {
    final positions = {for (final r in controller.renderEntities()) r.id: r};
    // 이동 판정용 sim 틱 위치(prev/current). 렌더 전용 읽기 — sim 무변경.
    final curSim = {for (final e in controller.state.entities) e.id: e.pos};
    final prevSim = {for (final e in controller.prevState.entities) e.id: e.pos};
    final damaged = controller.damagedThisStep();
    // 보간 위치가 있는 엔티티만, 논리 y(원근 깊이) 오름차순(먼 것 먼저).
    final drawn = controller.state.entities
        .where((e) => positions[e.id] != null)
        .toList()
      // y 동률 시 id로 결정적 tiebreak — z순서 프레임간 흔들림(깜빡임) 방지.
      ..sort((a, b) {
        final dy = positions[a.id]!.y.compareTo(positions[b.id]!.y);
        return dy != 0 ? dy : a.id.compareTo(b.id);
      });
    for (final e in drawn) {
      final p = positions[e.id]!;
      var lx = p.x, ly = p.y;
      // card·attackArt·onAttackPose는 strike 오프셋(lunge 스케일)과 poseImg 둘 다에서
      // 필요 → strike 적용보다 먼저 계산. attackArt 없는 카드(preset/mock)는
      // onAttackPose 항상 false → 아래 lunge 스케일 ×1.0(불변), poseImg 기존 경로 유지.
      final card = cardLookup[e.cardId];
      final attackArt = card != null ? _attackCache[card.id] : null;
      final ap = _attackPose[e.id];
      final onAttackPose = attackPoseOn(
          active: ap != null && ap.age / _AttackPose.duration < 0.5,
          hasAttack: attackArt != null);
      // 근접 잽: 실제 발사 시 트리거된 strike만(쿨다운 사이 idle엔 정지). 약한 상시 lunge 폐기.
      final strike = _strikes[e.id];
      if (strike != null) {
        final off = _strikeCurve(strike.age / _Strike.duration);
        final lungeScale = onAttackPose ? _kAttackPoseLungeScale : 1.0;
        lx += e.facing.x * off * 9 * lungeScale; // 잽 크기(px, 논리)
        ly += e.facing.y * off * 9 * lungeScale;
      }
      final ground = vp.logicalToScreen(Vec2(lx, ly));
      final sc = vp.scaleAt(ly);
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      _drawShadow(canvas, ground, r); // 그림자 지면 고정
      final color =
          damaged.contains(e.id) ? Colors.white : colorForElement(e.element);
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
        _drawHpBar(canvas, bill.dx, bill.dy - r - 6, r, e.hp, e.maxHp);
      } else {
        // 유닛: 발밑 앵커 전신 스프라이트 + 소유자 베이스 링.
        _drawOwnerBase(canvas, ground, r, e.owner);
        // 이동 판정: sim prev/current 틱 위치차(틱당 변위 > 임계).
        final cur = curSim[e.id];
        final prv = prevSim[e.id];
        final moving = cur != null &&
            prv != null &&
            ((cur.x - prv.x) * (cur.x - prv.x) +
                    (cur.y - prv.y) * (cur.y - prv.y)) >
                _kMoveEps * _kMoveEps;
        final phase = e.id * _kPhaseStep; // 군무 방지(모든 오실레이터 공유)
        final walkArt = card != null ? _walkCache[card.id] : null;
        // 2프레임 워크사이클(C 후속): 이동 중 idle↔walk 교대 = 다리 교대 효과(추가 생성 0).
        // walk 있으면 프레임 교대가 모션을 담당 → 의사워크 bob/sway 최소화(idle bob만).
        // walk 없는 유닛은 기존 field-B 의사워크(bob+sway) 폴백 유지 → 회귀 0.
        final twoFrameWalk = moving && walkArt != null;
        final onWalkFrame = walkFrameOn(
            moving: moving,
            hasWalk: walkArt != null,
            elapsed: _elapsed,
            interval: _kWalkFrameInterval,
            phaseOffset: e.id * 0.5); // 유닛별 오프셋(군무 방지)
        var bob = math.sin(_elapsed * _kIdleOmega + phase) * _kIdleAmp * sc;
        var sway = 0.0;
        if (moving && !twoFrameWalk) {
          bob += math.sin(_elapsed * _kWalkOmega + phase) * _kWalkAmp * sc;
          sway = math.sin(_elapsed * _kSwayOmega + phase + _kSwayPhase) *
              _kSwayAmp *
              sc;
        }
        final poseImg =
            onAttackPose ? attackArt : (onWalkFrame ? walkArt : (art ?? walkArt));
        if (poseImg != null) {
          final rect = FieldSpriteGeometry.spriteRect(ground, r,
              imgW: poseImg.width.toDouble(),
              imgH: poseImg.height.toDouble(),
              bob: bob,
              sway: sway);
          _drawSpriteFullBody(canvas, poseImg, rect);
        } else {
          // 폴백 아이콘(기존 그대로)
          final icon = card?.icon ?? Icons.shield;
          _drawIcon(
              canvas,
              icon,
              Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, r) - bob),
              r,
              Colors.white);
        }
        // HP바: topY(머리 위) 앵커, bob 따라 움직임.
        _drawHpBar(canvas, ground.dx,
            FieldSpriteGeometry.topY(ground, r) - 6 - bob, r, e.hp, e.maxHp);
      }
    }
  }

  void _drawShadow(Canvas canvas, Offset ground, double r,
      {double alpha = 0.3}) {
    canvas.drawOval(
        Rect.fromCenter(center: ground, width: r * 2.0, height: r * 0.8),
        Paint()..color = Colors.black.withValues(alpha: alpha));
  }

  /// 사망 fade 고스트: 직전 위치에서 짧게 페이드아웃(팝 아웃 방지). 렌더 전용.
  void _drawGhosts(Canvas canvas, BattleViewport vp) {
    for (final g in _ghosts.values) {
      final ground = vp.logicalToScreen(Vec2(g.x, g.y));
      final sc = vp.scaleAt(g.y);
      final r = (g.isStructure ? 26.0 : 14.0) * sc;
      final a = (1 - g.age / _Ghost.fadeDuration).clamp(0.0, 1.0);
      _drawShadow(canvas, ground, r, alpha: 0.3 * a);
      final c = g.isStructure
          ? Offset(ground.dx, ground.dy - r * 1.6) // 구조물: 기존 유지
          : Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, r));
      final paint = Paint()..color = g.color.withValues(alpha: 0.6 * a);
      // 살아있는 빌보드와 같은 모양으로 페이드(구조물=RRect, 유닛=원) — 모양 튐 방지.
      if (g.isStructure) {
        canvas.drawRRect(
            RRect.fromRectAndRadius(
                Rect.fromCenter(center: c, width: r * 2, height: r * 2.4),
                Radius.circular(r * 0.3)),
            paint);
      } else {
        canvas.drawCircle(c, r, paint);
      }
      _drawIcon(canvas, g.icon, c, r, Colors.white.withValues(alpha: a));
    }
  }

  void _drawProjectiles(Canvas canvas, BattleViewport vp) {
    for (final p in _projectiles) {
      final x = p.sx + (p.tx - p.sx) * p.t;
      final y = p.sy + (p.ty - p.sy) * p.t;
      final sc = vp.scaleAt(y);
      final ground = vp.logicalToScreen(Vec2(x, y));
      final c =
          Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
      canvas.drawCircle(
          c, 5 * sc, Paint()..color = p.color.withValues(alpha: 0.35)); // 글로우
      canvas.drawCircle(c, 2.6 * sc, Paint()..color = p.color);
    }
  }

  void _drawHitEffects(Canvas canvas, BattleViewport vp) {
    for (final h in _hitEffects) {
      drawHitEffect(canvas, h, vp);
    }
  }

  void _drawDamageNumbers(Canvas canvas, BattleViewport vp) {
    for (final n in _damageNumbers) {
      final prog = n.age / _DamageNumber.duration;
      final a = (1 - prog).clamp(0.0, 1.0);
      final sc = vp.scaleAt(n.y);
      final ground = vp.logicalToScreen(Vec2(n.x, n.y));
      final r = 14 * sc; // 유닛 기준(데미지 숫자는 소스 타입 미보유 — 기존도 단일 근사)
      final c = Offset(ground.dx,
          FieldSpriteGeometry.topY(ground, r) - 6 * sc - 26 * prog * sc); // 상승
      final tp = TextPainter(
        text: TextSpan(
          text: '${n.heal ? '+' : '-'}${n.amount}',
          style: TextStyle(
            fontSize: 13 * sc,
            fontWeight: FontWeight.bold,
            color: (n.heal ? const Color(0xFF49D17A) : Colors.white)
                .withValues(alpha: a),
            shadows: const [Shadow(color: Colors.black, blurRadius: 2)],
          ),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, c - Offset(tp.width / 2, tp.height / 2));
    }
  }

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
      final ringR = BattleConfig.explodeRadius *
          sc *
          (0.3 + 0.7 * (1 - (1 - t) * (1 - t)));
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
      final c =
          Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, 14 * sc));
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
            Paint()
              ..color = const Color(0xFFFFF3D6).withValues(alpha: 0.9 * fa));
      }
    }
  }

  /// healAura 소스 발밑 연초록 글로우(상태 구동·매 프레임·약한 펄스) — 힐러 상시 신호.
  void _drawAura(Canvas canvas, BattleViewport vp) {
    for (final e in controller.state.entities) {
      if (e.effect != EffectId.healAura) continue;
      final sc = vp.scaleAt(e.pos.y);
      final ground = vp.logicalToScreen(Vec2(e.pos.x, e.pos.y));
      final r = (20.0 + 3.0 * math.sin(_elapsed * 4.0)) * sc; // 약한 펄스
      canvas.drawCircle(ground, r,
          Paint()..color = const Color(0xFF49D17A).withValues(alpha: 0.18));
    }
  }

  void _drawShields(Canvas canvas, BattleViewport vp) {
    for (final e in controller.state.entities) {
      if (e.shieldHp <= 0) continue;
      final sc = vp.scaleAt(e.pos.y);
      final ground = vp.logicalToScreen(Vec2(e.pos.x, e.pos.y));
      final r = (e.isStructure ? 26.0 : 14.0) * sc;
      final c = e.isStructure
          ? Offset(ground.dx, ground.dy - r * 1.6) // 구조물: 기존 유지
          : Offset(ground.dx, FieldSpriteGeometry.bodyMidY(ground, r));
      final rad = e.isStructure ? r * 1.35 : r * 1.8; // 유닛: 전신 감쌈
      canvas.drawCircle(
          c,
          rad,
          Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = 2.0 * sc
            ..color = const Color(0xFF6FE9FF).withValues(alpha: 0.7));
    }
  }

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

  void _drawBillboard(Canvas canvas, Offset c, double r, Color color,
      bool isStructure, Owner owner) {
    if (isStructure) {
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
          ..color = owner == Owner.me
              ? const Color(0xFFEF9F27)
              : const Color(0xFFD85A30));
  }

  void _drawHpBar(Canvas canvas, double cx, double barTop, double r,
      double hp, double maxHp) {
    final hpFrac = (maxHp <= 0 ? 0.0 : (hp / maxHp)).clamp(0.0, 1.0);
    canvas.drawRect(Rect.fromLTWH(cx - r, barTop, r * 2, 3),
        Paint()..color = Colors.black54);
    canvas.drawRect(Rect.fromLTWH(cx - r, barTop, r * 2 * hpFrac, 3),
        Paint()..color = const Color(0xFF1D9E75));
  }

  /// 생성 스프라이트를 빌보드 자리에. 중앙 정사각 크롭(비정사각 stretch 방지) + 외곽 라인 floor.
  void _drawArtImage(Canvas canvas, ui.Image img, Offset center, double r) {
    final w = img.width.toDouble(), h = img.height.toDouble();
    final side = w < h ? w : h; // 중앙 정사각 크롭
    final src = Rect.fromLTWH((w - side) / 2, (h - side) / 2, side, side);
    final dst = Rect.fromCenter(center: center, width: r * 2, height: r * 2);
    canvas.drawCircle(
        center,
        r * 1.02,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = 1.5
          ..color = Colors.black.withValues(alpha: 0.5)); // 외곽 floor
    canvas.drawImageRect(img, src, dst, Paint());
  }

  void _drawIcon(Canvas canvas, IconData icon, Offset center, double size,
      Color color) {
    final tp = TextPainter(
      text: TextSpan(
        text: String.fromCharCode(icon.codePoint),
        style: TextStyle(
          fontSize: size * 1.1,
          fontFamily: icon.fontFamily,
          package: icon.fontPackage,
          color: color,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, center - Offset(tp.width / 2, tp.height / 2));
  }

  /// windup(살짝 뒤로)→strike(앞 잽 +1.0)→recoil(복귀). t∈[0,1].
  double _strikeCurve(double t) {
    if (t < 0.25) return -0.3 * (t / 0.25); // 앤티시페이션
    if (t < 0.5) return -0.3 + 1.3 * ((t - 0.25) / 0.25); // 전진 잽 → +1.0
    return 1.0 * (1 - (t - 0.5) / 0.5); // 복귀
  }
}

/// 사망 fade 고스트 상태(렌더 전용). 사망 시점의 위치·외형을 캡처해 페이드.
class _Ghost {
  static const double fadeDuration = 0.45; // 초

  final double x;
  final double y;
  final Color color;
  final IconData icon;
  final bool isStructure;
  double age = 0;

  _Ghost(this.x, this.y, this.color, this.icon, this.isStructure);
}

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

/// 렌더 전용 근접 잽 모션(windup→strike→recoil), 발사 시 트리거.
class _Strike {
  static const double duration = 0.26;
  double age = 0;
}

/// 렌더 전용 attack 포즈 창(병종 무관 — 근접·원거리 공통). 발사 시 트리거,
/// 만료 전 절반 구간만 attack 아트 표시(attackPoseOn 판정용).
class _AttackPose {
  static const double duration = 0.26;
  double age = 0;
}

/// 렌더 전용 떠오르는 데미지/회복 숫자.
class _DamageNumber {
  static const double duration = 0.8;
  final double x, y;
  final int amount;
  final bool heal; // true=초록 +X(회복), false=흰 -X(피해)
  double age = 0;
  _DamageNumber(this.x, this.y, this.amount, {this.heal = false});
}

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
