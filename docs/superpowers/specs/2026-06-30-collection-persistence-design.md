# 컬렉션 로컬 영속화 — 설계

날짜: 2026-06-30
브랜치: `feat/collection-persistence` (main `017a109` 기준)

## 1. 목표 · 비목표

**목표**: 앱 재시작해도 **촬영 카드(내 컬렉션)** 가 유지된다. 기기 로컬 저장, 서버·인증 불필요.

**핵심 제약**: 저장 백엔드를 `CollectionRepository` 인터페이스 뒤로 추상화 → 지금은 Local 구현, 출시 시 Server(B) 구현으로 **교체만**. `CollectionStore`·UI·직렬화(toJson/fromJson)는 재사용되어 버려지지 않는다.

**비목표(명시적 제외)**:
- **덱(deckStore) 영속화** — 별개 스토어, 같은 패턴의 후속 작업. 이 슬라이스는 컬렉션만.
- **ServerCollectionRepository 구현** — 인터페이스만 정의(교체 가능하게). 서버 구현은 미래 B 작업.
- **dedup/중복 방지** — 같은 물체 재촬영 시 중복 카드가 쌓이는 현 thin-slice 동작 유지. 단 미래 dedup·서버-스왑 키가 될 `canonicalKey`를 `OwnedCard`에 **필드로 추가 + 직렬화 포함**(미래 대비). **dedup 로직 자체는 이번에 안 만든다.**
- mock 카드 영속화 — mock은 코드 시드(아래 §4).

## 2. 저장 인터페이스 (재사용 핵심)

```dart
abstract class CollectionRepository {
  Future<List<OwnedCard>> loadCaptured();   // 촬영 카드만(mock 제외), 저장 순서(최신 우선)
  Future<void> addCaptured(OwnedCard card);  // 1장 영속(이미지 파일 + 메타 재기록)
  Future<void> removeCaptured(String id);    // 미래 삭제용(지금 UI 없음, 인터페이스만)
}
```

- `LocalCollectionRepository`(이번 구현) / `ServerCollectionRepository`(미래, **미구현**).
- `CollectionStore`는 추상 타입에만 의존(생성자 주입, 기본 = `LocalCollectionRepository()`). 테스트는 Fake/인메모리 repo 주입.

## 3. Local 구현 — JSON 메타 + 이미지 파일

- 의존성 추가: **`path_provider`** (앱 문서 디렉토리 경로). 그 외 `dart:io`·`dart:convert`.
- 파일 레이아웃 (`<docs>` = `getApplicationDocumentsDirectory()`):
  - `<docs>/collection.json` — `{ "schemaVersion": <int>, "cards": [<메타>...] }` (촬영 카드만).
  - `<docs>/collection_images/<id>.png` — 카드별 이미지 바이너리(`artBytes`를 파일로). 메타엔 파일 참조만.
- `addCaptured(card)`:
  1. `card.artBytes`를 `collection_images/<id>.png`로 write(있을 때만; null이면 이미지 파일 없음).
  2. 메타 목록에 추가 후 `collection.json`을 **통째 재기록**(수십~수백 규모 무방).
- `loadCaptured()`: `collection.json` 읽고 각 카드의 이미지 파일을 `artBytes`로 **하이드레이트**(eager) → `OwnedCard`는 현 모양 그대로 반환(다운스트림 무변경: battle `_artCache`·컬렉션/덱빌더가 `artBytes`를 그대로 읽음).

**동시 write 정책 (§ 빠른 연속 촬영)**:
- `collection.json` 통째 재기록은 **공유 자원** → `LocalCollectionRepository` 내부 **Future 체인으로 직렬화**(각 `addCaptured`의 JSON write가 이전 write 완료 후 실행). 인터리브/torn write 방지, 마지막 일관 상태 보장.
- **원자적 쓰기**: `collection.json.tmp`에 쓴 뒤 `rename`으로 교체 → 쓰기 도중 앱이 죽어도 반쪽 JSON 안 생김.
- 이미지 파일은 `<id>.png`로 카드마다 **고유 경로** → 동시 충돌 없음(직렬화 불필요).

## 4. CollectionStore 배선 + mock 공존

- 현 글로벌 싱글톤 유지. mock은 **즉시 동기 시드**(생성 시점, 첫 프레임부터 8장 보임).
- `Future<void> init()` 추가: `repo.loadCaptured()`를 **백그라운드 로드** → 촬영 카드를 목록 **앞에 prepend** → `notifyListeners()`. 
- **`main()`은 `init()`을 await 하지 않는다**(시작 지연·깜빡임 방지). 순서: `WidgetsFlutterBinding.ensureInitialized()` → `runApp(...)` → `collectionStore.init()`(unawaited, fire-and-forget). mock은 즉시, 촬영 카드는 로드 완료 시 약간 늦게 나타남(notify로 갱신).
- 컬렉션 표시 순서 = `[촬영(최신순)..., ...mockCollection]`.
- `add(card)`(촬영 수집 시): 인메모리 prepend + `notifyListeners()`(즉시 UI) + `repo.addCaptured(card)`(async 영속, best-effort). 
- mock은 코드 `const`라 직렬화 불필요. mock의 `IconData`도 저장 안 함.

