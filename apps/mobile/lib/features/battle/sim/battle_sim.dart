import 'battle_config.dart';
import 'battle_field.dart';
import 'battle_state.dart';
import 'collision.dart';
import 'combat.dart';
import 'effects.dart';
import 'entity.dart';
import 'input.dart';
import 'sandbox_config.dart';
import 'targeting.dart';
import 'unit_spec.dart';
import 'vec2.dart';

/// 결정적 입력 기반 전투 시뮬. tick()은 고정 1/30s.
class BattleSim {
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

  // seed: 사이클 A 시뮬은 RNG 미사용(핸드=큐, 전투 변동 없음). 결정적 구성 식별 +
  // 사이클 B 확률 로직(있다면) 대비로 파라미터는 유지(현재 미사용).
  final SandboxConfig sandbox;
  BattleSim({
    required DeckSpec meDeck,
    required DeckSpec aiDeck,
    required int seed,
    this.sandbox = const SandboxConfig(),
  })  : _meQueue = [for (final c in meDeck.cards) c.cardId],
        _aiQueue = [for (final c in aiDeck.cards) c.cardId],
        _meSpecs = {for (final c in meDeck.cards) c.cardId: c},
        _aiSpecs = {for (final c in aiDeck.cards) c.cardId: c} {
    assert(meDeck.cards.length >= BattleConfig.handSize,
        '덱은 최소 handSize(${BattleConfig.handSize})장 필요');
    assert(aiDeck.cards.length >= BattleConfig.handSize,
        '덱은 최소 handSize(${BattleConfig.handSize})장 필요');
    for (final o in [Owner.me, Owner.ai]) {
      for (final t in BattleField.towersFor(o,
          towerHpMultiplier: sandbox.towerHpMultiplier)) {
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
    _stepEntities();
    _checkVictory();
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
    // 무한 엘릭서는 "내" 것만(요구①) — AI 경제는 정상 유지(byte-identical).
    final meInfinite = sandbox.infiniteEnergy && owner == Owner.me;
    if (!meInfinite && getEnergy() < spec.cost) {
      return; // 에너지 부족(sandbox 우회는 me만)
    }
    final pos = Vec2(d.pos.x.clamp(0.0, BattleConfig.fieldW),
        d.pos.y.clamp(0.0, BattleConfig.fieldH)); // 필드 범위로 클램프(x·y 대칭)
    if (!BattleField.inDeployZone(owner, pos)) return; // 배치구역 밖(소유자 절반)
    final unit = Entity.unit(id: _nextId++, owner: owner, spec: spec, pos: pos);
    _entities.add(unit);
    applyDeployEffect(unit, _entities); // on-deploy 효과(shield)
    final after = getEnergy() - spec.cost;
    setEnergy(meInfinite ? (after < 0 ? 0.0 : after) : after);
    queue.removeAt(handIndex);
    queue.add(d.cardId);
  }

  void _stepEntities() {
    final ordered = [..._entities]..sort((a, b) => a.id.compareTo(b.id));

    // 1) 타깃 획득 + 이동(비구조). 구조물은 타깃만(이동 없음, attacking 상태).
    for (final e in ordered) {
      if (!e.isAlive) continue;
      final target = acquireTarget(e, ordered); // 정렬된 목록으로 결정적 동점 처리
      e.targetId = target?.id;
      if (target == null) {
        if (!e.isStructure) e.state = EntityState.moving;
        continue;
      }
      if (e.isStructure) {
        e.state = EntityState.attacking;
      } else {
        stepToward(e, target);
      }
    }

    // 1.5) 분리(겹침 방지) — 이동 후, 교전 전
    separateEntities(_entities);

    // 2) periodic 효과(aura) — 전투 전 top-up
    applyPeriodicEffects(ordered);

    // 3) 교전(id 오름차순). cooldown>0이면 감소만, 0이면 공격 후 interval로 리셋.
    for (final e in ordered) {
      if (!e.isAlive || e.targetId == null) continue;
      Entity? target;
      for (final c in _entities) {
        if (c.id == e.targetId) {
          target = c;
          break;
        }
      }
      if (target == null || !target.isAlive) continue;
      if (e.pos.distanceTo(target.pos) > e.range) continue;
      if (!BattleField.canEngage(e.pos, target.pos)) continue; // 강 건너 공격 불가(다리 위는 예외; 구조물은 onBridge=false라 sameSide 그대로)
      if (e.attackCooldownTicks > 0) {
        e.attackCooldownTicks--;
        continue;
      }
      final died = applyAttack(e, target);
      e.attackCooldownTicks = e.attackIntervalTicks;
      if (died && target.isStructure) {
        if (e.owner == Owner.me) {
          _meCrowns++;
        } else {
          _aiCrowns++;
        }
      }
    }

    // 4) death-trigger(explode) — §3 동결·단일패스, 구조물 파괴 크라운
    final crowns = resolveDeaths(_entities);
    _meCrowns += crowns.me;
    _aiCrowns += crowns.ai;

    // 5) 사망 제거
    _entities.removeWhere((e) => !e.isAlive);
  }

  void _checkVictory() {
    final meKingAlive =
        _entities.any((e) => e.isKing && e.owner == Owner.me && e.isAlive);
    final aiKingAlive =
        _entities.any((e) => e.isKing && e.owner == Owner.ai && e.isAlive);
    if (!aiKingAlive && !meKingAlive) {
      // 양측 킹이 같은 틱에 동시 파괴 → 무승부(무승부 철학 일관).
      _result = BattleResult(
          BattleWinner.draw, BattleEndReason.kingDestroyed, _tick);
      return;
    }
    if (!aiKingAlive) {
      _result = BattleResult(
          BattleWinner.me, BattleEndReason.kingDestroyed, _tick);
      return;
    }
    if (!meKingAlive) {
      _result = BattleResult(
          BattleWinner.ai, BattleEndReason.kingDestroyed, _tick);
      return;
    }
    if (!sandbox.unlimitedTime && _tick >= BattleConfig.matchDurationTicks) {
      if (_meCrowns > _aiCrowns) {
        _result = BattleResult(
            BattleWinner.me, BattleEndReason.crownsOnTimeout, _tick);
      } else if (_aiCrowns > _meCrowns) {
        _result = BattleResult(
            BattleWinner.ai, BattleEndReason.crownsOnTimeout, _tick);
      } else {
        _result = BattleResult(BattleWinner.draw, BattleEndReason.draw, _tick);
      }
    }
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
              facing: e.facing,
              targetId: e.targetId,
              attackCooldownTicks: e.attackCooldownTicks,
              shieldHp: e.shieldHp,
              effect: e.effect,
              attackType: e.attackType,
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
