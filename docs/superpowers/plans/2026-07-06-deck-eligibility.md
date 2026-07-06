# 편성 기준(완전주의) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 전투 덱은 walk·attack 두 포즈가 모두 로컬에 있는 카드만 편성 가능(완전주의) — 미완성 카드는 덱빌더에서 비활성·전투 진입 시 자동 제외, 생성 실패는 상세 화면에서 재시도/삭제.

**Architecture:** 편성 판정 = 기존 순수 헬퍼 `!motionPending(card)` 재사용. 클라 편성/렌더 로직(경계 1·2·3·5) + 백엔드 실패-재시도 슬라이스(경계 4, Alembic 5번째). sim 무접촉·골든 byte-identical.

**Tech Stack:** Flutter/Dart(Material 3, Flame), FastAPI + SQLModel + Alembic + PostgreSQL, fal.ai Kontext.

**Spec:** `docs/superpowers/specs/2026-07-06-deck-eligibility-design.md`

## Global Constraints
- **sim 무접촉·골든 byte-identical.** `apps/mobile/lib/features/battle/sim/`의 어떤 파일도 수정 금지. 전투 골든/리플레이 테스트는 preset/mock 덱(canonicalKey='')을 쓰므로 필터가 제외 0 → 입력 덱 불변 → byte-identical.
- **판정은 `!motionPending(card)` 재사용.** 새 편성 판정식 금지. `equipReady(c) => !motionPending(c)` 한 겹만.
- **`deckStore.activeDeck` 불변.** 전투진입 자동제외는 전투에 넘기는 **임시 리스트**만 필터링. 저장 덱은 절대 변형 안 함.
- **명시 staging.** 각 커밋은 명시된 파일만 `git add`. ⚠️ `apps/mobile/lib/data/card_gen_service.dart`는 dev 터널 URL이 수정된 채 미커밋 — **절대 add/커밋 금지**. `git add -A`·`git add .` 금지.
- **Material 3, `Color.withValues(alpha:)`** (`withOpacity` 금지, SDK≥3.27).
- **데이터 심 유지.** UI는 `OwnedCard` 직접 소비. 새 상태관리(riverpod 등) 도입 금지.
- **`kMinBattleDeckSize = 4 = BattleConfig.handSize`**(전투 성립 최소 손패). game_models.dart에 상수, 드리프트 가드 테스트.
- **retry_count = 서버 컬럼**(canonical_item.walk/attack_retry_count, nullable, `None≡0`), **`POSE_MAX_RETRIES = 3`**.
- **실패 UI는 서버 확증 시만.** 상세 화면 `GET /pose` 조회가 성공해 `status=='failed' && retryCount>=3`일 때만 [다시 시도]/[삭제] 노출. **조회 실패/오프라인(null)→`⏳ 준비 중` 폴백**(실패 UI 절대 아님).
- 브랜치 `feat/deck-eligibility`(base `main`). 백엔드 테스트 `DEBUG=false pytest`(repo 통합은 postgres+`snapforge_test`), 클라 `flutter test`·`flutter analyze`.

## 파일 구조
| 파일 | 책임 | 태스크 |
|------|------|--------|
| `apps/backend/app/models/canonical_item.py` | walk/attack_retry_count 컬럼 | T1 |
| `apps/backend/alembic/versions/<new>.py` | Alembic 5번째(retry 2컬럼) | T1 |
| `apps/mobile/lib/data/models/game_models.dart` | `equipReady`·`kMinBattleDeckSize` | T2 |
| `apps/mobile/lib/features/deck/deck_logic.dart` | `pickerBlockReason`·`BattleDeckResult`·`battleDeckFrom` | T2 |
| `apps/mobile/lib/features/deck/deck_builder_screen.dart` | 피커 게이트(회색+탭 안내) | T3 |
| `apps/backend/app/services/canonical_repo.py` | `_POSE_COLUMNS` 4-tuple·retry 리셋/증가·`reset_pose` | T4 |
| `apps/backend/app/services/pose_pipeline.py` | `decide_kick(+retry_count)`·`POSE_MAX_RETRIES` | T4 |
| `apps/backend/app/routers/cards.py` | GET retryCount·POST retry 엔드포인트 | T4 |
| `apps/backend/app/schemas/card.py` | payload retryCount | T4 |
| `apps/mobile/lib/features/home/home_screen.dart` | 전투 시작 자동제외+안내 | T5 |
| `apps/mobile/lib/data/walk_pose_service.dart` | `PoseStatusClient`(fetchPoseStatus·retryPose) | T6 |
| `apps/mobile/lib/features/collection/card_detail_screen.dart` | 실패 UI(재시도/삭제) | T6 |
| `apps/mobile/lib/data/collection_store.dart` | `removeCaptured(card)` | T6 |

---

## Task 1: canonical_item retry 컬럼 + Alembic 5번째 ⭐

**Files:**
- Modify: `apps/backend/app/models/canonical_item.py:74-78` (attack_* 블록 뒤에 retry 2컬럼)
- Create: `apps/backend/alembic/versions/<autogen>_add_pose_retry_counts.py`
- Test: `apps/backend/tests/test_migrations.py` (retry 컬럼 present 테스트 추가; 기존 드리프트 가드 그린)

**Interfaces:**
- Produces: `CanonicalItem.walk_retry_count: Optional[int]`, `CanonicalItem.attack_retry_count: Optional[int]` (nullable, default None, `None≡0`). T4가 소비.

- [ ] **Step 1: 모델에 retry 2컬럼 추가**

`canonical_item.py`의 attack_requested_at(라인 78) 바로 아래에 추가:
```python
    # 포즈 생성 실패 재시도 카운트(완전주의 편성·실패 UX). nullable·None≡0.
    # canonical=글로벌 생성물이라 카운트도 글로벌(원인=idle+Kontext가 유저 무관). POSE_MAX_RETRIES 초과 시 자동재킥 중단.
    walk_retry_count: Optional[int] = Field(default=None, nullable=True)
    attack_retry_count: Optional[int] = Field(default=None, nullable=True)
```

- [ ] **Step 2: 드리프트 가드가 빨간지 확인(모델↔마이그 불일치)**

Run: `cd apps/backend && DEBUG=false pytest tests/test_migrations.py::test_no_drift_baseline_matches_models -v`
Expected: FAIL — 모델에 walk_retry_count/attack_retry_count가 있으나 마이그(스키마)에 없어 `compare_metadata` diff 발생.

- [ ] **Step 3: 마이그레이션 autogenerate**

