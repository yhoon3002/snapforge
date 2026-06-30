# 컬렉션 로컬 영속화 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 앱을 재시작해도 촬영 카드(내 컬렉션)가 유지되도록 기기 로컬에 영속화하되, 저장 백엔드를 `CollectionRepository` 인터페이스 뒤로 추상화해 나중에 서버 구현으로 교체 가능하게 한다.

**Architecture:** 의존성 순서대로 — `OwnedCard` 직렬화(canonicalKey 포함) → `CollectionRepository` 인터페이스 + `LocalCollectionRepository`(JSON 메타 + 이미지 파일, 직렬화된 원자적 쓰기) → `CollectionStore` 배선(repo 주입·`init()` 백그라운드 로드·`add` 영속) → `main.dart` fire-and-forget init. mock은 코드 시드로 유지, sim/battle/deckStore는 무변경.

**Tech Stack:** Flutter/Dart, `path_provider`(신규), `dart:io`/`dart:convert`, `flutter_test`.

## Global Constraints

- 저장 백엔드는 `CollectionRepository` 추상 인터페이스 뒤. `CollectionStore`는 추상 타입에만 의존(생성자 주입). `ServerCollectionRepository`는 이번에 **미구현**(인터페이스만).
- **enum은 이름 문자열로 직렬화**(`element.name`), 인덱스 금지(나중에 enum 순서 바뀌어도 안전). 역직렬화는 이름 매칭 + 기본값 폴백(unknown에 throw 금지).
- `icon`은 직렬화 안 함 — 촬영 카드는 `fromJson`에서 `Icons.auto_awesome` const로 세팅.
- **id 단일 소스**: `OwnedCard.id`(= `gen-<microsecondsSinceEpoch>`, `parseRecognize` 생성)를 JSON 키 **그리고** 이미지 파일명 `<id>.png`에 동일 사용. id 안전 파일명 가드 `^[A-Za-z0-9_-]+$`, 불일치면 그 카드 persist 스킵(로그).
- **canonicalKey는 필드 추가 + 직렬화만**. dedup/중복 방지 로직은 **이번에 안 만든다**(비목표).
- **mock은 코드 `const` 시드** — 영속화 대상 아님. 컬렉션 = `[촬영(최신순)..., ...mockCollection]`.
- **동시 쓰기 안전**: `collection.json` 통째 재기록은 Future 체인으로 직렬화 + 원자적 쓰기(`.tmp`→`rename`). 이미지는 `<id>.png` 고유 경로.
- `main()`은 `init()`을 **await 하지 않는다**(fire-and-forget, 시작 지연 방지). mock은 즉시.
- **deckStore·ai_preset·mock_data·sim·battle 렌더는 무변경.** 기존 `test/battle/*`·`deck_store`·`deck_logic` 테스트는 수정 없이 그린 유지.
- 커밋은 **명시적 파일 staging**만(`git add <경로>`, `add -A` 금지). dev 파일(card_gen_service.dart 터널 URL·coverage·battle-phase1-spec.md)은 미커밋 유지.

## File Structure

- 신규 `apps/mobile/lib/data/collection_repository.dart` — 추상 인터페이스.
- 신규 `apps/mobile/lib/data/local_collection_repository.dart` — JSON+파일 구현.
- 수정 `apps/mobile/lib/data/models/game_models.dart` — `OwnedCard` + `canonicalKey` + toJson/fromJson + enum-by-name 헬퍼.
- 수정 `apps/mobile/lib/data/card_gen_service.dart` — `ownedCardFromResponse`에 canonicalKey 전달.
- 수정 `apps/mobile/lib/data/collection_store.dart` — repo 주입 + `init()` + `add` 영속.
- 수정 `apps/mobile/lib/main.dart` — ensureInitialized + unawaited init.
- 수정 `apps/mobile/pubspec.yaml` — `path_provider`.
- 신규 테스트: `test/data/owned_card_json_test.dart`, `test/data/local_collection_repository_test.dart`, `test/data/collection_store_persist_test.dart`.

---

### Task 1: OwnedCard canonicalKey + toJson/fromJson + 응답 배선

`OwnedCard`에 `canonicalKey` 필드와 JSON 직렬화를 추가하고, 촬영 카드가 canonicalKey를 갖도록 `ownedCardFromResponse`를 배선한다. 다른 모든 태스크가 이 직렬화를 쓴다.

**Files:**
- Modify: `apps/mobile/lib/data/models/game_models.dart` (`OwnedCard` 142-176)
- Modify: `apps/mobile/lib/data/card_gen_service.dart` (`ownedCardFromResponse` 47-67, `parseRecognize` 94)
- Test: `apps/mobile/test/data/owned_card_json_test.dart`

