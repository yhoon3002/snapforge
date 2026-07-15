import 'package:flutter/foundation.dart';

import 'sim/ai_commander.dart';
import 'sim/battle_field.dart';
import 'sim/battle_sim.dart';
import 'sim/battle_state.dart';
import 'sim/battle_runner.dart';
import 'sim/human_commander.dart';
import 'sim/sandbox_config.dart';
import 'sim/unit_spec.dart';
import 'sim/vec2.dart';

/// 테스트·렌더 보간용 최소 위치 스텁(id+x+y).
class RenderSnapshotStub {
  final int id;
  final double x;
  final double y;
  const RenderSnapshotStub({required this.id, required this.x, required this.y});
}

/// 순수 보간: prev↔current를 id 매칭. 스폰(current만)=current 즉시,
/// 사망(prev만)=드롭, 양쪽=lerp.
List<RenderSnapshotStub> interpolateEntities({
  required List<RenderSnapshotStub> prev,
  required List<RenderSnapshotStub> current,
  required double alpha,
}) {
  final prevById = {for (final e in prev) e.id: e};
  return [
    for (final c in current)
      if (prevById[c.id] == null)
        c
      else
        RenderSnapshotStub(
          id: c.id,
          x: prevById[c.id]!.x + (c.x - prevById[c.id]!.x) * alpha,
          y: prevById[c.id]!.y + (c.y - prevById[c.id]!.y) * alpha,
        ),
  ];
}

/// 렌더 VFX: 한 발사 이벤트(공격자→타깃).
class AttackEvent {
  final int attackerId;
  final int targetId;
  const AttackEvent(this.attackerId, this.targetId);

  @override
  bool operator ==(Object other) =>
      other is AttackEvent &&
      other.attackerId == attackerId &&
      other.targetId == targetId;
  @override
  int get hashCode => Object.hash(attackerId, targetId);
  @override
  String toString() => 'AttackEvent($attackerId→$targetId)';
}

/// 순수: 이번 스텝 **실제 발사**(쿨다운이 리셋되어 점프 up)한 공격자→타깃 짝.
/// 쿨다운은 sim에서 발사 시에만 증가(=interval 리셋)하므로 current>prev = 발사.
/// prev에 없는(스폰) 엔티티·타깃 없음은 제외 → 포커스파이어 과발사 없음.
List<AttackEvent> attacksBetween({
  required List<EntitySnapshot> prev,
  required List<EntitySnapshot> current,
}) {
  final prevCd = {for (final e in prev) e.id: e.attackCooldownTicks};
  final out = <AttackEvent>[];
  for (final e in current) {
    final pc = prevCd[e.id];
    if (pc == null) continue;
    if (e.attackCooldownTicks > pc && e.targetId != null) {
      out.add(AttackEvent(e.id, e.targetId!));
    }
  }
  return out;
}

/// 순수: 이번 스텝 hp 하락분({victimId: delta}). HP바 동기 데미지 숫자용.
/// current에 있는 victim만 → **치명타(이번 틱 사망=current에서 제거)는 -X 미표시**(의도:
/// HP바 진실과 동기, 킬은 임팩트 스파크+사망 fade로 커버). 버그 아님.
Map<int, double> damageAmountsBetween({
  required List<EntitySnapshot> prev,
  required List<EntitySnapshot> current,
}) {
  final prevHp = {for (final e in prev) e.id: e.hp};
  final out = <int, double>{};
  for (final e in current) {
    final ph = prevHp[e.id];
    if (ph != null && ph > e.hp) out[e.id] = ph - e.hp;
  }
  return out;
}

/// 순수: 이번 스텝 hp 증가분({id: gain}). 회복 "+X" 렌더용(damageAmountsBetween 역).
Map<int, double> healAmountsBetween({
  required List<EntitySnapshot> prev,
  required List<EntitySnapshot> current,
}) {
  final prevHp = {for (final e in prev) e.id: e.hp};
  final out = <int, double>{};
  for (final e in current) {
    final ph = prevHp[e.id];
    if (ph != null && e.hp > ph) out[e.id] = e.hp - ph;
  }
  return out;
}