Run: `cd apps/backend && alembic revision --autogenerate -m "add pose retry counts"`
생성 파일을 열어 **반드시 리뷰**(backend-migrations-state 규칙): 정확히 2개 `add_column`(walk_retry_count·attack_retry_count, `sa.Integer()`, `nullable=True`)만 있고 Vector/enum/타테이블 노이즈 0인지 확인. `down_revision`이 `'f60fd6895459'`인지 확인. upgrade/downgrade가 대칭인지 확인. 예상 형태:
```python
revision: str = '<generated>'
down_revision: Union[str, None] = 'f60fd6895459'

def upgrade() -> None:
    op.add_column('canonical_item', sa.Column('walk_retry_count', sa.Integer(), nullable=True))
    op.add_column('canonical_item', sa.Column('attack_retry_count', sa.Integer(), nullable=True))

def downgrade() -> None:
    op.drop_column('canonical_item', 'attack_retry_count')
    op.drop_column('canonical_item', 'walk_retry_count')
```
(autogenerate가 순서를 다르게 뽑으면 그대로 둬도 무방 — 두 컬럼만 맞으면 됨.)

- [ ] **Step 4: retry 컬럼 present 테스트 추가**

`tests/test_migrations.py`에 `test_walk_columns_present`(라인 67) 패턴을 미러해 추가:
```python
@pytest.mark.asyncio
async def test_retry_count_columns_present(session):
    cols = await _columns(session, "canonical_item")  # 기존 헬퍼(파일 상단 확인)
    assert "walk_retry_count" in cols
    assert "attack_retry_count" in cols
```
(파일에 컬럼 조회 헬퍼가 `test_walk_columns_present`에서 쓰는 방식이 있으면 동일하게 사용. 없으면 그 테스트 본문 방식을 그대로 복제.)

- [ ] **Step 5: 마이그 적용 + 전체 그린**

Run:
```bash
cd apps/backend && DEBUG=true python -m app.scripts.reset_db && DEBUG=false pytest -q
```
Expected: 드리프트/enum-label/retry-present 포함 전부 PASS(기존 137 + 신규).

- [ ] **Step 6: Commit**
```bash
git add apps/backend/app/models/canonical_item.py apps/backend/alembic/versions/ apps/backend/tests/test_migrations.py
git commit -m "$(cat <<'EOF'
feat(pose): canonical_item walk/attack_retry_count + Alembic 5번째(nullable·None≡0)

완전주의 편성 실패-재시도용. 글로벌 카운트(canonical=글로벌 생성물).

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 2: 순수 Dart 함수(equipReady·pickerBlockReason·battleDeckFrom) ⭐

**Files:**
- Modify: `apps/mobile/lib/data/models/game_models.dart` (motionPending/poseReady 근처 + kMaxDeckSize 근처)
- Modify: `apps/mobile/lib/features/deck/deck_logic.dart`
- Test: `apps/mobile/test/deck/deck_eligibility_test.dart` (신규)

**Interfaces:**
- Consumes: `motionPending(OwnedCard)`(game_models.dart:272), `kMaxDeckSize`(=8)·`kDeckBudgetMax`(=58)·`wouldExceedBudget`(deck_logic.dart:24), `OwnedCard.deckCost`, `BattleConfig.handSize`(=4, sim, 테스트에서만 참조).
- Produces:
  - `bool equipReady(OwnedCard c)` — `!motionPending(c)`. mock(canonicalKey='')→true, 완성→true, 하나라도 null→false.
  - `const int kMinBattleDeckSize` (=4).
  - `String? pickerBlockReason(OwnedCard c, List<OwnedCard> draft, {required bool selected})`.
  - `class BattleDeckResult { List<OwnedCard> kept; int excludedCount; bool get playable; }`.
  - `BattleDeckResult battleDeckFrom(List<OwnedCard> active)`.

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/deck/deck_eligibility_test.dart` 신규:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/features/deck/deck_logic.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
import 'dart:typed_data';

final _px = Uint8List.fromList([1]);

OwnedCard _c(String id,
    {String canonicalKey = '', Uint8List? walk, Uint8List? attack, int special = 25}) {
  return OwnedCard(
    id: id, name: id, element: CardElement.metal, rarity: CardRarity.common,
    icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: special,
    effectName: '', effectDesc: '',
    canonicalKey: canonicalKey, walkArtBytes: walk, attackArtBytes: attack,
  );
}

