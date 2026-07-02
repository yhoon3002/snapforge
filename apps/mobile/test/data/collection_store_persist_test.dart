import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_repository.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/mock/mock_data.dart';
import 'package:snapforge/data/models/game_models.dart';

class FakeThrowingRepo implements CollectionRepository {
  @override
  Future<List<OwnedCard>> loadCaptured() async => throw Exception('boom');
  @override
  Future<void> addCaptured(OwnedCard card) async {}
  @override
  Future<void> removeCaptured(String id) async {}
  @override
  Future<void> addWalk(String id, Uint8List walkBytes) async {}
}

class FakeRepo implements CollectionRepository {
  final List<OwnedCard> stored;
  final List<OwnedCard> added = [];
  FakeRepo([this.stored = const []]);
  @override
  Future<List<OwnedCard>> loadCaptured() async => List.of(stored);
  @override
  Future<void> addCaptured(OwnedCard card) async => added.add(card);
  @override
  Future<void> removeCaptured(String id) async {}
  @override
  Future<void> addWalk(String id, Uint8List walkBytes) async {}
}

OwnedCard _cap(String id) => OwnedCard(
    id: id, name: id, element: CardElement.metal, rarity: CardRarity.common,
    icon: Icons.auto_awesome, level: 1, attack: 25, health: 25, speed: 25,
    special: 25, effectName: '', effectDesc: '', effect: EffectId.none);

void main() {
  test('init: 촬영 카드 prepend + mock 공존(촬영이 앞)', () async {
    final store = CollectionStore(repository: FakeRepo([_cap('gen-1')]));
    expect(store.cards.length, mockCollection.length); // init 전엔 mock만
    await store.init();
    expect(store.cards.first.id, 'gen-1'); // 촬영이 앞
    expect(store.cards.length, mockCollection.length + 1);
    expect(store.cards.any((c) => c.id == mockCollection.first.id), isTrue); // mock 유지
  });

  test('add: 인메모리 prepend + notify + repo.addCaptured', () async {
    final repo = FakeRepo();
    final store = CollectionStore(repository: repo);
    var notified = 0;
    store.addListener(() => notified++);
    store.add(_cap('gen-9'));
    expect(store.cards.first.id, 'gen-9');
    expect(notified, 1);
    expect(repo.added.single.id, 'gen-9'); // 영속 호출됨
  });

  test('기존 동작 보존: 기본 cards getter는 mock 시드', () {
    final store = CollectionStore(repository: FakeRepo());
    expect(store.cards.length, mockCollection.length);
  });

  test('init() 멱등: 두 번 호출해도 촬영 카드는 1회만 prepend', () async {
    final store = CollectionStore(repository: FakeRepo([_cap('gen-1')]));
    await store.init();
    await store.init(); // 두 번째 호출 — 무시돼야 함
    expect(store.cards.length, mockCollection.length + 1);
    expect(store.cards.where((c) => c.id == 'gen-1').length, 1);
  });

  test('init() repo 실패 시 throw 없이 완료, mock 보존', () async {
    final store = CollectionStore(repository: FakeThrowingRepo());
    await store.init(); // must not throw
    expect(store.cards.length, mockCollection.length); // mock intact, no captured added
  });

  test('finding I: add()가 init 로드 카드와 같은 id면 이중 prepend 방어(1회만)', () async {
    // 레이스 결과 재현: init이 로드할 카드와 동일 id를 add()로 먼저 넣음.
    final store = CollectionStore(repository: FakeRepo([_cap('gen-1')]));
    store.add(_cap('gen-1')); // 인메모리 [gen-1, ...mock]
    await store.init(); // captured [gen-1] prepend → id 중복 제거로 1회만
    expect(store.cards.where((c) => c.id == 'gen-1').length, 1);
    expect(store.cards.first.id, 'gen-1');
    expect(store.cards.length, mockCollection.length + 1);
  });
}