/// 고정 timestep 드라이버 + 보간 + 입력 라우팅.
class BattleController extends ChangeNotifier {
  static const double _tickDuration = 1 / 30;
  static const int _maxStepsPerFrame = 5;

  final BattleSim sim;
  final HumanCommander human;
  late final BattleRunner _runner;

  double _acc = 0;
  late BattleState _prev;
  late BattleState _current;

  BattleController({
    required DeckSpec playerDeck,
    required DeckSpec aiDeck,
    required int seed,
    SandboxConfig sandbox = const SandboxConfig(),
  })  : sim = BattleSim(
            meDeck: playerDeck, aiDeck: aiDeck, seed: seed, sandbox: sandbox),
        human = HumanCommander() {
    _runner = BattleRunner(
      sim: sim,
      meCommander: human,
      aiCommander: AiCommander(Owner.ai, seed: seed + 1),
    );
    _prev = sim.state;
    _current = sim.state;
  }

  BattleState get state => _current;
  double get alpha => (_acc / _tickDuration).clamp(0, 1);
  BattleResult? get result => _current.result;

  BattleState get prevState => _prev;

  /// 직전 스텝에서 hp가 감소한(피격) 엔티티 id 집합. 렌더 flash용(sim 무변경).
  Set<int> damagedThisStep() {
    final prevHp = {for (final e in _prev.entities) e.id: e.hp};
    final out = <int>{};
    for (final e in _current.entities) {
      final ph = prevHp[e.id];
      if (ph != null && e.hp < ph) out.add(e.id);
    }
    return out;
  }

  /// 직전 스텝에서 제거(사망)된 엔티티 id 집합. 렌더 사망 fade용(sim 무변경).
  /// `_prev`에 있고 `_current`에 없는 id. damagedThisStep와 동형 —
  /// 마지막 틱 제거만 잡힘(v1 충분).
  Set<int> removedThisStep() {
    final curIds = {for (final e in _current.entities) e.id};
    return {
      for (final e in _prev.entities)
        if (!curIds.contains(e.id)) e.id
    };
  }

  /// 이번 스텝 실제 발사한 (공격자→타깃) — 렌더 투사체/strike용(sim 무변경).
  List<AttackEvent> attacksThisStep() =>
      attacksBetween(prev: _prev.entities, current: _current.entities);

  /// 이번 스텝 피해량({victimId: delta}) — 렌더 데미지 숫자용.
  Map<int, double> damageAmountsThisStep() =>
      damageAmountsBetween(prev: _prev.entities, current: _current.entities);

  /// 이번 스텝 회복량({id: gain}) — 렌더 +X용.
  Map<int, double> healAmountsThisStep() =>
      healAmountsBetween(prev: _prev.entities, current: _current.entities);

  void enqueueDeploy(String cardId, Vec2 pos) =>
      human.enqueueDeploy(cardId, pos);

  void advance(double dt) {
    if (_current.result != null) return;
    _acc += dt;
    var steps = 0;
    while (_acc >= _tickDuration &&
        sim.result == null &&
        steps < _maxStepsPerFrame) {
      _prev = sim.state;
      _runner.step();
      _current = sim.state;
      _acc -= _tickDuration;
      steps++;
    }
    if (_current.result != null) _acc = 0; // 종료 시 alpha 0으로 고정(보간 잔류 방지)
    notifyListeners();
  }

  List<RenderSnapshotStub> renderEntities() => interpolateEntities(
        prev: [
          for (final e in _prev.entities)
            RenderSnapshotStub(id: e.id, x: e.pos.x, y: e.pos.y)
        ],
        current: [
          for (final e in _current.entities)
            RenderSnapshotStub(id: e.id, x: e.pos.x, y: e.pos.y)
        ],
        alpha: alpha,
      );
}
