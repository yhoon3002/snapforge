import 'package:flutter/foundation.dart';

import 'models/game_models.dart';
import 'mock/mock_data.dart';

/// 활성 덱 인메모리 상태(데이터 심).
///
/// 추후 riverpod provider + 생성 클라이언트로 구현만 교체하고
/// UI 구독부(ListenableBuilder)는 유지한다.
class DeckStore extends ChangeNotifier {
  List<OwnedCard> _activeDeck = _seedFromMock();

  /// 외부에서 수정 불가한 활성 덱 뷰.
  List<OwnedCard> get activeDeck => List.unmodifiable(_activeDeck);

  /// 현재 활성 덱의 코스트 합계.
  int get budgetUsed => _activeDeck.fold(0, (sum, c) => sum + c.deckCost);

  /// 활성 덱을 교체하고 구독자에 통지.
  void save(List<OwnedCard> cards) {
    _activeDeck = List.of(cards);
    notifyListeners();
  }

  /// mockDeck의 카드 이름을 mockCollection의 OwnedCard로 해석해 시드.
  // TODO(backend): 이름 키 대신 카드 id로 매칭하도록 교체.
  static List<OwnedCard> _seedFromMock() {
    final byName = {for (final c in mockCollection) c.name: c};
    return [
      for (final c in mockDeck.cards)
        if (byName[c.name] != null) byName[c.name]!,
    ];
  }
}

/// 앱 전역 단일 인스턴스.
final deckStore = DeckStore();
