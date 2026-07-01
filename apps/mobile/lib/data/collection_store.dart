import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'collection_repository.dart';
import 'local_collection_repository.dart';
import 'mock/mock_data.dart';
import 'models/game_models.dart';

/// 컬렉션(소유 카드) 스토어. mock 코드 시드 + 촬영 카드(영속).
/// 영속 백엔드는 CollectionRepository 뒤(지금 Local, 미래 Server).
class CollectionStore extends ChangeNotifier {
  CollectionStore({CollectionRepository? repository}) : _repo = repository;

  CollectionRepository? _repo;
  final List<OwnedCard> _cards = List.of(mockCollection);

  List<OwnedCard> get cards => List.unmodifiable(_cards);

  /// 촬영 카드 백그라운드 로드 → 앞에 prepend. main에서 await 없이 호출.
  Future<void> init() async {
    _repo ??= LocalCollectionRepository(await getApplicationDocumentsDirectory());
    final captured = await _repo!.loadCaptured();
    if (captured.isEmpty) return;
    _cards.insertAll(0, captured); // 촬영이 mock 앞
    notifyListeners();
  }

  void add(OwnedCard card) {
    _cards.insert(0, card); // 즉시 UI
    notifyListeners();
    unawaited(_repo?.addCaptured(card)); // best-effort 영속
  }
}

final collectionStore = CollectionStore();
