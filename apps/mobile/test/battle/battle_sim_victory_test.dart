import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck(int attack, int health) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: attack,
            health: health,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

void main() {
  test('적 킹 파괴 → 즉시 승리(kingDestroyed)', () {
    final sim = BattleSim(
        meDeck: _deck(200, 400), aiDeck: _deck(1, 10), seed: 1);
    for (var t = 0; t < 5400; t++) {
      if (t % 15 == 1) {
        sim.applyInput(DeployInput(
            cardId: sim.state.meHand.first, lane: Lane.center, tick: t));
      }
      sim.tick();
      if (sim.result != null) break;
    }
    expect(sim.result, isNotNull);
    expect(sim.result!.winner, BattleWinner.me);
    expect(sim.result!.reason, BattleEndReason.kingDestroyed);
  });

  test('타이머 만료 + 무교전 → 무승부(draw)', () {
    final sim = BattleSim(
        meDeck: _deck(20, 40), aiDeck: _deck(20, 40), seed: 1);
    for (var t = 0; t < 5400; t++) {
      sim.tick();
    }
    expect(sim.result, isNotNull);
    expect(sim.result!.winner, BattleWinner.draw);
    expect(sim.result!.reason, BattleEndReason.draw);
  });
}
