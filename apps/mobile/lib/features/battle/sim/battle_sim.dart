import 'battle_config.dart';
import 'battle_field.dart';
import 'battle_state.dart';
import 'battle_rng.dart';
import 'entity.dart';
import 'input.dart';
import 'unit_spec.dart';

/// 결정적 입력 기반 전투 시뮬. tick()은 고정 1/30s.
class BattleSim {
  final BattleRng rng;
  final List<Entity> _entities = [];
  final List<BattleInput> _pending = [];

  final List<String> _meQueue;
  final List<String> _aiQueue;
  final Map<String, UnitSpec> _meSpecs;
  final Map<String, UnitSpec> _aiSpecs;

  double _meEnergy = BattleConfig.energyStart;
  double _aiEnergy = BattleConfig.energyStart;
  int _meCrowns = 0;
  int _aiCrowns = 0;
  int _tick = 0;
  int _nextId = 1;
  BattleResult? _result;

  BattleSim({
    required DeckSpec meDeck,
    required DeckSpec aiDeck,
    required int seed,
  })  : rng = BattleRng(seed),
        _meQueue = [for (final c in meDeck.cards) c.cardId],
        _aiQueue = [for (final c in aiDeck.cards) c.cardId],
        _meSpecs = {for (final c in meDeck.cards) c.cardId: c},
        _aiSpecs = {for (final c in aiDeck.cards) c.cardId: c} {
    for (final o in [Owner.me, Owner.ai]) {
      for (final t in BattleField.towersFor(o)) {
        _entities.add(Entity.structure(id: _nextId++, spec: t));
      }
    }
  }

  BattleResult? get result => _result;

  void applyInput(BattleInput input) => _pending.add(input);

  void tick() {
    if (_result != null) return;
    _tick++;
    _regenEnergy();
    _processInputs();
    // (Task 12) 타깃/이동/교전/사망
    // (Task 13) 승리 판정
  }

  void _regenEnergy() {
    _meEnergy =
        (_meEnergy + BattleConfig.energyRegenPerTick).clamp(0, BattleConfig.energyMax);
    _aiEnergy =
        (_aiEnergy + BattleConfig.energyRegenPerTick).clamp(0, BattleConfig.energyMax);
  }

  void _processInputs() {
    final inputs = List<BattleInput>.from(_pending);
    _pending.clear();
    for (final input in inputs) {
      if (input is DeployInput) _processDeploy(input);
    }
  }

  void _processDeploy(DeployInput d) {
    _deployFor(Owner.me, d, _meQueue, _meSpecs, () => _meEnergy,
        (v) => _meEnergy = v);
  }

  // AI 전용 배치(Runner가 호출). 사람/AI 동일 처리 경로.
  void deployAi(DeployInput d) {
    _deployFor(Owner.ai, d, _aiQueue, _aiSpecs, () => _aiEnergy,
        (v) => _aiEnergy = v);
  }

  void _deployFor(
    Owner owner,
    DeployInput d,
    List<String> queue,
    Map<String, UnitSpec> specs,
    double Function() getEnergy,
    void Function(double) setEnergy,
  ) {
    final handEnd =
        queue.length < BattleConfig.handSize ? queue.length : BattleConfig.handSize;
    final handIndex = queue.indexOf(d.cardId);
    if (handIndex < 0 || handIndex >= handEnd) return; // 핸드에 없음
    final spec = specs[d.cardId];
    if (spec == null) return;
    if (getEnergy() < spec.cost) return; // 에너지 부족
    final pos = BattleField.spawnPos(owner, d.lane, depthY: d.depthY);
    if (!BattleField.inDeployZone(owner, pos)) return; // 배치구역 밖
    _entities.add(
        Entity.unit(id: _nextId++, owner: owner, spec: spec, lane: d.lane, pos: pos));
    setEnergy(getEnergy() - spec.cost);
    queue.removeAt(handIndex);
    queue.add(d.cardId);
  }

  List<String> _handOf(List<String> queue) =>
      queue.take(BattleConfig.handSize).toList();

  BattleState get state => BattleState(
        tick: _tick,
        phase: _result == null ? BattlePhase.playing : BattlePhase.ended,
        result: _result,
        entities: [
          for (final e in _entities)
            EntitySnapshot(
              id: e.id,
              cardId: e.cardId,
              owner: e.owner,
              pos: e.pos,
              hp: e.hp,
              maxHp: e.maxHp,
              state: e.state.name,
              element: e.element,
              isStructure: e.isStructure,
              isKing: e.isKing,
              lane: e.lane,
              facing: e.facing,
            )
        ],
        meEnergy: _meEnergy,
        aiEnergy: _aiEnergy,
        meHand: _handOf(_meQueue),
        aiHand: _handOf(_aiQueue),
        meCrowns: _meCrowns,
        aiCrowns: _aiCrowns,
        timeRemainingTicks: BattleConfig.matchDurationTicks - _tick,
      );
}
