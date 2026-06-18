import 'package:flutter/foundation.dart';

import 'sim/ai_commander.dart';
import 'sim/battle_field.dart';
import 'sim/battle_sim.dart';
import 'sim/battle_state.dart';
import 'sim/battle_runner.dart';
import 'sim/human_commander.dart';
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
  })  : sim = BattleSim(meDeck: playerDeck, aiDeck: aiDeck, seed: seed),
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
