import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/card_element.dart';

void main() {
  group('elementMultiplier', () {
    test('상성 우위는 1.3 (금속→유기물 등 순환)', () {
      expect(elementMultiplier(CardElement.metal, CardElement.organic), 1.3);
      expect(elementMultiplier(CardElement.organic, CardElement.liquid), 1.3);
      expect(elementMultiplier(CardElement.liquid, CardElement.electronic), 1.3);
      expect(elementMultiplier(CardElement.electronic, CardElement.mineral), 1.3);
      expect(elementMultiplier(CardElement.mineral, CardElement.metal), 1.3);
    });
    test('상성 열위는 0.8', () {
      expect(elementMultiplier(CardElement.organic, CardElement.metal), 0.8);
      expect(elementMultiplier(CardElement.metal, CardElement.mineral), 0.8);
    });
    test('그 외(동일·비순환)는 1.0', () {
      expect(elementMultiplier(CardElement.metal, CardElement.metal), 1.0);
      expect(elementMultiplier(CardElement.metal, CardElement.electronic), 1.0);
    });
  });
}