**Interfaces:**
- Produces:
  - `OwnedCard` 새 필드 `final String canonicalKey;` (기본 `''`)
  - `Map<String, dynamic> OwnedCard.toJson()`
  - `factory OwnedCard.fromJson(Map<String, dynamic> j, {Uint8List? artBytes})`
  - `ownedCardFromResponse(Map<String,dynamic> j, {required String id, String canonicalKey = ''})`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/data/owned_card_json_test.dart`:
```dart
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _card({Uint8List? art}) => OwnedCard(
      id: 'gen-123',
      name: '온기를 머금은 성배',
      element: CardElement.organic,
      rarity: CardRarity.epic,
      icon: Icons.auto_awesome,
      level: 1,
      attack: 28,
      health: 22,
      speed: 34,
      special: 16,
      effectName: '회복 오라',
      effectDesc: '주변 아군 지속 회복',
      effect: EffectId.healAura,
      canonicalKey: 'thermos',
      artBytes: art,
    );

void main() {
  test('toJson: enum은 이름 문자열, artBytes/icon 미포함', () {
    final j = _card().toJson();
    expect(j['element'], 'organic'); // 인덱스(1) 아님
    expect(j['rarity'], 'epic');
    expect(j['effect'], 'healAura');
    expect(j['canonicalKey'], 'thermos');
    expect(j.containsKey('artBytes'), isFalse);
    expect(j.containsKey('icon'), isFalse);
  });

  test('fromJson round-trip: 필드 보존 + artBytes 주입', () {
    final art = Uint8List.fromList([1, 2, 3]);
    final c = OwnedCard.fromJson(_card().toJson(), artBytes: art);
    expect(c.id, 'gen-123');
    expect(c.element, CardElement.organic);
    expect(c.rarity, CardRarity.epic);
    expect(c.effect, EffectId.healAura);
    expect(c.canonicalKey, 'thermos');
    expect(c.attack, 28);
    expect(c.special, 16);
    expect(c.artBytes, art);
    expect(c.icon, Icons.auto_awesome); // 촬영 카드 고정 폴백
  });

  test('fromJson: artBytes 없으면 null', () {
    expect(OwnedCard.fromJson(_card().toJson()).artBytes, isNull);
  });

  test('fromJson: 모르는 enum 이름 → 기본값 폴백(throw 안 함)', () {
    final j = _card().toJson()..['element'] = 'plasma';
    expect(OwnedCard.fromJson(j).element, CardElement.metal);
  });

  test('ownedCardFromResponse: canonicalKey 인자를 카드에 세팅', () {
    final c = ownedCardFromResponse(
        {'name': 'x', 'element': 'metal', 'effect': 'none'},
        id: 'gen-9', canonicalKey: 'coffee_mug');
    expect(c.canonicalKey, 'coffee_mug');
    expect(c.id, 'gen-9');
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/data/owned_card_json_test.dart`
Expected: FAIL (`canonicalKey`/`toJson`/`fromJson` 미정의 컴파일 에러).

- [ ] **Step 3: OwnedCard에 canonicalKey + 직렬화 구현**

`game_models.dart` 상단 import에 `package:flutter/material.dart`가 있는지 확인(없으면 추가 — `Icons` 사용). `OwnedCard` 클래스(142-176)를 아래로 교체:
```dart
class OwnedCard {
  final String id;
  final String name;
  final CardElement element;
  final CardRarity rarity;
  final IconData icon;
  final int level;
  final int attack;
  final int health;
  final int speed;
  final int special;
  final String effectName;
  final String effectDesc;
  final EffectId effect; // 시뮬 효과 ability(사이클 C)
  final Uint8List? artBytes; // 생성 스프라이트(null→icon 폴백)
  final String canonicalKey; // 서버 canonical_item 슬러그(미래 dedup/서버스왑 키; 지금 dedup 미구현)
  const OwnedCard({
    required this.id,
    required this.name,
    required this.element,
    required this.rarity,
    required this.icon,
    required this.level,
    required this.attack,
    required this.health,
    required this.speed,
    required this.special,
    required this.effectName,
    required this.effectDesc,
    this.effect = EffectId.none,
    this.artBytes,
    this.canonicalKey = '',
  });

  /// 스탯 파생 덱 코스트(1–9). rarity는 코스메틱 전용.
  int get deckCost => costFromStats(attack, health, speed, special, effect);

  /// 영속화용 메타(artBytes·icon 제외 — 이미지는 별도 파일, icon은 고정 폴백).
  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'element': element.name,
        'rarity': rarity.name,
        'level': level,
        'attack': attack,
        'health': health,
        'speed': speed,
        'special': special,
        'effectName': effectName,
        'effectDesc': effectDesc,
        'effect': effect.name,
        'canonicalKey': canonicalKey,
      };

  /// 메타 + (선택)이미지 바이트 → OwnedCard. enum은 이름 매칭(unknown→기본값).
  factory OwnedCard.fromJson(Map<String, dynamic> j, {Uint8List? artBytes}) =>
      OwnedCard(
        id: j['id'] as String,
        name: j['name'] as String? ?? '',
        element: _enumByName(CardElement.values, j['element'], CardElement.metal),
        rarity: _enumByName(CardRarity.values, j['rarity'], CardRarity.common),
        icon: Icons.auto_awesome, // 촬영 카드 고정 폴백(IconData 미저장)
        level: (j['level'] as num?)?.toInt() ?? 1,
        attack: (j['attack'] as num?)?.toInt() ?? 25,
        health: (j['health'] as num?)?.toInt() ?? 25,
        speed: (j['speed'] as num?)?.toInt() ?? 25,
        special: (j['special'] as num?)?.toInt() ?? 25,
        effectName: j['effectName'] as String? ?? '',
        effectDesc: j['effectDesc'] as String? ?? '',
        effect: _enumByName(EffectId.values, j['effect'], EffectId.none),
        canonicalKey: j['canonicalKey'] as String? ?? '',
        artBytes: artBytes,
      );
}

/// 이름으로 enum 찾기(unknown→fallback, throw 없음). 인덱스 의존 회피.
T _enumByName<T extends Enum>(List<T> values, Object? name, T fallback) {
  for (final v in values) {
    if (v.name == name) return v;
  }
  return fallback;
}
```

- [ ] **Step 4: ownedCardFromResponse에 canonicalKey 배선**

`card_gen_service.dart`의 `ownedCardFromResponse` 시그니처와 반환에 canonicalKey 추가:
```dart
OwnedCard ownedCardFromResponse(Map<String, dynamic> j,
    {required String id, String canonicalKey = ''}) {
```
그리고 `OwnedCard(...)` 생성에 `canonicalKey: canonicalKey,` 한 줄 추가(예: `artBytes:` 줄 다음).
`parseRecognize`의 호출(94)을 교체:
```dart
    ownedCardFromResponse(card, id: id, canonicalKey: key),
```

- [ ] **Step 5: 통과 확인 + 회귀**

Run: `cd apps/mobile && flutter test test/data/owned_card_json_test.dart test/data/card_gen_service_test.dart`
Expected: PASS (새 테스트 + 기존 card_gen_service 테스트 — canonicalKey 기본값이라 무영향).

- [ ] **Step 6: 커밋**

```bash
git add apps/mobile/lib/data/models/game_models.dart apps/mobile/lib/data/card_gen_service.dart apps/mobile/test/data/owned_card_json_test.dart
git commit -m "feat(collection-persistence): OwnedCard canonicalKey + toJson/fromJson(enum 이름직렬화) + 응답 배선"
```

---

### Task 2: CollectionRepository 인터페이스 + LocalCollectionRepository

JSON 메타 + 이미지 파일 영속화. **데이터 무결성의 핵심 태스크** — 직렬화된 원자적 쓰기·id 가드·버전 리셋·이미지 누락 처리.

**Files:**
- Create: `apps/mobile/lib/data/collection_repository.dart`
- Create: `apps/mobile/lib/data/local_collection_repository.dart`
- Modify: `apps/mobile/pubspec.yaml` (path_provider 추가)
- Test: `apps/mobile/test/data/local_collection_repository_test.dart`

**Interfaces:**
- Consumes: `OwnedCard.toJson/fromJson` (Task 1)
- Produces:
  - `abstract class CollectionRepository { Future<List<OwnedCard>> loadCaptured(); Future<void> addCaptured(OwnedCard card); Future<void> removeCaptured(String id); }`
  - `class LocalCollectionRepository implements CollectionRepository { LocalCollectionRepository(Directory baseDir); }`
  - `const int kCollectionSchemaVersion = 1;`

- [ ] **Step 1: path_provider 의존성 추가**

Run: `cd apps/mobile && flutter pub add path_provider`
Expected: pubspec.yaml에 `path_provider` 추가, `flutter pub get` 성공.

- [ ] **Step 2: 추상 인터페이스 작성**

`apps/mobile/lib/data/collection_repository.dart`:
```dart
import 'models/game_models.dart';

/// 컬렉션(촬영 카드) 영속 저장소. 지금 Local, 미래 Server 구현으로 교체.
/// mock 카드는 다루지 않는다(코드 시드). 촬영 카드만 영속.
abstract class CollectionRepository {
  /// 저장된 촬영 카드(최신 우선). 손상/없음/버전불일치 → 빈 목록(throw 안 함).
  Future<List<OwnedCard>> loadCaptured();

  /// 촬영 카드 1장 영속(이미지 파일 + 메타 재기록). 동시 호출 안전.
  Future<void> addCaptured(OwnedCard card);

  /// id로 삭제(메타 + 이미지 파일). 미래 삭제 UI용.
  Future<void> removeCaptured(String id);
}
```

- [ ] **Step 3: 실패 테스트 작성**

`apps/mobile/test/data/local_collection_repository_test.dart`:
```dart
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
```

- [ ] **Step 4: 실패 확인**

Run: `cd apps/mobile && flutter test test/data/local_collection_repository_test.dart`
Expected: FAIL (`LocalCollectionRepository` 미정의).

- [ ] **Step 5: LocalCollectionRepository 구현**

`apps/mobile/lib/data/local_collection_repository.dart`:
```dart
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
      final metas = (root['cards'] as List).cast<Map<String, dynamic>>();
      final out = <OwnedCard>[];
      for (final m in metas) {
        final id = m['id'] as String;
        Uint8List? art;
        final imgf = _imageFile(id);
        if (imgf.existsSync()) art = await imgf.readAsBytes();
        out.add(OwnedCard.fromJson(m, artBytes: art));
      }
      return out;
    } catch (_) {
      return []; // 손상/파싱 실패 → 빈 목록(크래시 금지)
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
```

- [ ] **Step 6: 통과 확인**

Run: `cd apps/mobile && flutter test test/data/local_collection_repository_test.dart`
Expected: PASS (7 tests).

- [ ] **Step 7: 커밋**

```bash
git add apps/mobile/lib/data/collection_repository.dart apps/mobile/lib/data/local_collection_repository.dart apps/mobile/test/data/local_collection_repository_test.dart apps/mobile/pubspec.yaml apps/mobile/pubspec.lock
git commit -m "feat(collection-persistence): CollectionRepository + LocalCollectionRepository(JSON+이미지파일·직렬화 원자적쓰기·버전리셋·id가드)"
```

---

### Task 3: CollectionStore 배선 (repo 주입 + init + add 영속)

`CollectionStore`가 repo에 의존하도록 배선. 기존 동작(mock 시드·`add` prepend·`cards` getter)은 보존하고 영속만 추가.

**Files:**
- Modify: `apps/mobile/lib/data/collection_store.dart`
- Test: `apps/mobile/test/data/collection_store_persist_test.dart`

**Interfaces:**
- Consumes: `CollectionRepository`(Task 2), `OwnedCard`(Task 1)
- Produces: `CollectionStore({CollectionRepository? repository})`, `Future<void> CollectionStore.init()`

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/data/collection_store_persist_test.dart`:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_repository.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/mock/mock_data.dart';
import 'package:snapforge/data/models/game_models.dart';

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
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/data/collection_store_persist_test.dart`
Expected: FAIL (`CollectionStore`에 `repository`/`init` 없음).

- [ ] **Step 3: CollectionStore 배선**

`apps/mobile/lib/data/collection_store.dart` 전체 교체:
```dart
import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'dart:io';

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
    _repo?.addCaptured(card); // best-effort 영속(미초기화 시 다음 init 전까지 인메모리)
  }
}

final collectionStore = CollectionStore();
```

- [ ] **Step 4: 통과 확인 + 기존 동작 회귀**

Run: `cd apps/mobile && flutter test test/data/collection_store_persist_test.dart`
Expected: PASS (3 tests). (`add`의 `_repo?.addCaptured` 반환 Future를 무시 — 영속 best-effort.)

- [ ] **Step 5: collectionStore 소비처 무파손 확인**

Run: `cd apps/mobile && flutter analyze lib/ && flutter test test/battle/ test/deck_store_test.dart`
Expected: analyze 클린, battle(cardLookup) + deck_store 테스트 그린 — `cards` getter·`add` 시그니처 보존이라 무영향.

- [ ] **Step 6: 커밋**

```bash
git add apps/mobile/lib/data/collection_store.dart apps/mobile/test/data/collection_store_persist_test.dart
git commit -m "feat(collection-persistence): CollectionStore repo 주입 + init(촬영 prepend) + add 영속(기존 동작 보존)"
```

---

### Task 4: main.dart — ensureInitialized + fire-and-forget init

앱 시작 시 컬렉션 로드를 **await 없이** 트리거(시작 지연 방지). mock 즉시, 촬영 카드는 로드 시 갱신.

**Files:**
- Modify: `apps/mobile/lib/main.dart`

**Interfaces:**
- Consumes: `collectionStore.init()`(Task 3)

- [ ] **Step 1: main.dart 교체**

`apps/mobile/lib/main.dart`:
```dart
import 'package:flutter/material.dart';

import 'app.dart';
import 'data/collection_store.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized(); // path_provider 채널
  runApp(const SnapforgeApp());
  collectionStore.init(); // fire-and-forget: mock 즉시, 촬영 카드는 로드 후 prepend
}
```

- [ ] **Step 2: 분석 + 전체 스위트**

Run: `cd apps/mobile && flutter analyze lib/main.dart && flutter test`
Expected: analyze 클린, 전체 PASS(앱 빌드·스모크 무파손).

- [ ] **Step 3: 커밋**

```bash
git add apps/mobile/lib/main.dart
git commit -m "feat(collection-persistence): main에서 collectionStore.init() fire-and-forget(시작 지연 없음)"
```

---

### Task 5: 완결성 게이트 — 전체 그린 + 무변경 증명 + 수동 안내

**Files:** 없음(검증 전용). 발견 시 해당 Task로 복귀.

- [ ] **Step 1: 전체 스위트 + 분석**

Run: `cd apps/mobile && flutter analyze && flutter test`
Expected: analyze 클린(신규 코드), **전체 PASS**.

- [ ] **Step 2: 무변경 증명 (비목표 보존)**

```bash
cd apps/mobile
git diff --stat main..HEAD -- lib/features/battle/ lib/features/battle/sim/ lib/data/deck_store.dart lib/data/ai_preset.dart lib/data/mock/mock_data.dart lib/features/battle/ai_preset.dart
```
Expected: **출력 없음**(battle 렌더·sim·deckStore·ai_preset·mock_data 무변경). 변경이 잡히면 비목표 위반 → 조사.

- [ ] **Step 3: 수동 검증 안내(기기)**

Postgres·uvicorn 정상 상태에서: 촬영 → 카드 수집 → **앱 완전 종료 후 재시작** → 컬렉션에 그 카드가 남아 있는지 + 덱빌더/전투에서 보이는지 확인. 같은 물체 2회 촬영 시 2장(dedup 비목표라 정상). 이미지가 보이면 영속+하이드레이트 정상.

- [ ] **Step 4: (필요 시) 잔여 커밋**

검증 중 수정이 있었으면 해당 파일만 명시적 staging 후 커밋.

---

## Self-Review

**Spec coverage(§별):**
- §1 범위/비목표(canonicalKey 필드만·dedup 미구현·deckStore/ServerRepo 비목표) → T1(필드)·Global Constraints·T5 Step2(무변경 증명). ✓
- §2 인터페이스(load/add/remove, store 주입) → T2(인터페이스)·T3(주입). ✓
- §3 Local(JSON+이미지파일·직렬화 원자적쓰기·하이드레이트) → T2. ✓
- §4 store 배선(mock 즉시·init prepend·add 영속·main fire-and-forget) → T3·T4. ✓
- §5 직렬화(enum 이름·icon 폴백·id 단일소스·canonicalKey) → T1·T2. ✓
- §6 마이그(schemaVersion·가산 무중단·major 리셋) → T2(`kCollectionSchemaVersion`·`_reset`). ✓
- §7 에러(손상/누락/write실패 → 크래시 없음) → T2 테스트(손상·이미지누락)·`_readFromDisk` try/catch. ✓
- §8 테스트(repo round-trip/동시add/버전/누락, store fake, 모델 round-trip) → T1·T2·T3 테스트. ✓

**Placeholder scan:** TBD/TODO 없음. 모든 코드 스텝 실제 코드 포함.

**Type consistency:** `CollectionRepository.{loadCaptured,addCaptured,removeCaptured}` T2 정의 = T3 Fake/사용 일치. `OwnedCard.fromJson(j, {artBytes})`·`toJson()`·`canonicalKey` T1 정의 = T2 repo 사용 일치. `CollectionStore({repository})`·`init()` T3 정의 = T4 사용·테스트 일치. `kCollectionSchemaVersion` T2 정의=사용.
