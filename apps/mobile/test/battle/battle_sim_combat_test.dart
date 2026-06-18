import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

// 체력 200: 타워 사거리(80)에서 도달 전 죽지 않고 타워에 피해를 주도록(테스트 신뢰성).
DeckSpec _deck(int attack) => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: attack,
            health: 200,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

void main() {
  test('배치한 유닛이 전진해 적 레인타워 HP를 깎는다', () {
    final sim =
        BattleSim(meDeck: _deck(40), aiDeck: _deck(40), seed: 1);
    sim.applyInput(DeployInput(
        cardId: sim.state.meHand.first, pos: const Vec2(72, 400), tick: 1));
    final towerHp0 = sim.state.entities
        .firstWhere((e) => e.isStructure && !e.isKing &&
            e.owner == Owner.ai && e.pos.x == 72) // 좌측 타워(x=72)
        .hp;
    for (var i = 0; i < 600; i++) {
      sim.tick();
    }
    final tower = sim.state.entities.where((e) =>
        e.isStructure && !e.isKing && e.owner == Owner.ai && e.pos.x == 72);
    final damaged = tower.isEmpty || tower.first.hp < towerHp0;
    expect(damaged, isTrue);
  });
  test('구조물 파괴 시 공격측 crown 증가', () {
    final sim =
        BattleSim(meDeck: _deck(60), aiDeck: _deck(5), seed: 1);
    for (var t = 0; t < 1200; t++) {
      if (t % 30 == 1) {
        sim.applyInput(DeployInput(
            cardId: sim.state.meHand.first, pos: const Vec2(72, 400), tick: t));
      }
      sim.tick();
      if (sim.state.meCrowns > 0) break;
    }
    expect(sim.state.meCrowns, greaterThan(0));
  });
}
