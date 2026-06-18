import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';
import 'vec2.dart';

/// 플레이어 입력 Commander. UI가 enqueueDeploy(cardId, pos)로 의도 적재 →
/// decide()가 적용 시점 틱으로 스탬프해 비운다. 러너/시뮬 무변경(meCommander).
class HumanCommander extends Commander {
  final List<_DeployIntent> _queued = [];

  void enqueueDeploy(String cardId, Vec2 pos) =>
      _queued.add(_DeployIntent(cardId, pos));

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (_queued.isEmpty) return const [];
    final out = <BattleInput>[
      for (final q in _queued)
        DeployInput(cardId: q.cardId, pos: q.pos, tick: tick)
    ];
    _queued.clear();
    return out;
  }
}

class _DeployIntent {
  final String cardId;
  final Vec2 pos;
  _DeployIntent(this.cardId, this.pos);
}
