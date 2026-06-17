/// 카드 원소 타입. 순수 Dart(시뮬·UI 공용). UI 색/라벨 헬퍼는 game_models.dart에 둔다.
enum CardElement { metal, organic, liquid, electronic, mineral }

/// 타입 상성 배수. 금속>유기물>액체>전자>광물>금속(단일 순환).
/// 유리 1.3 / 불리 0.8 / 그 외 1.0.
double elementMultiplier(CardElement attacker, CardElement defender) {
  const beats = <CardElement, CardElement>{
    CardElement.metal: CardElement.organic,
    CardElement.organic: CardElement.liquid,
    CardElement.liquid: CardElement.electronic,
    CardElement.electronic: CardElement.mineral,
    CardElement.mineral: CardElement.metal,
  };
  if (beats[attacker] == defender) return 1.3;
  if (beats[defender] == attacker) return 0.8;
  return 1.0;
}
