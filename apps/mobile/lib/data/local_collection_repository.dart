import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'collection_repository.dart';
import 'models/game_models.dart';

const int kCollectionSchemaVersion = 1;

final _safeId = RegExp(r'^[A-Za-z0-9_-]+$');

/// JSON 메타(collection.json) + 카드별 이미지 파일(collection_images/<id>.png).
/// 촬영 카드만. 쓰기는 직렬화(Future 체인) + 원자적(.tmp→rename).
class LocalCollectionRepository implements CollectionRepository {
  LocalCollectionRepository(this._baseDir);

  final Directory _baseDir;
  List<OwnedCard>? _cache; // 로드된 촬영 카드(최신 우선)
  Future<void> _writeChain = Future.value(); // 직렬화 락

  File get _jsonFile => File('${_baseDir.path}/collection.json');
  Directory get _imagesDir => Directory('${_baseDir.path}/collection_images');
  File _imageFile(String id) => File('${_imagesDir.path}/$id.png');
  // <id>.<kind>.png — _safeId가 점(.)을 금지하므로 다른 카드/파일과 충돌 불가.
  File _poseFile(String id, String kind) => File('${_imagesDir.path}/$id.$kind.png');
  // walk 위임 래퍼(경로 불변: <id>.walk.png).
  File _walkFile(String id) => _poseFile(id, 'walk');

  @override
  Future<List<OwnedCard>> loadCaptured() async {
    if (_cache != null) return List.of(_cache!);
    _cache = await _readFromDisk();
    return List.of(_cache!);
  }

  Future<List<OwnedCard>> _readFromDisk() async {
    try {
      if (!_jsonFile.existsSync()) return [];
      final root = jsonDecode(await _jsonFile.readAsString());
      if (root is! Map || root['schemaVersion'] != kCollectionSchemaVersion) {
        await _reset();
        return [];
      }
      final metas = (root['cards'] as List);
      final out = <OwnedCard>[];
      // kind별 포즈 하이드레이트: walk + attack — 같은 <id>.<kind>.png 패턴.
      for (final m in metas) {
        try {
          final map = m as Map<String, dynamic>;
          final id = map['id'] as String;
          Uint8List? art;
          final imgf = _imageFile(id);
          if (imgf.existsSync()) art = await imgf.readAsBytes();
          Uint8List? walk;
          final wf = _poseFile(id, 'walk');
          if (wf.existsSync()) walk = await wf.readAsBytes();
          Uint8List? attackArt;
          final af = _poseFile(id, 'attack');
          if (af.existsSync()) attackArt = await af.readAsBytes();
          out.add(OwnedCard.fromJson(map,
              artBytes: art, walkArtBytes: walk, attackArtBytes: attackArt));
        } catch (_) {
          continue; // 개별 항목 손상 → 스킵, 나머지 계속 로드
        }
      }
      return out;
    } catch (_) {
      return []; // 파일 전체 손상/파싱 실패 → 빈 목록(크래시 금지)
    }
  }

  Future<void> _reset() async {
    if (_jsonFile.existsSync()) await _jsonFile.delete();
    if (_imagesDir.existsSync()) await _imagesDir.delete(recursive: true);
  }

  @override
  Future<void> addCaptured(OwnedCard card) {
    return _enqueue(() async {
      if (!_safeId.hasMatch(card.id)) return; // 불량 id persist 스킵
      _cache ??= await _readFromDisk();
      if (card.artBytes != null) {
        await _imagesDir.create(recursive: true);
        await _imageFile(card.id).writeAsBytes(card.artBytes!, flush: true);
      }
      _cache!.removeWhere((c) => c.id == card.id);
      _cache!.insert(0, card); // 최신 우선
      await _writeJson();
    });
  }

  @override
  Future<void> removeCaptured(String id) {
    return _enqueue(() async {
      if (!_safeId.hasMatch(id)) return; // path-traversal 방어
      _cache ??= await _readFromDisk();
      _cache!.removeWhere((c) => c.id == id);
      final imgf = _imageFile(id);
      if (imgf.existsSync()) await imgf.delete();
      final wf = _walkFile(id);
      if (wf.existsSync()) await wf.delete();
      final af = _poseFile(id, 'attack');
      if (af.existsSync()) await af.delete();
      await _writeJson();
    });
  }

  @override
  Future<void> addWalk(String id, Uint8List walkBytes) =>
      addPose('walk', id, walkBytes);

  /// kind별 포즈 이미지 저장(<id>.<kind>.png). walk는 CollectionRepository.addWalk
  /// (인터페이스, 위 위임 래퍼)로 노출됨 — 이 메서드 자체는 인터페이스 확장 없이
  /// LocalCollectionRepository 전용 추가 API(기존 CollectionRepository 구현체,
  /// 예: 테스트의 _FakeRepo는 addWalk만 구현하면 되고 무변경으로 유지됨).
  /// attack 저장은 T5가 이 메서드를 kind='attack'으로 직접 호출.
  Future<void> addPose(String kind, String id, Uint8List bytes) {
    return _enqueue(() async {
      if (!_safeId.hasMatch(id)) return; // 경로우회 방어
      _cache ??= await _readFromDisk();
      await _imagesDir.create(recursive: true);
      await _poseFile(id, kind).writeAsBytes(bytes, flush: true);
      if (kind == 'walk') {
        final i = _cache!.indexWhere((c) => c.id == id);
        if (i >= 0) _cache![i] = _cache![i].copyWith(walkArtBytes: bytes);
      } else if (kind == 'attack') {
        final i = _cache!.indexWhere((c) => c.id == id);
        if (i >= 0) _cache![i] = _cache![i].copyWith(attackArtBytes: bytes);
      }
    });
  }

  /// 직렬화: 각 작업이 이전 작업 완료 후 실행(동시 add torn write 방지).
  Future<void> _enqueue(Future<void> Function() op) {
    final next = _writeChain.then((_) => op());
    _writeChain = next.catchError((_) {}); // 한 작업 실패가 체인을 안 끊게
    return next;
  }

  /// 원자적 쓰기: .tmp에 쓴 뒤 rename.
  Future<void> _writeJson() async {
    await _baseDir.create(recursive: true);
    final tmp = File('${_jsonFile.path}.tmp');
    await tmp.writeAsString(
        jsonEncode({
          'schemaVersion': kCollectionSchemaVersion,
          'cards': [for (final c in _cache!) c.toJson()],
        }),
        flush: true);
    await tmp.rename(_jsonFile.path);
  }
}
