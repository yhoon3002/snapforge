import '../../data/models/game_models.dart';
import 'sim/unit_spec.dart';

/// OwnedCard → 순수 시뮬 UnitSpec. 사이클 B의 핵심 seam.
/// cost=레어도 파생 deckCost, effect는 사이클 C까지 none.
UnitSpec toUnitSpec(OwnedCard c) => UnitSpec(
      cardId: c.id,
      element: c.element,
      attack: c.attack,
      health: c.health,
      speed: c.speed,
      special: c.special,
      cost: c.deckCost,
    );

DeckSpec toDeckSpec(List<OwnedCard> cards) =>
    DeckSpec([for (final c in cards) toUnitSpec(c)]);