void main() {
  group('equipReady', () {
    test('mock(canonicalKey 빈)은 포즈 없어도 편성 가능', () {
      expect(equipReady(_c('m')), isTrue);
    });
    test('canonical + walk·attack 둘 다 있으면 편성 가능', () {
      expect(equipReady(_c('r', canonicalKey: 'k', walk: _px, attack: _px)), isTrue);
    });
    test('canonical인데 attack 없으면 편성 불가', () {
      expect(equipReady(_c('r', canonicalKey: 'k', walk: _px)), isFalse);
    });
    test('canonical인데 walk 없으면 편성 불가', () {
      expect(equipReady(_c('r', canonicalKey: 'k', attack: _px)), isFalse);
    });
  });

  group('pickerBlockReason', () {
    test('이미 담긴 카드(selected)는 항상 null(제거 가능)', () {
      final c = _c('r', canonicalKey: 'k'); // 미완성이어도
      expect(pickerBlockReason(c, [c], selected: true), isNull);
    });
    test('미완성 카드는 모션 사유', () {
      final c = _c('r', canonicalKey: 'k', walk: _px); // attack 없음
      expect(pickerBlockReason(c, const [], selected: false), contains('모션'));
    });
    test('덱 가득(8장)이면 슬롯 사유', () {
      final full = [for (var i = 0; i < 8; i++) _c('f$i')];
      final c = _c('m'); // 완성(mock)
      expect(pickerBlockReason(c, full, selected: false), contains('가득'));
    });
    test('예산 초과면 예산 사유', () {
      // special 높음 → deckCost 큼. 6장으로 예산 근접시킨 뒤 추가.
      final draft = [for (var i = 0; i < 6; i++) _c('b$i', special: 90)];
      final c = _c('m', special: 90);
      expect(pickerBlockReason(c, draft, selected: false), contains('예산'));
    });
    test('완성 카드 + 여유 → null', () {
      expect(pickerBlockReason(_c('m'), const [], selected: false), isNull);
    });
  });

  group('battleDeckFrom', () {
    test('미완성 제외 + 카운트', () {
      final active = [
        _c('a', canonicalKey: 'k', walk: _px, attack: _px), // 완성
        _c('b', canonicalKey: 'k', walk: _px),              // 미완성
        _c('m'),                                            // mock=완성취급
      ];
      final r = battleDeckFrom(active);
      expect(r.kept.map((c) => c.id), ['a', 'm']);
      expect(r.excludedCount, 1);
    });
    test('완성 4장 미만이면 playable=false', () {
      final active = [
        _c('a', canonicalKey: 'k', walk: _px, attack: _px),
        _c('b', canonicalKey: 'k', walk: _px, attack: _px),
        _c('c', canonicalKey: 'k', walk: _px, attack: _px),
        _c('d', canonicalKey: 'k'), // 미완성
      ];
      expect(battleDeckFrom(active).playable, isFalse);
    });
    test('완성 4장 이상이면 playable=true', () {
      final active = [for (var i = 0; i < 4; i++) _c('m$i')];
      expect(battleDeckFrom(active).playable, isTrue);
    });
  });

  test('kMinBattleDeckSize는 sim handSize와 일치(드리프트 가드)', () {
    expect(kMinBattleDeckSize, BattleConfig.handSize);
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/deck/deck_eligibility_test.dart`
Expected: 컴파일 실패(`equipReady`·`pickerBlockReason`·`battleDeckFrom`·`kMinBattleDeckSize` 미정의).

- [ ] **Step 3: game_models.dart에 equipReady + 상수 추가**

`kDeckBudgetMax`(라인 15) 아래에:
```dart
/// 전투 성립 최소 장수 = BattleConfig.handSize(현재 4). 이 값 미만이면 손패를 못 채워 전투 불가.
/// (sim import 회피 위해 여기 상수로 두고, 드리프트는 가드 테스트로 방지.)
const int kMinBattleDeckSize = 4;
```
`poseReady`(라인 277) 아래에:
```dart
/// 편성 가능 = 모션 완성(또는 mock/프리셋 예외). motionPending의 반대 — 단일 판정 소스.
bool equipReady(OwnedCard c) => !motionPending(c);
```

- [ ] **Step 4: deck_logic.dart에 pickerBlockReason·battleDeckFrom 추가**

`deck_logic.dart` 하단에:
```dart
/// 피커에서 이 카드를 담을 수 없는 사유(담을 수 있으면 null). 우선순위: selected>모션>슬롯>예산.
/// 이미 담긴 카드(selected)는 항상 제거 가능 → null.
String? pickerBlockReason(OwnedCard c, List<OwnedCard> draft,
    {required bool selected}) {
  if (selected) return null;
  if (!equipReady(c)) return '모션 준비 중이에요 — 완성되면 편성할 수 있어요';
  if (draft.length >= kMaxDeckSize) return '덱이 가득 찼어요 (최대 $kMaxDeckSize장)';
  if (wouldExceedBudget(draft, c)) return '덱 예산을 초과해요';
  return null;
}

/// 전투 진입용 덱 필터 결과: 완성 카드(kept)만 전투에 넘기고, 제외 수를 안내.
class BattleDeckResult {
  final List<OwnedCard> kept; // equipReady 카드만
  final int excludedCount; // 준비 중이라 빠진 수
  const BattleDeckResult(this.kept, this.excludedCount);
  bool get playable => kept.length >= kMinBattleDeckSize;
}

/// 활성 덱에서 미완성(비-equipReady) 카드를 제외. deckStore는 변형하지 않음(호출측이 kept만 사용).
BattleDeckResult battleDeckFrom(List<OwnedCard> active) {
  final kept = active.where(equipReady).toList(growable: false);
  return BattleDeckResult(kept, active.length - kept.length);
}
```

- [ ] **Step 5: 통과 + 회귀 확인**

Run: `cd apps/mobile && flutter test test/deck/ && flutter analyze`
Expected: 신규 그린 + 기존 deck 테스트 그린 + analyze clean.

- [ ] **Step 6: Commit**
```bash
git add apps/mobile/lib/data/models/game_models.dart apps/mobile/lib/features/deck/deck_logic.dart apps/mobile/test/deck/deck_eligibility_test.dart
git commit -m "$(cat <<'EOF'
feat(deck): 편성 판정 순수 함수 — equipReady·pickerBlockReason·battleDeckFrom(+kMinBattleDeckSize)

!motionPending 재사용. mock 예외·전투진입 필터·피커 사유. sim 무접촉.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 3: 덱빌더 피커 게이트(회색 비활성 + 탭 안내)

**Files:**
- Modify: `apps/mobile/lib/features/deck/deck_builder_screen.dart:40-41,94,99` (_canAdd·disabled·onTap)
- Test: `apps/mobile/test/deck/deck_builder_gate_test.dart` (신규)

**Interfaces:**
- Consumes: `pickerBlockReason(card, draft, {selected})`(T2). `_inDraft`(deck_builder_screen.dart:38), `_toggle`(:43).

- [ ] **Step 1: 실패 위젯 테스트 작성**

`apps/mobile/test/deck/deck_builder_gate_test.dart` 신규 — 미완성 카드가 회색이고 탭 시 스낵바가 뜨며 담기지 않음을 검증. 컬렉션에 미완성 canonical 카드를 넣기 위해 `collectionStore`/`deckStore` 대신 최소 위젯 통합이 어렵다면, 대안으로 `pickerBlockReason` 기반 상호작용을 직접 검증하는 스모크로 구성. 최소 형태:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/deck/deck_builder_screen.dart';

void main() {
  testWidgets('덱빌더가 뜬다(스모크) — 미완성 게이트 배선 후 크래시 없음', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: DeckBuilderScreen()));
    await tester.pump();
    expect(find.text('덱 편집'), findsOneWidget);
  });
}
```
(⚠️ 실제 미완성 canonical 카드는 collectionStore 시드가 전부 mock(완성취급)이라 위젯에서 직접 만들기 번거로움 — 게이트 로직 자체의 단위 검증은 T2의 `pickerBlockReason` 테스트가 이미 커버. 이 태스크의 테스트는 **배선 후 스모크(크래시 없음)** + 아래 Step 3 배선이 `pickerBlockReason`을 정확히 소비하는지 코드리뷰로 확인.)

- [ ] **Step 2: 실패/현행 확인**

Run: `cd apps/mobile && flutter test test/deck/deck_builder_gate_test.dart`
Expected: PASS(스모크는 현재도 통과) — 이 태스크는 리팩터/배선 위주. Step 3 후에도 그린 유지가 목표.

- [ ] **Step 3: disabled·onTap을 pickerBlockReason으로 배선**

`deck_builder_screen.dart`:
1. `_canAdd`(라인 40-41) 제거하고, `_toggle`(라인 43-51)을 사유 기반으로 교체:
```dart
  void _toggle(OwnedCard c) {
    if (_inDraft(c)) {
      setState(() => _draft.removeWhere((d) => d.id == c.id));
      return;
    }
    if (pickerBlockReason(c, _draft, selected: false) != null) return; // 방어(호출측이 이미 게이트)
    setState(() => _draft.add(c));
  }
```
2. itemBuilder(라인 92-100)의 disabled 계산·onTap 교체:
```dart
                final card = collection[i];
                final selected = _inDraft(card);
                final reason = pickerBlockReason(card, _draft, selected: selected);
                final disabled = !selected && reason != null;
                return _PickerCard(
                  card: card,
                  selected: selected,
                  disabled: disabled,
                  onTap: () {
                    if (disabled) {
                      ScaffoldMessenger.of(context).showSnackBar(
                        SnackBar(content: Text(reason!), duration: const Duration(seconds: 2)),
                      );
                      return;
                    }
                    _toggle(card);
                  },
                );