## 5. 직렬화 (OwnedCard ↔ JSON)

- `OwnedCard.toJson()` / `OwnedCard.fromJson()`:
  - 저장: `id`, `name`, `element`/`rarity`/`effect`(**enum 이름 문자열**), `level`, `attack`/`health`/`speed`/`special`, `effectName`, `effectDesc`, **`canonicalKey`**(신규).
  - `icon`: 촬영 카드는 항상 고정 폴백 `Icons.auto_awesome` → `fromJson`에서 그 const로 세팅(**IconData 미저장**).
  - `artBytes`: JSON에 미포함. **이미지 파일명은 별도 메타 없이 `<id>.png`로 규약**(id에서 파생) → 로드 시 `collection_images/<id>.png`를 읽어 있으면 `artBytes`로 하이드레이트, 없으면 `artBytes=null`(별도 플래그 불필요).
- **id = 영속 키 단일 소스**: `OwnedCard.id`(= `gen-<microsecondsSinceEpoch>`, `card_gen_service.parseRecognize` L90에서 recognize당 1회 생성, HIT/MISS 공통)를 JSON 메타 키 **그리고** 이미지 파일명 `<id>.png`에 **동일하게** 사용 → 메타-이미지 매칭이 어긋날 수 없음. 가드: id가 안전한 파일명 문자집합(`^[A-Za-z0-9_-]+$`)인지 검증, 아니면 그 카드 persist 스킵(로그).
- **`OwnedCard`에 `canonicalKey` 필드 추가**(nullable/기본 `''`; mock은 빈값) + `ownedCardFromResponse`에 `canonicalKey` 인자 추가해 `parseRecognize`의 `key`를 채움. 직렬화 재사용 = 미래 ServerRepo도 같은 JSON 모양.

## 6. 마이그레이션 / 버전

- `LocalCollectionRepository`에 `schemaVersion` 상수(초기값 `1`).
- **가산(additive) 변경은 schemaVersion을 올리지 않는다** — 로더가 모르는 필드 무시 + 없는 필드 기본값으로 처리(마이그레이션 코드 불필요). 예: `canonicalKey` 같은 필드 추가는 버전 유지.
- **깨지는(breaking) 변경만 schemaVersion++**. 로드 시 `stored != current`면 → 로그 + **캐시 리셋**(`collection.json` 비우고 빈 촬영 목록으로 시작, `collection_images/` 정리). dev 로컬 캐시이고 서버 소유로 교체될 것이라 보존보다 단순성 우선.

## 7. 에러 처리 (캐시는 절대 크래시 안 냄)

- `collection.json` 손상/없음/JSON 파싱 실패/버전 major 불일치 → 로그 + 빈 촬영 목록 반환(mock은 그대로 보임).
- 메타엔 있는데 이미지 파일 누락 → 그 카드 `artBytes=null` 로드 → 아이콘 폴백(정상 동작, 크래시 X).
- write 실패(디스크 부족 등) → 로그, 인메모리 목록은 유지(이번 세션 동작 유지). 영속은 best-effort.

## 8. 테스트

- `LocalCollectionRepository` (temp 디렉토리, `path_provider` 모킹/주입):
  - round-trip: `addCaptured` 여러 장 → `loadCaptured` → 동일(스탯·enum·canonicalKey·artBytes 일치).
  - 이미지 파일 write/read·`<id>.png` 경로.
  - 동시 add 직렬화: 연속 `addCaptured` 후 JSON 무결(마지막 일관 상태).
  - 버전 major 불일치 → 빈 목록 리셋. 가산 필드 누락 → 기본값.
  - 이미지 파일 누락 → `artBytes=null` 로드, 크래시 없음.
- `CollectionStore` (**Fake 인메모리 repo**, 파일 I/O 없이):
  - `init()`이 촬영 카드 prepend + mock 공존.
  - `add()`가 인메모리 prepend + notify + repo.addCaptured 호출.
- `OwnedCard` toJson/fromJson round-trip(enum 이름·stats·canonicalKey·icon 폴백 const).

## 9. 영향 파일

- 신규: `lib/data/collection_repository.dart`(추상), `lib/data/local_collection_repository.dart`(구현), 테스트들.
- 수정: `lib/data/collection_store.dart`(repo 주입 + `init()` + `add` 영속), `lib/data/models/game_models.dart`(`OwnedCard` + `canonicalKey` + toJson/fromJson), `lib/data/card_gen_service.dart`(`ownedCardFromResponse`에 canonicalKey 전달), `main.dart`(ensureInitialized + unawaited init), `pubspec.yaml`(path_provider).
- 무변경: battle 렌더·sim·deckStore·ai_preset·mock_data(코드 시드 유지).
