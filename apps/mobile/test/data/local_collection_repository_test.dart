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

  test('removeCaptured: path-traversal id는 무시(센티넬 파일 보존)', () async {
    // sentinel 파일을 baseDir 바로 아래에 생성(collection_images/ 밖)
    final sentinel = File('${dir.path}/secret.png');
    await sentinel.writeAsBytes(Uint8List.fromList([1, 2, 3]));
    final repo = LocalCollectionRepository(dir);
    // '../secret' → <imagesDir>/../secret.png = <baseDir>/secret.png 에 해당
    await repo.removeCaptured('../secret'); // throw 없어야 함
    expect(sentinel.existsSync(), isTrue); // 센티넬 파일 살아있어야 함
  });

  test('walk round-trip: addWalk 후 load가 walkArtBytes 하이드레이트', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-1', art: Uint8List.fromList([1])));
    final walk = Uint8List.fromList([5, 6, 7]);
    await repo.addWalk('gen-1', walk);
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.walkArtBytes, walk);
    expect(loaded.single.artBytes, Uint8List.fromList([1])); // idle 무변경
  });

  test('회귀: walk 없는 카드는 walkArtBytes null (idle 경로 무변경)', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-2', art: Uint8List.fromList([2])));
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.walkArtBytes, isNull);
    expect(loaded.single.artBytes, Uint8List.fromList([2]));
  });

  test('removeCaptured가 walk 파일도 삭제', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-3', art: Uint8List.fromList([3])));
    await repo.addWalk('gen-3', Uint8List.fromList([8]));
    expect(File('${dir.path}/collection_images/gen-3.walk.png').existsSync(), isTrue);
    await repo.removeCaptured('gen-3');
    expect(File('${dir.path}/collection_images/gen-3.walk.png').existsSync(), isFalse);
    expect(File('${dir.path}/collection_images/gen-3.png').existsSync(), isFalse);
  });

  test('addWalk: 불량 id는 저장 스킵(경로우회 방어)', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addWalk('../evil', Uint8List.fromList([1]));
    expect(Directory('${dir.path}/collection_images').existsSync(), isFalse);
  });

  test('부분손상 JSON: 유효 카드 1장 + 손상 1항목 → 유효 카드만 반환', () async {
    final f = File('${dir.path}/collection.json');
    // 손상 항목: id 필드 없는 Map → fromJson의 `j['id'] as String` 에서 throw
    final malformed = {'name': 'bad', 'element': 'metal', 'rarity': 'common',
      'effect': 'none', 'effectName': '', 'effectDesc': '', 'level': 1,
      'attack': 25, 'health': 25, 'speed': 25, 'special': 25, 'canonicalKey': ''};
    // 유효 항목
    final valid = {'id': 'ok-card', 'name': 'good', 'element': 'metal',
      'rarity': 'common', 'effect': 'none', 'effectName': '', 'effectDesc': '',
      'level': 1, 'attack': 25, 'health': 25, 'speed': 25, 'special': 25,
      'canonicalKey': 'k'};
    await f.writeAsString(jsonEncode({
      'schemaVersion': kCollectionSchemaVersion,
      'cards': [malformed, valid],
    }));
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.length, 1);
    expect(loaded.first.id, 'ok-card');
  });

  test('attack round-trip: addPose(attack) 후 load가 attackArtBytes 하이드레이트', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-4', art: Uint8List.fromList([4])));
    final atk = Uint8List.fromList([10, 11, 12]);
    await repo.addPose('attack', 'gen-4', atk);
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.attackArtBytes, atk);
    expect(loaded.single.artBytes, Uint8List.fromList([4])); // idle 무변경
  });

  test('회귀: attack 없는 카드는 attackArtBytes null (idle/walk 경로 무변경)', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-5', art: Uint8List.fromList([5])));
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.attackArtBytes, isNull);
    expect(loaded.single.artBytes, Uint8List.fromList([5]));
  });

  test('walk와 attack 둘 다 독립적으로 하이드레이트', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-6', art: Uint8List.fromList([6])));
    await repo.addWalk('gen-6', Uint8List.fromList([61]));
    await repo.addPose('attack', 'gen-6', Uint8List.fromList([62]));
    final loaded = await LocalCollectionRepository(dir).loadCaptured();
    expect(loaded.single.walkArtBytes, Uint8List.fromList([61]));
    expect(loaded.single.attackArtBytes, Uint8List.fromList([62]));
  });

  test('removeCaptured가 attack 파일도 삭제', () async {
    final repo = LocalCollectionRepository(dir);
    await repo.addCaptured(_card('gen-7', art: Uint8List.fromList([7])));
    await repo.addPose('attack', 'gen-7', Uint8List.fromList([9]));
    expect(File('${dir.path}/collection_images/gen-7.attack.png').existsSync(), isTrue);
    await repo.removeCaptured('gen-7');
    expect(File('${dir.path}/collection_images/gen-7.attack.png').existsSync(), isFalse);
  });
}
