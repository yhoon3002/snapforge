import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/local_collection_repository.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _card(String id, {Uint8List? art, String key = 'k'}) => OwnedCard(
      id: id, name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.auto_awesome, level: 1, attack: 25, health: 25, speed: 25,
      special: 25, effectName: '', effectDesc: '', effect: EffectId.none,
      canonicalKey: key, artBytes: art);

void main() {
  late Directory dir;
  setUp(() async => dir = await Directory.systemTemp.createTemp('coll_test'));
  tearDown(() async => dir.existsSync() ? await dir.delete(recursive: true) : null);

  test('round-trip: add 후 load 동일(메타+이미지)', () async {
    final repo = LocalCollectionRepository(dir);
    final art = Uint8List.fromList([9, 8, 7]);
    await repo.addCaptured(_card('gen-1', art: art, key: 'thermos'));
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.length, 1);
    expect(loaded.first.id, 'gen-1');
    expect(loaded.first.canonicalKey, 'thermos');
    expect(loaded.first.artBytes, art);
  });

  test('동시 add 직렬화: 연속 호출 모두 보존(torn write 없음)', () async {
    final repo = LocalCollectionRepository(dir);
    final futures = [
      for (var i = 0; i < 10; i++)
        repo.addCaptured(_card('gen-$i', art: Uint8List.fromList([i])))
    ];
    await Future.wait(futures);
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.length, 10);
    expect(loaded.map((c) => c.id).toSet(), {for (var i = 0; i < 10; i++) 'gen-$i'});
  });

  test('버전 불일치 → 리셋(빈 목록)', () async {
    final f = File('${dir.path}/collection.json');
    await f.writeAsString(jsonEncode({'schemaVersion': 999, 'cards': [
      {'id': 'old', 'name': 'x', 'element': 'metal', 'rarity': 'common',
       'effect': 'none', 'effectName': '', 'effectDesc': '', 'level': 1,
       'attack': 25, 'health': 25, 'speed': 25, 'special': 25, 'canonicalKey': ''}
    ]}));
    expect((await LocalCollectionRepository(dir).loadCaptured()), isEmpty);
  });

  test('이미지 파일 누락 → artBytes null, 크래시 없음', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-x', art: Uint8List.fromList([1])));
    await File('${dir.path}/collection_images/gen-x.png').delete();
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.artBytes, isNull);
  });

  test('손상 JSON → 빈 목록(throw 없음)', () async {
    await File('${dir.path}/collection.json').writeAsString('{not valid');
    expect(await LocalCollectionRepository(dir).loadCaptured(), isEmpty);
  });

  test('id 안전 파일명 가드: 불량 id는 persist 스킵', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('../evil', art: Uint8List.fromList([1])));
    expect(await LocalCollectionRepository(dir).loadCaptured(), isEmpty);
  });

  test('removeCaptured: 메타+이미지 삭제', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-r', art: Uint8List.fromList([1])));
    await repo.removeCaptured('gen-r');
    expect(await LocalCollectionRepository(dir).loadCaptured(), isEmpty);
    expect(File('${dir.path}/collection_images/gen-r.png').existsSync(), isFalse);
  });
}
