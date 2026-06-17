import 'battle_field.dart';
import 'battle_state.dart';
import 'commander.dart';
import 'input.dart';

/// 플레이어 입력 Commander. UI가 enqueueDeploy로 의도를 적재하면
/// decide()가 적용 시점 틱으로 스탬프해 비운다. 러너/시뮬 무변경(meCommander 자리).
class HumanCommander extends Commander {
  final List<_DeployIntent> _queued = [];

  void enqueueDeploy(String cardId, Lane lane, double? depthY) =>
      _queued.add(_DeployIntent(cardId, lane, depthY));

  @override
  List<BattleInput> decide(BattleState state, int tick) {
    if (_queued.isEmpty) return const [];
    final out = <BattleInput>[
      for (final q in _queued)
        DeployInput(cardId: q.cardId, lane: q.lane, depthY: q.depthY, tick: tick)
    ];
    _queued.clear();
    return out;
  }
}

class _DeployIntent {
  final String cardId;
  final Lane lane;
  final double? depthY;
  _DeployIntent(this.cardId, this.lane, this.depthY);
}
