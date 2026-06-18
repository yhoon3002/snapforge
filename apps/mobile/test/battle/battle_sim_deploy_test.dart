import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

UnitSpec _c(String id, int cost) => UnitSpec(
    cardId: id,
    element: CardElement.metal,
    attack: 20,
    health: 40,
    speed: 20,
    special: 10,
    cost: cost);

DeckSpec _deck() => DeckSpec([
      for (var i = 0; i < 8; i++) _c('c$i', 2),
    ]);

BattleSim _sim() =>
    BattleSim(meDeck: _deck(), aiDeck: _deck(), seed: 1);

void main() {
  test('초기 상태: 양측 타워 6개, 핸드 4장, 에너지 시작값', () {
    final s = _sim().state;
    expect(s.entities.where((e) => e.isStructure).length, 6);
    expect(s.meHand.length, 4);
    expect(s.meEnergy, 5.0);
    expect(s.tick, 0);
  });
  test('에너지 재생: 30틱 후 = 30*regen (config 파생, 페이싱 튜닝 무관)', () {
    final sim = _sim();
    for (var i = 0; i < 30; i++) {
      sim.tick();
    }
    expect(
        sim.state.meEnergy,
        closeTo(BattleConfig.energyStart + 30 * BattleConfig.energyRegenPerTick,
            1e-9));
  });
  test('배치: 핸드 카드 cost 차감 + 유닛 스폰 + 핸드 큐 순환', () {
    final sim = _sim();
    final firstCard = sim.state.meHand.first; // 'c0'
    sim.applyInput(
        DeployInput(cardId: firstCard, pos: const Vec2(180, 400), tick: 1));
    sim.tick();
    final s = sim.state;
    expect(s.entities.any((e) => !e.isStructure && e.owner == Owner.me), isTrue);
    expect(
        s.meEnergy,
        closeTo(
            BattleConfig.energyStart + BattleConfig.energyRegenPerTick - 2,
            1e-9)); // +regen -cost(2), config 파생
    expect(s.meHand.contains(firstCard), isFalse); // 큐 뒤로
    expect(s.meHand.length, 4);
  });
  test('에너지 부족 시 배치 거부(스폰 없음)', () {
    final sim = BattleSim(
        meDeck: DeckSpec([for (var i = 0; i < 8; i++) _c('c$i', 4)]),
        aiDeck: _deck(),
        seed: 1);
    final hand = sim.state.meHand;
    sim.applyInput(DeployInput(cardId: hand[0], pos: const Vec2(72, 400), tick: 1));
    sim.applyInput(DeployInput(cardId: hand[1], pos: const Vec2(288, 400), tick: 1));
    sim.tick();
    final myUnits =
        sim.state.entities.where((e) => !e.isStructure && e.owner == Owner.me);
    expect(myUnits.length, 1); // 두 번째는 에너지 부족으로 거부
  });
}
