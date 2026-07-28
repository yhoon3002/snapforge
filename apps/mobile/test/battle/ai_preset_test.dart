import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/battle/ai_preset.dart';

void main() {
  test('aiPresetDeck: 8장, cardId 유니크', () {
    final deck = aiPresetDeck();
    expect(deck.cards.length, 8);
    final ids = deck.cards.map((c) => c.cardId).toSet();
    expect(ids.length, 8); // 중복 없음
  });

  test('aiPresetDeck: 예산 40(=kDeckBudgetMax 경계) — 명시4 재시드 가드', () {
    final deck = aiPresetDeck();
    final budget = deck.cards.fold<int>(0, (s, c) => s + c.cost);
    expect(budget, 40); // 헤비 중심 1+2+4+5+6+6+7+9
    expect(budget, lessThanOrEqualTo(kDeckBudgetMax));
  });

  test('aiPresetDeck: 효과 트리오(heal·explode·shield) 포함 유지', () {
    final effects = aiPresetDeck().cards.map((c) => c.effect).toSet();
    expect(effects.contains(EffectId.healAura), isTrue);
    expect(effects.contains(EffectId.explode), isTrue);
    expect(effects.contains(EffectId.shield), isTrue);
  });
}
