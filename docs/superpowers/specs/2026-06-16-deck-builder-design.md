# 덱 빌더 (Deck Builder) — 설계 문서

- 날짜: 2026-06-16
- 대상: `apps/mobile` (Flutter 클라이언트)
- 상태: 승인됨 (구현 계획 작성 단계로 이행)

## 1. 목적

컬렉션의 보유 카드 중 **정확히 8장**을 골라 **덱 예산 상한 20** 이내로 활성 덱을 구성·저장하는 화면을 만든다. 컬렉션 크기가 곧 파워가 되지 않도록(설계 규칙) 덱 슬롯과 예산이라는 두 제약으로 덱 구성에 긴장감을 준다.

이번 작업은 UI + 인메모리 상태까지이며, 백엔드 연동(`deck`/`deck_card` API)은 범위 밖이다. 단, 데이터 심(seam)을 깨지 않아 추후 구현만 교체할 수 있어야 한다.

## 2. 확정된 결정

| 항목 | 결정 |
| --- | --- |
| 덱 코스트 | 레어도에서 파생: 커먼 1 / 레어 2 / 에픽 3 / 레전더리 4 |
| 덱 크기 | 8장 고정 (`kMaxDeckSize = 8`) |
| 예산 상한 | 20 (`kDeckBudgetMax = 20`) |
| 덱 개수 | 단일 활성 덱 (YAGNI — 다중 덱은 추후) |
| 저장 조건 | 정확히 8장 + 예산 ≤ 20 일 때만 |
| 카드 식별 | 임시로 `OwnedCard.name`을 키로 사용 (mockCollection 이름 유니크). 백엔드 연결 시 카드 id로 교체 |

## 3. 아키텍처 / 컴포넌트

### 3.1 데이터 모델 · 상수 (`lib/data/models/game_models.dart`)

- `int deckCostForRarity(CardRarity r)` — `colorForRarity`/`labelForRarity`와 동일한 switch 패턴의 순수 함수. 커먼 1 / 레어 2 / 에픽 3 / 레전더리 4.
- `OwnedCard`에 계산 게터 `int get deckCost => deckCostForRarity(rarity);` 추가. (저장 필드 아님 — 레어도에서 파생)
- 상수 추가: `const kMaxDeckSize = 8;`, `const kDeckBudgetMax = 20;`. 백엔드 `MAX_DECK_SIZE = 8`을 미러한다.

### 3.2 활성 덱 상태 — 데이터 심 (`lib/data/deck_store.dart`, 신규)

- `class DeckStore extends ChangeNotifier` — 앱 전역 단일 인스턴스(`final deckStore = DeckStore();`).
- 내부 상태: `List<OwnedCard> _activeDeck` — mockDeck의 8장(이름으로 mockCollection에서 조회)으로 초기 시드.
- 공개 API:
  - `List<OwnedCard> get activeDeck` — 불변 뷰 반환.
  - `int get budgetUsed` — 활성 덱 코스트 합계.
  - `void save(List<OwnedCard> cards)` — 활성 덱 교체 후 `notifyListeners()`.
- 이 클래스가 "mutable mock" = 리포지토리 심이다. 추후 riverpod provider + OpenAPI 생성 클라이언트로 **구현만 교체**하고 UI(구독부)는 유지한다. (현 시점 riverpod 미도입이라 `ChangeNotifier`로 최소 구현)

### 3.3 덱 빌더 순수 로직 (`lib/features/deck/deck_logic.dart`, 신규)

위젯과 분리해 단위 테스트 가능한 순수 함수로 둔다. UI는 이 함수만 호출한다.

- `int deckBudget(List<OwnedCard> cards)` — 코스트 합계.
- `bool canSaveDeck(List<OwnedCard> cards)` — `cards.length == kMaxDeckSize && deckBudget(cards) <= kDeckBudgetMax`.
- `String? deckSaveBlockReason(List<OwnedCard> cards)` — 저장 불가 사유 문자열(슬롯 미충족 / 예산 초과 N) 또는 `null`(저장 가능).
- `bool wouldExceedBudget(List<OwnedCard> draft, OwnedCard candidate)` — 후보 추가 시 예산 초과 여부(이미 8장이거나 예산 초과를 유발하는 카드 비활성화 판단용).

### 3.4 덱 빌더 화면 (`lib/features/deck/deck_builder_screen.dart`, 신규)

