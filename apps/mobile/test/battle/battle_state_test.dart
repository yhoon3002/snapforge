import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/sim/input.dart';
import 'package:snapforge/features/battle/sim/battle_state.dart';
import 'package:snapforge/features/battle/sim/battle_field.dart';
import 'package:snapforge/features/battle/sim/vec2.dart';
import 'package:snapforge/data/models/card_element.dart';

void main() {
  test('DeployInput 필드', () {
    const d = DeployInput(cardId: 'c1', lane: Lane.left, tick: 5);
    expect(d.cardId, 'c1');
    expect(d.lane, Lane.left);
    expect(d.depthY, isNull);
  });
  test('BattleState 기본 필드 + ASCII 덤프에 타워/유닛 표시', () {
    final snap = BattleState(
      tick: 0,
      phase: BattlePhase.playing,
      result: null,
      entities: [
        EntitySnapshot(
            id: 1,
            cardId: 'u',
            owner: Owner.me,
            pos: const Vec2(180, 336),
            hp: 40,
            maxHp: 40,
            state: 'moving',
            element: CardElement.metal,
            isStructure: false,
            isKing: false,
            lane: Lane.center,
            facing: const Vec2(0, -1)),
        EntitySnapshot(
            id: 2,
            cardId: 'king',
            owner: Owner.ai,
            pos: const Vec2(180, 48),
            hp: 600,
            maxHp: 600,
            state: 'attacking',
            element: CardElement.metal,
            isStructure: true,
            isKing: true,
            lane: Lane.center,
            facing: const Vec2(0, 0)),
      ],
      meEnergy: 5,
      aiEnergy: 5,
      meHand: const ['a', 'b', 'c', 'd'],
      aiHand: const ['a', 'b', 'c', 'd'],
      meCrowns: 0,
      aiCrowns: 0,
      timeRemainingTicks: 5400,
    );
    final dump = snap.debugAsciiField();
    expect(dump, contains('K')); // 킹 표시
    expect(dump, isNotEmpty);
    expect(dump, contains('tick 0'));
  });
}