```
3. `_PickerCard`(라인 231-)의 `GestureDetector(onTap: disabled ? null : onTap)`(라인 252)를 **`onTap: onTap`**으로 변경(disabled여도 탭은 살려 안내 스낵바가 뜨게; 시각 Opacity 0.4는 그대로).

- [ ] **Step 4: 그린 + analyze**

Run: `cd apps/mobile && flutter test test/deck/ && flutter analyze`
Expected: 전부 PASS, analyze clean.

- [ ] **Step 5: Commit**
```bash
git add apps/mobile/lib/features/deck/deck_builder_screen.dart apps/mobile/test/deck/deck_builder_gate_test.dart
git commit -m "$(cat <<'EOF'
feat(deck): 덱빌더 피커 게이트 — 미완성 카드 회색 비활성 + 탭 시 사유 스낵바

_canAdd → pickerBlockReason 단일 소스(모션/슬롯/예산). disabled 타일도 탭 안내.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 4: 백엔드 실패-재시도 수명주기(decide_kick·retry·엔드포인트)

**Files:**
- Modify: `apps/backend/app/services/canonical_repo.py:91-113` (_POSE_COLUMNS 4-tuple·set_pose_result retry·reset_pose 신규)
- Modify: `apps/backend/app/services/pose_pipeline.py:21-35,72-87` (POSE_MAX_RETRIES·decide_kick·request_pose)
- Modify: `apps/backend/app/routers/cards.py:97-111` (GET retryCount + POST retry)
- Modify: `apps/backend/app/schemas/card.py:52-63` (payload retryCount)
- Test: `apps/backend/tests/test_pose_pipeline.py:9-32` (decide_kick 인자 갱신 + failed 임계), `apps/backend/tests/test_pose_retry.py` (신규: set_pose_result·reset·엔드포인트)

**Interfaces:**
- Consumes: `CanonicalItem.walk_retry_count`·`attack_retry_count`(T1). `WALK_NONE/PENDING/READY/FAILED`.
- Produces:
  - `POSE_MAX_RETRIES = 3` (pose_pipeline).
  - `decide_kick(status, requested_at, now, retry_count) -> bool` (retry_count 인자 추가).
  - `set_pose_result(...)` — READY→retry_count=0, FAILED→+1.
  - `reset_pose(session, item, kind)` — status=none·retry_count=0(재시도 준비).
  - `PosePayload.walkRetryCount: int`, `AttackPosePayload.attackRetryCount: int`.
  - `POST /api/v1/cards/pose/{key}/retry?kind=` → status 응답.

- [ ] **Step 1: decide_kick 실패 테스트(임계) + 기존 인자 갱신**

`tests/test_pose_pipeline.py`의 기존 decide_kick 호출(라인 9-32)에 **retry_count 인자(0) 추가**하고, failed 케이스를 임계 기반으로 교체·확장:
```python
from app.services.pose_pipeline import decide_kick, STALE_THRESHOLD, POSE_MAX_RETRIES
# ...
def test_none_kicks():
    assert decide_kick(None, None, _NOW, 0) is True
    assert decide_kick("none", None, _NOW, 0) is True

def test_ready_skips():
    assert decide_kick("ready", _NOW, _NOW, 0) is False

def test_failed_under_max_kicks():
    assert decide_kick("failed", _NOW - timedelta(minutes=1), _NOW, POSE_MAX_RETRIES - 1) is True

def test_failed_at_max_stops():
    assert decide_kick("failed", _NOW - timedelta(minutes=1), _NOW, POSE_MAX_RETRIES) is False

def test_fresh_pending_skips():
    assert decide_kick("pending", _NOW - timedelta(minutes=1), _NOW, 0) is False

def test_stale_pending_kicks():
    assert decide_kick("pending", _NOW - (STALE_THRESHOLD + timedelta(minutes=1)), _NOW, 0) is True

def test_pending_no_requested_at_kicks():
    assert decide_kick("pending", None, _NOW, 0) is True
```
(라인 번호는 현재 파일 기준 근사 — 기존 함수 본문을 위 내용으로 교체/확장.)

- [ ] **Step 2: 실패 확인**

Run: `cd apps/backend && DEBUG=false pytest tests/test_pose_pipeline.py -v`
Expected: FAIL — decide_kick이 아직 4번째 인자를 안 받음(TypeError) / POSE_MAX_RETRIES 미정의.

- [ ] **Step 3: pose_pipeline.py 구현**

`STALE_THRESHOLD`(라인 21) 아래에 상수 추가:
```python
# 실패 자동재킥 상한. 초과하면 auto-kick 중단 → 유저 [다시 시도] 대기.
POSE_MAX_RETRIES = 3
```
`decide_kick`(라인 24-35) 교체:
```python
def decide_kick(status: Optional[str], requested_at: Optional[datetime],
                now: datetime, retry_count: Optional[int]) -> bool:
    """포즈 생성을 (재)시작할지. idle 존재 가드는 호출측(request_pose).
    ready=불필요, fresh pending=진행중, stale pending=재킥,
    failed=재시도 상한 미만이면 재킥·이상이면 중단, none/None=킥."""
    if status == WALK_READY:
        return False
    if status == WALK_FAILED:
        return (retry_count or 0) < POSE_MAX_RETRIES
    if status == WALK_PENDING:
        if requested_at is None:
            return True
        return (now - requested_at) >= STALE_THRESHOLD
    return True  # none | None | 미지값
```
`request_pose`(라인 72-87)에서 retry_count를 읽어 전달:
```python
    status_c, _, req_c, retry_c = repo._POSE_COLUMNS[kind]
    status = getattr(item, status_c) or WALK_NONE
    if not item.sprite_base64:
        return status
    if not decide_kick(getattr(item, status_c), getattr(item, req_c), now,
                       getattr(item, retry_c)):
        return status
    await repo.set_pose_pending(session, item, kind, now)
    background.add_task(run_pose_generation, item.canonical_key, kind)
    return WALK_PENDING
```

- [ ] **Step 4: canonical_repo.py — 4-tuple·retry·reset**

