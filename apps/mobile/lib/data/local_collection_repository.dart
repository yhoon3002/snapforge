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
      for (final m in metas) {
        try {
          final map = m as Map<String, dynamic>;
          final id = map['id'] as String;
          Uint8List? art;
          final imgf = _imageFile(id);
          if (imgf.existsSync()) art = await imgf.readAsBytes();
          out.add(OwnedCard.fromJson(map, artBytes: art));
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
      await _writeJson();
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
