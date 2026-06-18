import 'battle_config.dart';
import 'battle_field.dart';
import 'battle_rng.dart';
import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';
import 'vec2.dart';

/// 단순 AI: 쿨다운마다 핸드 첫 카드를 내 절반 임의 x·고정 깊이에 배치 시도.
/// 시드 RNG → 결정적. 검증/거부는 BattleSim.
class AiCommander extends Commander {
  final Owner owner;
  final BattleRng _rng;
  static const int _deployCooldownTicks = 30;
  static const double _margin = 40;
  int _lastDeployTick = -1000;

  AiCommander(this.owner, {required int seed}) : _rng = BattleRng(seed);

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (tick - _lastDeployTick < _deployCooldownTicks) return const [];
    final hand = owner == Owner.me ? state.meHand : state.aiHand;
    final energy = owner == Owner.me ? state.meEnergy : state.aiEnergy;
    if (hand.isEmpty || energy < 1) return const [];
    const span = BattleConfig.fieldW - 2 * _margin;
    final x = _margin + _rng.nextInt(span.toInt()).toDouble();
    final y = owner == Owner.me ? BattleConfig.meSpawnY : BattleConfig.aiSpawnY;
    _lastDeployTick = tick;
    return [DeployInput(cardId: hand.first, pos: Vec2(x, y), tick: tick)];
  }
}