`_POSE_COLUMNS`(라인 91-94)를 4-tuple로:
```python
_POSE_COLUMNS = {
    "walk":   ("walk_status", "walk_sprite_base64", "walk_requested_at", "walk_retry_count"),
    "attack": ("attack_status", "attack_sprite_base64", "attack_requested_at", "attack_retry_count"),
}
```
`set_pose_pending`(라인 97-104)의 언패킹을 4-tuple에 맞춰 수정: `status_c, _, req_c, _ = _POSE_COLUMNS[kind]`.
`set_pose_result`(라인 107-113) 교체(retry 리셋/증가 캡슐화):
```python
async def set_pose_result(session: AsyncSession, item: CanonicalItem, kind: str,
                          sprite_b64, status: str) -> None:
    status_c, sprite_c, _, retry_c = _POSE_COLUMNS[kind]
    setattr(item, sprite_c, sprite_b64)
    setattr(item, status_c, status)
    if status == "ready":
        setattr(item, retry_c, 0)                              # 성공 → 카운트 리셋
    elif status == "failed":
        setattr(item, retry_c, (getattr(item, retry_c) or 0) + 1)  # 실패 → +1
    session.add(item)
    await session.commit()
```
파일 하단에 reset 추가:
```python
async def reset_pose(session: AsyncSession, item: CanonicalItem, kind: str) -> None:
    """유저 [다시 시도]: status=none·retry_count=0으로 되돌려 자동재킥 재개 준비."""
    status_c, _, _, retry_c = _POSE_COLUMNS[kind]
    setattr(item, status_c, "none")
    setattr(item, retry_c, 0)
    session.add(item)
    await session.commit()
```

- [ ] **Step 5: schemas — payload retryCount(per-pose wire)**

`schemas/card.py`의 PosePayload·AttackPosePayload(라인 52-63)에 필드 추가:
```python
class PosePayload(BaseModel):
    walkStatus: str
    walkSpriteBase64: Optional[str] = None
    walkRetryCount: int = 0

class AttackPosePayload(BaseModel):
    attackStatus: str
    attackSpriteBase64: Optional[str] = None
    attackRetryCount: int = 0
```

- [ ] **Step 6: cards.py — GET retryCount + POST retry**

`get_pose`(라인 97-111) 교체:
```python
@router.get("/pose/{key}",
           response_model=Union[PosePayload, AttackPosePayload])
async def get_pose(key: str, kind: str = "walk",
                   session: AsyncSession = Depends(get_session)):
    item = await repo.get_by_key(session, key)
    if item is None:
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    if kind == "walk":
        status = item.walk_status or "none"
        sprite = item.walk_sprite_base64 if status == "ready" else None
        return PosePayload(walkStatus=status, walkSpriteBase64=sprite,
                           walkRetryCount=item.walk_retry_count or 0)
    status = item.attack_status or "none"
    sprite = item.attack_sprite_base64 if status == "ready" else None
    return AttackPosePayload(attackStatus=status, attackSpriteBase64=sprite,
                             attackRetryCount=item.attack_retry_count or 0)


@router.post("/pose/{key}/retry",
            response_model=Union[WalkStatusResponse, AttackStatusResponse])
async def retry_pose(key: str, background: BackgroundTasks, kind: str = "walk",
                     session: AsyncSession = Depends(get_session)):
    item = await repo.get_by_key(session, key)
    if item is None:
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    await repo.reset_pose(session, item, kind)                      # count=0·status=none
    status = await pose_pipeline.request_pose(session, item, kind, background, utcnow())
    if kind == "walk":
        return WalkStatusResponse(walkStatus=status)
    return AttackStatusResponse(attackStatus=status)
```
(임포트에 `BackgroundTasks`가 이미 있으면 재사용. `WalkStatusResponse`/`AttackStatusResponse`가 상단에 import돼 있는지 확인 — 없으면 추가.)

- [ ] **Step 7: 재시도 통합 테스트(신규)**

`tests/test_pose_retry.py` 신규 — repo 통합(postgres, 기존 test_pose_router 패턴 참고: `conftest`의 세션·아이템 픽스처 사용). 최소 케이스:
```python
import pytest
from app.services import canonical_repo as repo
from app.services.pose_pipeline import POSE_MAX_RETRIES

@pytest.mark.asyncio
async def test_failed_increments_retry(session, canonical_item):  # 픽스처는 기존 패턴에 맞춰
    await repo.set_pose_result(session, canonical_item, "attack", None, "failed")
    await session.refresh(canonical_item)
    assert canonical_item.attack_retry_count == 1

@pytest.mark.asyncio
async def test_ready_resets_retry(session, canonical_item):
    await repo.set_pose_result(session, canonical_item, "attack", None, "failed")
    await repo.set_pose_result(session, canonical_item, "attack", "sprite", "ready")
    await session.refresh(canonical_item)
    assert canonical_item.attack_retry_count == 0

@pytest.mark.asyncio
async def test_reset_pose_clears(session, canonical_item):
    await repo.set_pose_result(session, canonical_item, "attack", None, "failed")
    await repo.reset_pose(session, canonical_item, "attack")
    await session.refresh(canonical_item)
    assert canonical_item.attack_retry_count == 0
    assert canonical_item.attack_status == "none"
```
(⚠️ `canonical_item` 픽스처가 conftest에 없으면 `test_pose_router.py`/`test_canonical_repo.py`가 아이템을 만드는 방식을 그대로 복제해 로컬 생성. sprite_base64는 이 테스트에 불필요.)

- [ ] **Step 8: 전체 백엔드 그린**

Run: `cd apps/backend && DEBUG=false pytest -q`
Expected: 전부 PASS(갱신된 pose_pipeline + 신규 retry + 기존).

- [ ] **Step 9: Commit**
```bash
git add apps/backend/app/services/canonical_repo.py apps/backend/app/services/pose_pipeline.py apps/backend/app/routers/cards.py apps/backend/app/schemas/card.py apps/backend/tests/test_pose_pipeline.py apps/backend/tests/test_pose_retry.py
git commit -m "$(cat <<'EOF'
feat(pose): 실패 재시도 수명주기 — decide_kick(+retry_count·MAX 3)·set_pose_result 리셋/증가·POST /pose/retry·GET retryCount

failed는 3회까지 자동재킥, 초과 시 중단→수동 [다시 시도]. 글로벌 canonical 카운트.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 5: 전투 시작 자동제외 + 안내(골든 byte-identical 게이트) ⭐

**Files:**
- Modify: `apps/mobile/lib/features/home/home_screen.dart:37-46` (onPressed)
- Test: `apps/mobile/test/home/battle_entry_test.dart` (신규)

**Interfaces:**
- Consumes: `battleDeckFrom(active)`·`BattleDeckResult`(T2), `deckStore.activeDeck`, `BattleScreen(playerDeck:, seed:)`.

**⭐ 골든 게이트:** 이 태스크는 전투 진입 덱을 필터링한다. 기존 전투 골든/시뮬 테스트는 mock 덱(canonicalKey='')만 쓰므로 `battleDeckFrom`이 제외 0 → `kept`=원본 → **전달 덱 byte-identical**. 검증: `flutter test test/battle/`가 **무수정 전부 그린**(골든 재생성 0). deckStore.activeDeck 불변도 확인.

- [ ] **Step 1: 실패 테스트 작성**

`apps/mobile/test/home/battle_entry_test.dart` 신규 — 순수 `battleDeckFrom`는 T2가 커버하므로, 이 태스크는 홈 배선의 **분기(제외 토스트/미달 차단/정상 진입)** 를 검증. 위젯 통합이 무거우면 홈 핸들러가 호출하는 **동일 판정을 재현하는 스모크**로:
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/features/home/home_screen.dart';

void main() {
  testWidgets('홈이 뜨고 전투 시작 버튼 존재(배선 후 크래시 없음)', (tester) async {
    await tester.pumpWidget(const MaterialApp(home: HomeScreen()));
    await tester.pump();
    expect(find.text('전투 시작'), findsOneWidget);
  });
}
```
(⚠️ 기본 activeDeck=mock 8장(전부 완성취급)이라 위젯에서 미완성 시나리오를 직접 만들기 어려움 — 분기 로직의 핵심(제외 카운트·playable)은 T2 `battleDeckFrom` 테스트가 이미 단위로 커버. 이 태스크는 배선 스모크 + 아래 골든 게이트가 회귀 방어.)

