import '../../../data/models/attack_type.dart';
import '../../../data/models/card_element.dart';
import '../../../data/models/effect_id.dart';

export '../../../data/models/effect_id.dart' show EffectId;

/// 시뮬 입력 계약(순수). OwnedCard→UnitSpec 어댑터는 사이클 B.
class UnitSpec {
  final String cardId;
  final CardElement element;
  final int attack;
  final int health;
  final int speed;
  final int special;
  final int cost; // 배치 에너지 비용 = deckCost(1–9)
  final EffectId effect;
  final AttackType attackType; // 병종(사거리 확장 v1). 기본 melee.
  const UnitSpec({
    required this.cardId,
    required this.element,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
    required this.cost,
    this.effect = EffectId.none,
    this.attackType = AttackType.melee,
  });
}

/// 한 진영의 덱(배치 후보 8장). 핸드 큐의 소스.
class DeckSpec {
  final List<UnitSpec> cards;
  const DeckSpec(this.cards);
}
