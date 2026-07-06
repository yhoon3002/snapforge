import 'dart:typed_data';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_repository.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/data/walk_pose_service.dart';

// attack 포즈 트리거 테스트(신규 파일 — walk 테스트 파일은 무변경 유지).

OwnedCard _card(String id, {String key = 'k'}) => OwnedCard(
      id: id, name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.auto_awesome, level: 1, attack: 25, health: 25, speed: 25,
      special: 25, effectName: '', effectDesc: '', canonicalKey: key);

class _FakeRepo implements CollectionRepository {
  @override
  Future<void> addWalk(String id, Uint8List b) async {}
  @override
  Future<void> addCaptured(OwnedCard c) async {}
  @override
  Future<List<OwnedCard>> loadCaptured() async => [];
  @override
  Future<void> removeCaptured(String id) async {}
}

// add()가 walk도 나란히 트리거하므로, 실네트워크 호출을 막기 위한 무해한 walk fake
// (attack 어서션과 무관, 격리 목적).
class _NoopWalkClient implements WalkPoseClient {
  @override
  Future<String> requestWalk(String canonicalKey) async => 'pending';
  @override
  Future<Uint8List?> pollWalk(String canonicalKey) async => null;
}

class _FakeAttackClient implements PoseClient {
  _FakeAttackClient(this._bytes);
  final Uint8List? _bytes;
  int requestCount = 0;
  @override
  Future<String> requestPose(String kind, String key) async {
    requestCount++;
    return 'pending';
  }

  @override
  Future<Uint8List?> pollPose(String kind, String key) async => _bytes;
}

void main() {
  test('ensurePose(attack): ready면 attackArtBytes 세팅 + notify', () async {
    final atk = Uint8List.fromList([1, 2]);
    final store = CollectionStore(
        repository: _FakeRepo(),
        walkClient: _NoopWalkClient(),
        attackClient: _FakeAttackClient(atk),
        pollSchedule: const [Duration.zero]);
    final card = _card('gen-1');
    store.add(card); // ensurePose('walk'/'attack') 둘 다 트리거
    var notified = false;
    store.addListener(() => notified = true);
    await store.ensurePose('attack', card);
    final got = store.cards.firstWhere((c) => c.id == 'gen-1');
    expect(got.attackArtBytes, atk);
    expect(notified, isTrue);
  });

  test('ensurePose(attack): 미완료(null)면 attackArtBytes 그대로 null, 크래시 없음', () async {
    final store = CollectionStore(
        repository: _FakeRepo(),
        walkClient: _NoopWalkClient(),
        attackClient: _FakeAttackClient(null),
        pollSchedule: const [Duration.zero, Duration.zero]);
    final card = _card('gen-2');
    store.add(card);
    await store.ensurePose('attack', card);
    expect(store.cards.firstWhere((c) => c.id == 'gen-2').attackArtBytes, isNull);
  });

  test('ensurePose(attack): canonicalKey 비면 요청 안 함', () async {
    final client = _FakeAttackClient(Uint8List.fromList([1]));
    final store = CollectionStore(
        repository: _FakeRepo(),
        walkClient: _NoopWalkClient(),
        attackClient: client,
        pollSchedule: const [Duration.zero]);
    await store.ensurePose('attack', _card('gen-3', key: ''));
    expect(client.requestCount, 0);
  });

  test('ensurePose(attack): 동시 호출 dedup(요청 1회)', () async {
    final client = _FakeAttackClient(null);
    final store = CollectionStore(
        repository: _FakeRepo(),
        walkClient: _NoopWalkClient(),
        attackClient: client,
        pollSchedule: const [Duration.zero]);
    final card = _card('gen-4');
    final a = store.ensurePose('attack', card);
    final b = store.ensurePose('attack', card); // 첫 호출 in-flight 중
    await Future.wait([a, b]);
    expect(client.requestCount, 1);
  });

  test('walk·attack 독립: attack만 ready여도 walkArtBytes는 그대로 null', () async {
    final atk = Uint8List.fromList([3, 3]);
    final store = CollectionStore(
        repository: _FakeRepo(),
        walkClient: _NoopWalkClient(),
        attackClient: _FakeAttackClient(atk),
        pollSchedule: const [Duration.zero]);
    final card = _card('gen-5');
    store.add(card);
    await store.ensurePose('attack', card);
    final got = store.cards.firstWhere((c) => c.id == 'gen-5');
    expect(got.attackArtBytes, atk);
    expect(got.walkArtBytes, isNull);
  });
}
