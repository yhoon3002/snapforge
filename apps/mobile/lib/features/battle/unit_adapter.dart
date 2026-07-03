import '../../data/models/game_models.dart';
import 'sim/unit_spec.dart';

/// OwnedCard → 순수 시뮬 UnitSpec. 사이클 B의 핵심 seam.
/// cost=스탯 파생 deckCost, effect=카드 효과(사이클 C).
UnitSpec toUnitSpec(OwnedCard c) => UnitSpec(
      cardId: c.id,
      element: c.element,
      attack: c.attack,
      health: c.health,
      speed: c.speed,
      special: c.special,
      cost: c.deckCost,
      effect: c.effect,
      attackType: c.attackType,
    );

DeckSpec toDeckSpec(List<OwnedCard> cards) =>
    DeckSpec([for (final c in cards) toUnitSpec(c)]);
