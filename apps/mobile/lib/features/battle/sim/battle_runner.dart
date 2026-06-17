import 'battle_sim.dart';
import 'commander.dart';
import 'input.dart';

/// sim + 두 Commander를 묶어 매 틱 입력 수집 → 적용 → tick.
/// me 입력은 sim.applyInput, ai 입력은 sim.deployAi로 라우팅(동일 규칙).
class BattleRunner {
  final BattleSim sim;
  final Commander meCommander;
  final Commander aiCommander;

  BattleRunner({
    required this.sim,
    required this.meCommander,
    required this.aiCommander,
  });

  void step() {
    if (sim.result != null) return;
    final s = sim.state;
    final tick = s.tick;
    for (final input in meCommander.decide(s, tick)) {
      sim.applyInput(input);
    }
    for (final input in aiCommander.decide(s, tick)) {
      if (input is DeployInput) sim.deployAi(input);
    }
    sim.tick();
  }
}