- [ ] **Step 2: 스모크 확인**

Run: `cd apps/mobile && flutter test test/home/battle_entry_test.dart`
Expected: PASS.

- [ ] **Step 3: home_screen onPressed 배선**

`home_screen.dart`의 onPressed(라인 37-46) 교체:
```dart
                onPressed: () {
                  final r = battleDeckFrom(deckStore.activeDeck);
                  final messenger = ScaffoldMessenger.of(context);
                  if (!r.playable) {
                    messenger.showSnackBar(SnackBar(
                      content: Text(
                          '준비 중 카드가 많아 전투를 시작할 수 없어요 (최소 $kMinBattleDeckSize장 필요)'),
                      duration: const Duration(seconds: 3),
                    ));
                    return;
                  }
                  if (r.excludedCount > 0) {
                    messenger.showSnackBar(SnackBar(
                      content: Text('준비 중 카드 ${r.excludedCount}장을 빼고 시작해요'),
                      duration: const Duration(seconds: 2),
                    ));
                  }
                  Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => BattleScreen(
                        playerDeck: r.kept, // 완성 카드만 — deckStore는 불변
                        seed: DateTime.now().millisecondsSinceEpoch & 0x7fffffff,
                      ),
                    ),
                  );
                },
```
import 추가: `import '../deck/deck_logic.dart';`(이미 있음 — `battleDeckFrom`이 여기). `kMinBattleDeckSize`는 game_models(이미 import).

- [ ] **Step 4: 골든 게이트 + 전체 그린**

Run: `cd apps/mobile && flutter test && flutter analyze`
Expected: **전투 골든/시뮬 테스트 무수정 그린**(mock 덱 필터 제외 0 → 입력 불변) + 신규 스모크 그린 + analyze clean.

- [ ] **Step 5: Commit**
```bash
git add apps/mobile/lib/features/home/home_screen.dart apps/mobile/test/home/battle_entry_test.dart
git commit -m "$(cat <<'EOF'
feat(deck): 전투 시작 시 미완성 카드 자동 제외 + 안내(미달 시 차단)

battleDeckFrom으로 완성 카드만 전투에 전달. deckStore 불변. mock 덱은 제외0→골든 byte-identical.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## Task 6: 실패 UI(상세 화면 재시도/삭제) + PoseStatusClient + store 삭제

**Files:**
- Modify: `apps/mobile/lib/data/walk_pose_service.dart` (parsePoseRetryCount·PoseStatusClient·kPoseFailRetryThreshold)
- Modify: `apps/mobile/lib/data/collection_store.dart:147` (removeCaptured 추가)
- Modify: `apps/mobile/lib/features/collection/card_detail_screen.dart` (Stateful·실패 UI)
- Test: `apps/mobile/test/data/pose_status_client_test.dart`(파서), `apps/mobile/test/collection/card_detail_failure_test.dart`(신규)

**Interfaces:**
- Consumes: `GET /pose?kind=`가 `{'${kind}Status', '${kind}RetryCount'}` 반환(T4). `POST /pose/{key}/retry?kind=`(T4). `collectionStore`·`CollectionRepository.removeCaptured`(이미 존재).
- Produces:
  - `int parsePoseRetryCount(Map j, String kind)` — `j['${kind}RetryCount'] as int? ?? 0`.
  - `const int kPoseFailRetryThreshold = 3` (백엔드 POSE_MAX_RETRIES 미러).
  - `abstract class PoseStatusClient { Future<({String status, int retryCount})?> fetchPoseStatus(String kind, String key); Future<void> retryPose(String kind, String key); }` — HttpWalkPoseClient가 implements.
  - `CollectionStore.removeCaptured(OwnedCard card)`.

- [ ] **Step 1: 파서 + store 삭제 실패 테스트**

`apps/mobile/test/data/pose_status_client_test.dart` 신규:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/walk_pose_service.dart';

void main() {
  test('parsePoseRetryCount는 per-pose 필드 읽고 없으면 0', () {
    expect(parsePoseRetryCount({'attackRetryCount': 3}, 'attack'), 3);
    expect(parsePoseRetryCount({'walkRetryCount': 1}, 'walk'), 1);
    expect(parsePoseRetryCount(const {}, 'attack'), 0);
  });
  test('kPoseFailRetryThreshold는 백엔드 상한(3) 미러', () {
    expect(kPoseFailRetryThreshold, 3);
  });
}
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/mobile && flutter test test/data/pose_status_client_test.dart`
Expected: 컴파일 실패(`parsePoseRetryCount`·`kPoseFailRetryThreshold` 미정의).

- [ ] **Step 3: walk_pose_service.dart — 파서·임계·PoseStatusClient**

`parsePoseSprite`(라인 14-17) 아래에:
```dart
/// per-pose retryCount 파서(`'${kind}RetryCount'`). 없으면 0.
int parsePoseRetryCount(Map<String, dynamic> j, String kind) =>
    (j['${kind}RetryCount'] as num?)?.toInt() ?? 0;

/// 실패 UI 임계(백엔드 POSE_MAX_RETRIES 미러). 이 이상 실패 + status=='failed'면 [다시 시도]/[삭제].
const int kPoseFailRetryThreshold = 3;
```
`PoseClient` 선언(라인 32-35) 아래에 신규 인터페이스(기존 PoseClient/WalkPoseClient fake 무영향):
```dart
/// 상세 화면 전용: 포즈 상태 조회 + 재시도. no-throw(조회 실패→null / 재시도 실패→무시).
/// PoseClient(requestPose/pollPose)와 분리 — 기존 PoseClient fake를 안 깨기 위함.
abstract class PoseStatusClient {
  /// GET /pose?kind= → (status, retryCount). 네트워크/비200 → null(조회 불가). 절대 throw 안 함.
  Future<({String status, int retryCount})?> fetchPoseStatus(String kind, String key);

  /// POST /pose/{key}/retry?kind=. no-throw.
  Future<void> retryPose(String kind, String key);
}
```
`HttpWalkPoseClient`(라인 37)의 `implements`에 `PoseStatusClient` 추가하고 메서드 구현(클래스 내부, pollPose 아래):
```dart
  @override
  Future<({String status, int retryCount})?> fetchPoseStatus(
      String kind, String key) async {
    try {
      final r = await http
          .get(Uri.parse('$kBackendBaseUrl/api/v1/cards/pose/$key?kind=$kind'))
          .timeout(const Duration(seconds: 20));
      if (r.statusCode != 200) return null; // 조회 불가 → null(⏳ 폴백)
      final j = jsonDecode(r.body) as Map<String, dynamic>;
      return (status: parsePoseStatus(j, kind), retryCount: parsePoseRetryCount(j, kind));
    } catch (_) {
      return null; // 오프라인/에러 → null, 절대 실패 UI 아님
    }
  }

  @override
  Future<void> retryPose(String kind, String key) async {
    try {
      await http
          .post(Uri.parse('$kBackendBaseUrl/api/v1/cards/pose/$key/retry?kind=$kind'))
          .timeout(const Duration(seconds: 20));
    } catch (_) {
      // no-throw
    }
  }
```
(선언부: `class HttpWalkPoseClient implements WalkPoseClient, PoseClient, PoseStatusClient {`)

