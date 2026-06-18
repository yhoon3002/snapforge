import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/battle_sim.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

DeckSpec _deck() => DeckSpec([
      for (var i = 0; i < 8; i++)
        UnitSpec(
            cardId: 'c$i',
            element: CardElement.metal,
            attack: 40,
            health: 60,
            speed: 30,
            special: 10,
            cost: 1)
    ]);

/// 동일 시나리오를 구동해 매 틱 ASCII 덤프 문자열을 누적 반환.
String runScenario() {
  final sim = BattleSim(meDeck: _deck(), aiDeck: _deck(), seed: 99);
  final buf = StringBuffer();
  for (var t = 0; t < 300; t++) {
    if (t == 1) {
      sim.applyInput(DeployInput(
          cardId: sim.state.meHand.first, pos: const Vec2(180, 400), tick: t));
    }
    if (t == 30) {
      sim.deployAi(DeployInput(
          cardId: sim.state.aiHand.first, pos: const Vec2(180, 240), tick: t));
    }
    sim.tick();
    if (t % 60 == 0) buf.write(sim.state.debugAsciiField());
  }
  return buf.toString();
}

void main() {
  test('리플레이 결정성: 동일 입력/시드 → 동일 덤프', () {
    expect(runScenario(), runScenario());
  });

  test('전개 검증: 중앙 교전이 일어나고 덤프에 양측 유닛이 등장', () {
    final dump = runScenario();
    expect(dump, contains('O')); // me 유닛
    expect(dump, contains('o')); // ai 유닛
    expect(dump, contains('tick'));
  });
}
