import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/battle/ai_preset.dart';

void main() {
  test('aiPresetDeck: 8장, cardId 유니크', () {
    final deck = aiPresetDeck();
    expect(deck.cards.length, 8);
    final ids = deck.cards.map((c) => c.cardId).toSet();
    expect(ids.length, 8); // 중복 없음
  });
}
