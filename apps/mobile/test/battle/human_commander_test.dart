import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/human_commander.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';

BattleState _emptyState(int tick) => BattleState(
      tick: tick,
      phase: BattlePhase.playing,
      result: null,
      entities: const [],
      meEnergy: 10,
      aiEnergy: 10,
      meHand: const ['a', 'b', 'c', 'd'],
      aiHand: const ['a', 'b', 'c', 'd'],
      meCrowns: 0,
      aiCrowns: 0,
      timeRemainingTicks: 100,
    );

void main() {
  test('enqueue한 의도를 decide가 비우며 적용 틱으로 스탬프', () {
    final h = HumanCommander();
    h.enqueueDeploy('a', Lane.left, 400);
    final out = h.decide(_emptyState(42), 42);
    expect(out.length, 1);
    final d = out.first as DeployInput;
    expect(d.cardId, 'a');
    expect(d.lane, Lane.left);
    expect(d.depthY, 400);
    expect(d.tick, 42); // 적용 시점 틱 스탬프
    expect(h.decide(_emptyState(43), 43), isEmpty); // 큐 비워짐
  });
}
