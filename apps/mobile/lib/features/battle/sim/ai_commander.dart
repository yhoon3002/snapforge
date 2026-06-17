import 'battle_field.dart';
import 'battle_rng.dart';
import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';

/// 단순 AI: 배치 쿨다운마다 핸드에서 첫 카드를 임의 레인에 배치 시도.
/// 시드 RNG로 레인 선택 → 결정적. 핸드/에너지는 state에서 자기 진영 것 읽음.
/// 실제 에너지/핸드 검증·거부는 BattleSim이 결정적으로 처리(과배치 흡수).
class AiCommander extends Commander {
  final Owner owner;
  final BattleRng _rng;
  static const int _deployCooldownTicks = 30;
  int _lastDeployTick = -1000;

  AiCommander(this.owner, {required int seed}) : _rng = BattleRng(seed);

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (tick - _lastDeployTick < _deployCooldownTicks) return const [];
    final hand = owner == Owner.me ? state.meHand : state.aiHand;
    final energy = owner == Owner.me ? state.meEnergy : state.aiEnergy;
    if (hand.isEmpty) return const [];
    if (energy < 1) return const [];
    final lane = Lane.values[_rng.nextInt(3)];
    _lastDeployTick = tick;
    return [DeployInput(cardId: hand.first, lane: lane, tick: tick)];
  }
}
