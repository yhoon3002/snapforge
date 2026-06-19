import 'package:flutter/foundation.dart';

import 'mock/mock_data.dart';
import 'models/game_models.dart';

/// 컬렉션(소유 카드) 인메모리 스토어. mock 시드 + 생성 카드 add.
/// deckStore 패턴 동형. (영속성·dedup 없음 — thin-slice.)
class CollectionStore extends ChangeNotifier {
  final List<OwnedCard> _cards = List.of(mockCollection);

  List<OwnedCard> get cards => List.unmodifiable(_cards);

  void add(OwnedCard card) {
    _cards.insert(0, card); // 최신이 앞
    notifyListeners();
  }
}

final collectionStore = CollectionStore();
