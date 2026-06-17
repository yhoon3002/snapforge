import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_runner.dart';
import 'package:snapforge/features/battle/sim/ai_commander.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(int attack) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: attack,
            health: 40,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

void main() {
  test('AI vs AI 풀 매치가 결과로 종료(무한루프 아님)', () {
    final sim = BattleSim(meDeck: _deck(40), aiDeck: _deck(40), seed: 7);
    final runner = BattleRunner(
      sim: sim,
      meCommander: AiCommander(Owner.me, seed: 11),
      aiCommander: AiCommander(Owner.ai, seed: 22),
    );
    var guard = 0;
    while (sim.result == null && guard < 6000) {
      runner.step();
      guard++;
    }
    expect(sim.result, isNotNull);
  });

  test('AI가 에너지 차면 유닛을 배치한다', () {
    final sim = BattleSim(meDeck: _deck(40), aiDeck: _deck(40), seed: 7);
    final runner = BattleRunner(
      sim: sim,
      meCommander: AiCommander(Owner.me, seed: 11),
      aiCommander: AiCommander(Owner.ai, seed: 22),
    );
    var sawUnit = false;
    for (var i = 0; i < 200; i++) {
      runner.step();
      if (sim.state.entities.any((e) => !e.isStructure)) sawUnit = true;
    }
    expect(sawUnit, isTrue);
  });
}
