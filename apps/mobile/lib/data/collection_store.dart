import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import 'collection_repository.dart';
import 'local_collection_repository.dart';
import 'mock/mock_data.dart';
import 'models/game_models.dart';
import 'walk_pose_service.dart';

/// 컬렉션(소유 카드) 스토어. mock 코드 시드 + 촬영 카드(영속).
/// 영속 백엔드는 CollectionRepository 뒤(지금 Local, 미래 Server).
class CollectionStore extends ChangeNotifier {
  CollectionStore({
    CollectionRepository? repository,
    WalkPoseClient? walkClient,
    PoseClient? attackClient,
    List<Duration>? pollSchedule,
  })  : _repo = repository,
        _walkClient = walkClient,
        _attackClient = attackClient,
        _pollSchedule = pollSchedule ??
            const [Duration(seconds: 2), Duration(seconds: 6), Duration(seconds: 15)];

  CollectionRepository? _repo;
  WalkPoseClient? _walkClient;
  PoseClient? _attackClient;
  final List<Duration> _pollSchedule; // 수집 세션 내 몇 회 폴(미완료→다음 세션 init 재개)
  // 동시 호출 dedup: "kind:id"별 in-flight Future 공유(중복 호출자도 동일 완료를 기다림).
  final Map<String, Future<void>> _poseInFlight = {};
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
      for (final c in captured) {
        if (c.walkArtBytes == null) ensurePose('walk', c); // fire-and-forget 재개
        if (c.attackArtBytes == null) ensurePose('attack', c);
      }
    } catch (e, st) {
      debugPrint('CollectionStore.init failed (mock-only this session): $e\n$st');
    }
  }

  void add(OwnedCard card) {
    _cards.insert(0, card); // 즉시 UI
    notifyListeners();
    _repo?.addCaptured(card).ignore(); // best-effort 영속 (오류 삼킴)
    ensurePose('walk', card); // walk 백그라운드 생성 발사(비블로킹)
    ensurePose('attack', card); // attack 백그라운드 생성 발사(비블로킹)
  }

  /// walk 포즈 요청 → 상한 폴링 → ready면 로컬 저장·카드 갱신·notify.
  /// ensurePose('walk', card)의 위임 래퍼(기존 클라 테스트가 이 이름·시그니처를 pin).
  Future<void> ensureWalk(OwnedCard card) => ensurePose('walk', card);

  /// 일반화된 포즈 확보(kind='walk'|'attack'…). no-throw(촬영/전투 안 막음).
  /// 미완료면 조용히 종료(다음 세션 init 재개).
  /// 동시 호출은 같은 in-flight Future를 공유(dedup: "kind:id"당 요청 1회, 호출자 전원이 완료를 기다림).
  Future<void> ensurePose(String kind, OwnedCard card) {
    if (card.canonicalKey.isEmpty || _hasPose(kind, card)) {
      return Future.value();
    }
    final key = '$kind:${card.id}';
    final inFlight = _poseInFlight[key];
    if (inFlight != null) return inFlight;
    final future = _runEnsurePose(kind, card);
    _poseInFlight[key] = future;
    return future;
  }

  /// kind별로 이미 포즈 아트가 있는지(있으면 재요청 스킵).
  bool _hasPose(String kind, OwnedCard card) {
    if (kind == 'walk') return card.walkArtBytes != null;
    if (kind == 'attack') return card.attackArtBytes != null;
    return false;
  }

  Future<void> _runEnsurePose(String kind, OwnedCard card) async {
    try {
      if (kind == 'walk') {
        // walk는 반드시 주입된 WalkPoseClient(_walkClient)의 requestWalk/pollWalk를
        // 통해야 함 — collection_store_walk_test.dart의 _FakeClient는 이 두 메서드만
        // 구현하므로, 여기서 다른 제네릭 클라이언트 메서드로 갈아타면 안 됨(게이트).
        _walkClient ??= HttpWalkPoseClient();
        await _walkClient!.requestWalk(card.canonicalKey);
        for (final delay in _pollSchedule) {
          await Future<void>.delayed(delay);
          final bytes = await _walkClient!.pollWalk(card.canonicalKey);
          if (bytes != null) {
            _applyPose(kind, card.id, bytes);
            return;
          }
        }
        return;
      }
      if (kind == 'attack') {
        _attackClient ??= HttpWalkPoseClient();
        await _attackClient!.requestPose('attack', card.canonicalKey);
        for (final delay in _pollSchedule) {
          await Future<void>.delayed(delay);
          final bytes = await _attackClient!.pollPose('attack', card.canonicalKey);
          if (bytes != null) {
            _applyPose(kind, card.id, bytes);
            return;
          }
        }
        return;
      }
    } catch (_) {
      // no-throw: 다음 세션 init에서 재개
    } finally {
      _poseInFlight.remove('$kind:${card.id}');
    }
  }

  void _applyPose(String kind, String id, Uint8List bytes) {
    final i = _cards.indexWhere((c) => c.id == id);
    if (i < 0) return;
    if (kind == 'walk') {
      _cards[i] = _cards[i].copyWith(walkArtBytes: bytes);
      _repo?.addWalk(id, bytes).ignore();
    } else if (kind == 'attack') {
      _cards[i] = _cards[i].copyWith(attackArtBytes: bytes);
      // CollectionRepository 인터페이스엔 addWalk만 있음(기존 walk 테스트의 최소 fake가
      // 안 깨지게 인터페이스 자체는 무변경) — attack 저장은 LocalCollectionRepository
      // 구체타입에서만(있으면) 수행. fake repo 주입 테스트는 이 저장을 스킵(best-effort).
      final r = _repo;
      if (r is LocalCollectionRepository) r.addPose('attack', id, bytes).ignore();
    }
    notifyListeners();
  }

  /// 재생성 성공(카드 상세 [아트 재생성]): 카드 아트 교체 + 포즈 비움 → notify →
  /// 포즈 재킥(motionPending 게이트가 재편성 불가 처리, ensurePose가 walk/attack 재생성).
  void applyRegeneratedArt(String id, Uint8List artBytes) {
    final i = _cards.indexWhere((c) => c.id == id);
    if (i < 0) return;
    final card = _cards[i].withRegeneratedArt(artBytes);
    _cards[i] = card;
    _repo?.addCaptured(card).ignore(); // best-effort 재영속
    notifyListeners();
    ensurePose('walk', card);
    ensurePose('attack', card);
  }

  /// 촬영 카드 삭제(상세 [카드 삭제]): 목록에서 제거 + 로컬 파일 삭제(best-effort).
  void removeCaptured(OwnedCard card) {
    _cards.removeWhere((c) => c.id == card.id);
    notifyListeners();
    _repo?.removeCaptured(card.id).ignore();
  }
}

final collectionStore = CollectionStore();
