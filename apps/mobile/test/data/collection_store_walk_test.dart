import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_repository.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/data/walk_pose_service.dart';

OwnedCard _card(String id, {String key = 'k'}) => OwnedCard(
      id: id, name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.auto_awesome, level: 1, attack: 25, health: 25, speed: 25,
      special: 25, effectName: '', effectDesc: '', canonicalKey: key);

class _FakeRepo implements CollectionRepository {
  final walks = <String, Uint8List>{};
  @override
  Future<void> addWalk(String id, Uint8List b) async => walks[id] = b;
  @override
  Future<void> addCaptured(OwnedCard c) async {}
  @override
  Future<List<OwnedCard>> loadCaptured() async => [];
  @override
  Future<void> removeCaptured(String id) async {}
}

class _FakeClient implements WalkPoseClient {
  _FakeClient(this._bytes);
  final Uint8List? _bytes;
  int requestCount = 0;
  @override
  Future<String> requestWalk(String key) async {
    requestCount++;
    return 'pending';
  }
  @override
  Future<Uint8List?> pollWalk(String key) async => _bytes;
}

void main() {
  test('ensureWalk: ready면 walkArtBytes 세팅 + repo 저장 + notify', () async {
    final walk = Uint8List.fromList([1, 2]);
    final repo = _FakeRepo();
    final store = CollectionStore(
        repository: repo,
        walkClient: _FakeClient(walk),
        pollSchedule: const [Duration.zero]);
    final card = _card('gen-1');
    store.add(card); // ensureWalk 트리거
    var notified = false;
    store.addListener(() => notified = true);
    await store.ensureWalk(card);
    final got = store.cards.firstWhere((c) => c.id == 'gen-1');
    expect(got.walkArtBytes, walk);
    expect(repo.walks['gen-1'], walk);
    expect(notified, isTrue);
  });

  test('ensureWalk: 미완료(null)면 walkArtBytes 그대로 null, 크래시 없음', () async {
    final store = CollectionStore(
        repository: _FakeRepo(),
        walkClient: _FakeClient(null),
        pollSchedule: const [Duration.zero, Duration.zero]);
    final card = _card('gen-2');
    store.add(card);
    await store.ensureWalk(card);
    expect(store.cards.firstWhere((c) => c.id == 'gen-2').walkArtBytes, isNull);
  });

  test('ensureWalk: canonicalKey 비면 요청 안 함', () async {
    final client = _FakeClient(Uint8List.fromList([1]));
    final store = CollectionStore(
        repository: _FakeRepo(), walkClient: client,
        pollSchedule: const [Duration.zero]);
    await store.ensureWalk(_card('gen-3', key: ''));
    expect(client.requestCount, 0);
  });

  test('ensureWalk: 동시 호출 dedup(요청 1회)', () async {
    final client = _FakeClient(null);
    final store = CollectionStore(
        repository: _FakeRepo(), walkClient: client,
        pollSchedule: const [Duration.zero]);
    final card = _card('gen-4');
    final a = store.ensureWalk(card);
    final b = store.ensureWalk(card); // 첫 호출 in-flight 중
    await Future.wait([a, b]);
    expect(client.requestCount, 1);
  });
}