- [ ] **Step 4: collection_store.removeCaptured 추가**

`collection_store.dart`의 `_applyPose`(라인 131-146) 아래, 클래스 닫기 전에:
```dart
  /// 촬영 카드 삭제(상세 [카드 삭제]): 목록에서 제거 + 로컬 파일 삭제(best-effort).
  void removeCaptured(OwnedCard card) {
    _cards.removeWhere((c) => c.id == card.id);
    notifyListeners();
    _repo?.removeCaptured(card.id).ignore();
  }
```

- [ ] **Step 5: card_detail 실패 UI 테스트 작성**

`apps/mobile/test/collection/card_detail_failure_test.dart` 신규 — fake PoseStatusClient 주입. 세 상태를 검증(실패UI / ⏳ / 조회null→⏳·버튼없음):
```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:snapforge/data/walk_pose_service.dart';
import 'package:snapforge/features/collection/card_detail_screen.dart';

class _FakeStatus implements PoseStatusClient {
  final ({String status, int retryCount})? result;
  _FakeStatus(this.result);
  @override
  Future<({String status, int retryCount})?> fetchPoseStatus(String kind, String key) async => result;
  @override
  Future<void> retryPose(String kind, String key) async {}
}

OwnedCard _card() => OwnedCard(
  id: 'x', name: '테스트', element: CardElement.metal, rarity: CardRarity.common,
  icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
  effectName: 'e', effectDesc: 'd', canonicalKey: 'k'); // 포즈 없음 → 조회 대상

Future<void> _pump(WidgetTester t, PoseStatusClient c) async {
  await t.pumpWidget(MaterialApp(home: CardDetailScreen(card: _card(), statusClient: c)));
  await t.pumpAndSettle();
}

void main() {
  testWidgets('failed && retry>=3 → 재시도/삭제 버튼', (t) async {
    await _pump(t, _FakeStatus((status: 'failed', retryCount: 3)));
    expect(find.text('다시 시도'), findsWidgets);
    expect(find.text('카드 삭제'), findsWidgets);
  });
  testWidgets('pending → ⏳, 버튼 없음', (t) async {
    await _pump(t, _FakeStatus((status: 'pending', retryCount: 0)));
    expect(find.text('다시 시도'), findsNothing);
  });
  testWidgets('조회 실패(null) → ⏳ 폴백, 실패 UI 없음', (t) async {
    await _pump(t, _FakeStatus(null));
    expect(find.text('다시 시도'), findsNothing);
    expect(find.text('카드 삭제'), findsNothing);
  });
}
```

- [ ] **Step 6: 실패 확인**

Run: `cd apps/mobile && flutter test test/collection/card_detail_failure_test.dart`
Expected: 컴파일 실패(`CardDetailScreen`이 `statusClient` 파라미터·실패 UI 없음).

- [ ] **Step 7: card_detail_screen.dart — Stateful + 실패 UI**