- `StatefulWidget`. 진입 시 `deckStore.activeDeck`를 **로컬 draft 리스트로 복사**한다. 취소(뒤로가기)하면 draft 폐기, 저장해야 store에 커밋.
- 식별/토글은 `name` 키 기준.
- 레이아웃(위 → 아래):
  1. **헤더 바**: `슬롯 N/8`, `예산 used/20`(초과 시 빨강). `AppColors`/테마 사용.
  2. **선택된 8슬롯**: 홈 미리보기와 일관되게 **4열 × 2행 고정 그리드**(`GridView.count(crossAxisCount: 4)`, `shrinkWrap`). 채워진 슬롯 = 카드 썸네일(원소색 아이콘 + 코스트 배지), 탭 시 draft에서 제거. 빈 슬롯 = 점선 플레이스홀더.
  3. **컬렉션 그리드**: `collection_screen`의 `_CollectionCard` 스타일을 따른다(레어도 테두리). 카드마다 코스트 배지. 탭으로 토글(추가/제거). 이미 draft에 있으면 선택 표시(체크/하이라이트)하고 항상 제거 가능. draft가 아직이고 (8장 꽉 찼거나 추가 시 예산 초과)면 비활성(흐리게).
  4. **저장 버튼**: `canSaveDeck`일 때만 활성. 비활성 시 `deckSaveBlockReason` 표시. 저장 시 `deckStore.save(draft)` 후 화면 pop.

### 3.5 진입점 · 홈 연동 (`lib/features/home/home_screen.dart`)

- 홈 `_DeckPreview`를 탭 가능하게(`InkWell`/`GestureDetector`) → `DeckBuilderScreen` push.
- 홈 화면이 `deckStore`를 구독(`AnimatedBuilder`/`ListenableBuilder`)해 저장 후 덱 미리보기가 갱신되도록 한다.
- `_DeckPreview`를 활성 덱(`deckStore.activeDeck`) 기준으로 렌더. 기존 `mockDeck` 상수의 카드 목록 의존을 store 기반으로 대체한다. (덱 이름 등 비핵심 표시는 당분간 고정 문자열 가능)

### 3.6 공용 위젯 (`lib/shared/card_widgets.dart`)

- `CostBadge` 추가 — 코스트 숫자를 표시하는 작은 배지(다이아/숫자). 그리드·슬롯·미리보기에서 공용 사용. 기존 `StatBar`, `RarityPill` 패턴을 따른다.

## 4. 데이터 흐름

```
컬렉션 카드 탭(토글)
  → draft 리스트 갱신(setState)
  → deck_logic 순수 함수로 예산/슬롯/저장가능 재계산
  → 헤더·슬롯·저장버튼 리렌더
저장 버튼(활성일 때만)
  → deckStore.save(draft)
  → notifyListeners
  → 홈 _DeckPreview 자동 갱신
```

## 5. 에러 / 경계 케이스

- 8장 미만 저장 시도: 버튼 비활성 + "8장을 채우세요(N장 남음)".
- 예산 초과: 8장이어도 버튼 비활성 + "예산 초과 N". 초과를 유발하는 미선택 카드는 그리드에서 비활성.
- 8장 꽉 참: 미선택 카드 비활성(추가 불가), 선택된 카드는 제거 가능.
- 중복 카드: 같은 카드(이름)는 덱에 1장만. 토글이므로 자연히 보장.
- 컬렉션 < 8장: 저장 불가 상태 유지(현 mock은 12장이라 정상). 빈 슬롯 안내만.

## 6. 테스트

- `test/deck_logic_test.dart` — 순수 함수 단위 테스트:
  - `deckCostForRarity` 4개 레어도 매핑.
  - `deckBudget` 합계.
  - `canSaveDeck` / `deckSaveBlockReason`: 7장(불가), 8장·예산 내(가능), 8장·예산 초과(불가).
  - `wouldExceedBudget` 경계.
- 위젯 스모크 테스트(선택): 덱 빌더 진입 → 토글 → 저장 버튼 활성화 전이.

## 7. 범위 밖 (Non-goals)

- 백엔드 `deck`/`deck_card` API 연동, 영속화(앱 재시작 시 유지). 인메모리만.
- 다중 덱 / 덱 이름 편집 / 덱 복제.
- 카드 정렬·필터·검색(컬렉션 화면의 향후 개선).
- 2.5D 전투 보드(다음 작업).

## 8. 데이터 심(seam) 보존 체크

- UI는 `deckStore`(추후 repository로 교체될 인메모리 mock)와 `mockCollection`만 읽는다.
- 순수 로직은 위젯과 분리되어 백엔드 룰북과 독립적으로 검증 가능.
- 카드 식별 키(`name`)는 한 곳(토글/조회 헬퍼)에 모아 추후 id 교체 지점을 최소화한다.
