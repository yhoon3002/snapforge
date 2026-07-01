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
  bool _initialized = false;

  List<OwnedCard> get cards => List.unmodifiable(_cards);

  /// 촬영 카드 백그라운드 로드 → 앞에 prepend. main에서 await 없이 호출.
  /// 멱등: 두 번 호출해도 prepend는 1회만.
  Future<void> init() async {
    if (_initialized) return;
    _initialized = true;
    try {
      _repo ??= LocalCollectionRepository(await getApplicationDocumentsDirectory());
      final captured = await _repo!.loadCaptured();
      if (captured.isEmpty) return;
      _cards.insertAll(0, captured); // 촬영이 mock 앞
      // finding I 가드: add()가 init 갭에 겹치면 같은 id가 add·captured 양쪽에 들어와
      // 이중 prepend됨 → id 중복 제거(첫 항목=captured 유지). 비현실적이나 싸고 확실.
      final seen = <String>{};
      _cards.retainWhere((c) => seen.add(c.id));
      notifyListeners();
    } catch (e, st) {
      debugPrint('CollectionStore.init failed (mock-only this session): $e\n$st');
    }
  }

  void add(OwnedCard card) {
    _cards.insert(0, card); // 즉시 UI
    notifyListeners();
    _repo?.addCaptured(card).ignore(); // best-effort 영속 (오류 삼킴)
  }
}

final collectionStore = CollectionStore();