`CardDetailScreen`을 StatefulWidget으로 전환(생성자에 `statusClient` 옵셔널 추가), initState에서 미완료 포즈 상태 조회, 실패 확증 시만 액션 노출. 전체 교체:
```dart
import 'package:flutter/material.dart';

import '../../core/theme/app_theme.dart';
import '../../data/collection_store.dart';
import '../../data/models/game_models.dart';
import '../../data/walk_pose_service.dart';
import '../../shared/card_widgets.dart';

class CardDetailScreen extends StatefulWidget {
  final OwnedCard card;
  final PoseStatusClient? statusClient; // 테스트 주입(기본 HttpWalkPoseClient)
  const CardDetailScreen({super.key, required this.card, this.statusClient});

  @override
  State<CardDetailScreen> createState() => _CardDetailScreenState();
}

class _CardDetailScreenState extends State<CardDetailScreen> {
  late final PoseStatusClient _client = widget.statusClient ?? HttpWalkPoseClient();
  final Map<String, ({String status, int retryCount})?> _fetched = {};

  @override
  void initState() {
    super.initState();
    _refreshPoses();
  }

  Future<void> _refreshPoses() async {
    final c = widget.card;
    if (c.canonicalKey.isEmpty) return;
    for (final kind in const ['walk', 'attack']) {
      if (poseReady(c, kind)) continue; // 로컬에 있으면 조회 불필요
      final r = await _client.fetchPoseStatus(kind, c.canonicalKey);
      if (mounted) setState(() => _fetched[kind] = r);
    }
  }

  bool _isFailed(String kind) {
    final f = _fetched[kind];
    return f != null && f.status == 'failed' && f.retryCount >= kPoseFailRetryThreshold;
  }

  Future<void> _retry(String kind) async {
    await _client.retryPose(kind, widget.card.canonicalKey);
    if (mounted) setState(() => _fetched[kind] = (status: 'none', retryCount: 0));
  }

  void _delete() {
    collectionStore.removeCaptured(widget.card);
    Navigator.of(context).pop();
  }

  String _poseGlyph(String kind) {
    if (poseReady(widget.card, kind)) return '✓';
    return _isFailed(kind) ? '✗' : '⏳';
  }

  @override
  Widget build(BuildContext context) {
    final card = widget.card;
    final rarityColor = colorForRarity(card.rarity);
    final anyFailed = _isFailed('walk') || _isFailed('attack');
    return Scaffold(
      appBar: AppBar(title: Text(card.name), backgroundColor: AppColors.bg),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.all(18),
              decoration: BoxDecoration(
                color: AppColors.surface,
                borderRadius: BorderRadius.circular(20),
                border: Border.all(
                    color: rarityColor.withValues(alpha: 0.7), width: 2),
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    alignment: WrapAlignment.spaceBetween,
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      RarityPill(
                          text: labelForElement(card.element),
                          color: colorForElement(card.element)),
                      AttackTypePill(
                          icon: iconForAttackType(card.attackType),
                          text: labelForAttackType(card.attackType),
                          color: colorForAttackType(card.attackType)),
                      RarityPill(
                          text: '${labelForRarity(card.rarity)} · Lv.${card.level}',
                          color: rarityColor),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Center(
                    child: Container(
                      width: 90,
                      height: 90,
                      clipBehavior: Clip.antiAlias,
                      decoration: BoxDecoration(
                          color: Colors.black.withValues(alpha: 0.3),
                          shape: BoxShape.circle),
                      child: card.artBytes != null
                          ? Image.memory(card.artBytes!, fit: BoxFit.contain)
                          : Icon(card.icon,
                              size: 42, color: colorForElement(card.element)),
                    ),
                  ),
                  const SizedBox(height: 16),
                  StatBar(label: '공격', value: card.attack, color: AppColors.attack),
                  StatBar(label: '체력', value: card.health, color: AppColors.health),
                  StatBar(label: '속도', value: card.speed, color: AppColors.speed),
                  StatBar(label: '특수', value: card.special, color: AppColors.special),
                  const SizedBox(height: 14),
                  Container(
                    padding: const EdgeInsets.all(10),
                    decoration: BoxDecoration(
                        color: Colors.black.withValues(alpha: 0.25),
                        borderRadius: BorderRadius.circular(10)),
                    child: Row(
                      children: [
                        const Icon(Icons.auto_awesome, size: 16, color: AppColors.gold),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text.rich(TextSpan(children: [
                            TextSpan(
                                text: '${card.effectName} · ',
                                style: const TextStyle(
                                    color: AppColors.gold,
                                    fontWeight: FontWeight.w700, fontSize: 12)),
                            TextSpan(
                                text: card.effectDesc,
                                style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.8),
                                    fontSize: 12)),
                          ])),
                        ),
                      ],
                    ),
                  ),
                  if (card.canonicalKey.isNotEmpty) ...[
                    const SizedBox(height: 10),
                    Text(
                      '모션  walk ${_poseGlyph('walk')}  attack ${_poseGlyph('attack')}',
                      style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.6), fontSize: 12),
                    ),
                    if (anyFailed) ...[
                      const SizedBox(height: 8),
                      Row(
                        children: [
                          if (_isFailed('walk'))
                            _FailAction(label: '다시 시도', onTap: () => _retry('walk')),
                          if (_isFailed('attack'))
                            _FailAction(label: '다시 시도', onTap: () => _retry('attack')),
                          const Spacer(),
                          _FailAction(label: '카드 삭제', danger: true, onTap: _delete),
                        ],
                      ),
                    ],
                  ],
                ],
              ),
            ),
            const Spacer(),
            FilledButton.icon(
              onPressed: () {},
              icon: const Icon(Icons.upgrade),
              style: FilledButton.styleFrom(
                backgroundColor: AppColors.gold,
                foregroundColor: const Color(0xFF412402),
                padding: const EdgeInsets.symmetric(vertical: 16),
                textStyle: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
              ),
              label: const Text('강화하기'),
            ),
          ],
        ),
      ),
    );
  }
}

class _FailAction extends StatelessWidget {
  final String label;
  final bool danger;
  final VoidCallback onTap;
  const _FailAction({required this.label, required this.onTap, this.danger = false});

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: TextButton(
        onPressed: onTap,
        style: TextButton.styleFrom(
          foregroundColor: danger ? AppColors.attack : AppColors.gold,
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        ),
        child: Text(label, style: const TextStyle(fontSize: 12)),
      ),
    );
  }
}
```

- [ ] **Step 8: store 삭제 테스트(선택 — 최소)**

`apps/mobile/test/data/collection_store_remove_test.dart` 신규(가벼운 단위):
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/models/game_models.dart';
import 'package:flutter/material.dart';

void main() {
  test('removeCaptured는 목록에서 카드 제거 + notify', () {
    final store = CollectionStore(); // repo null → 파일 미접촉
    final before = store.cards.length;
    final c = OwnedCard(
      id: 'del-me', name: 'x', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: 'k');
    store.add(c);
    expect(store.cards.length, before + 1);
    var notified = false;
    store.addListener(() => notified = true);
    store.removeCaptured(c);
    expect(store.cards.any((x) => x.id == 'del-me'), isFalse);
    expect(notified, isTrue);
  });
}
```

- [ ] **Step 9: 전체 그린 + analyze**

Run: `cd apps/mobile && flutter test && flutter analyze`
Expected: 신규 3파일 그린 + 기존 전부 그린(card_detail 사용처 무깨짐 — collection_screen이 `CardDetailScreen(card:)`만 넘기므로 옵셔널 statusClient는 무영향) + analyze clean.

- [ ] **Step 10: Commit**
```bash
git add apps/mobile/lib/data/walk_pose_service.dart apps/mobile/lib/data/collection_store.dart apps/mobile/lib/features/collection/card_detail_screen.dart apps/mobile/test/data/pose_status_client_test.dart apps/mobile/test/collection/card_detail_failure_test.dart apps/mobile/test/data/collection_store_remove_test.dart
git commit -m "$(cat <<'EOF'
feat(pose): 상세 화면 실패 UI — 서버확증(failed&retry>=3) 시 [다시 시도]/[카드 삭제], 조회실패→⏳ 폴백

PoseStatusClient(fetchPoseStatus·retryPose, no-throw·nullable) + CollectionStore.removeCaptured. 실패UI는 서버확증 시만.

Co-Authored-By: Claude Opus 4.8 (1M context) <noreply@anthropic.com>
EOF
)"
```

---

## 최종 검증
- 백엔드 `DEBUG=false pytest -q` 전부 PASS(드리프트/enum-label/retry/pose_pipeline). 클라 `flutter test` 전부·`flutter analyze` clean.
- **골든 게이트(T5):** 전투 골든/시뮬 테스트 무수정 그린 = 전투진입 필터가 mock 덱을 안 바꿈(byte-identical).
- **sim 무접촉:** `git diff main..HEAD -- apps/mobile/lib/features/battle/sim/`가 비어 있음.
- `git status`에 dev파일(`card_gen_service.dart` 터널 URL) 여전히 미커밋.
- 기기(별도): 미완성 카드가 덱빌더 회색·탭 안내 / 8장 중 일부 미완성 덱으로 전투 시작→제외 토스트+완성 카드로 진입 / 상세에서 실패 카드 [다시 시도]/[삭제] / 오프라인 상세 진입 시 실패 UI 안 뜨고 ⏳.

## 비목표 (백로그)
- 세션 중 상세 실시간 재폴(자동 갱신) — 진입 시 1회 조회 + 수동 [다시 시도].
- retry_count per-user 분리(현재 글로벌 canonical).
- 덱빌더 타일에서 failed vs pending 시각 구분(지금 상세에서만).
- deckStore.save 방어적 재검증(전투진입 필터가 실질 안전망).
