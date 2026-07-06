# 편성 기준(완전주의) — 설계 (walk+attack 완성이어야 편성 가능)

## 개요
전투 덱 편성 규칙: **카드는 walk·attack 두 포즈가 모두 로컬에 존재해야 편성 가능**. "편성된 카드 = 모든 모션 완성" 보장 → 전투 필드에 "둥실 떠다니는(포즈 없는)" 미완성 카드 0. 판정은 이미 머지된 순수 헬퍼로 표현된다: **편성가능 ⇔ `!motionPending(card)`** (game_models.dart:272). 신규 예측 로직 없음 — 기존 헬퍼·기존 disabled 배선 재사용이 설계의 핵심.

**규모:** 클라 편성/렌더 로직(경계 1·2·3·5) + 백엔드 실패-재시도 슬라이스(경계 4, Alembic 5번째). sim(`features/battle/sim/`) 무접촉·골든 byte-identical.

## 확정 결정 (브레인스토밍 경계 1–5)
| # | 경계 | 결정 |
|---|------|------|
| 1 | mock/프리셋 카드 | **canonicalKey=='' 예외** — 새 플래그 없음. `motionPending`이 이미 빈 key를 false 처리 → mock은 자동으로 "편성 가능". |
| 2 | 이미 덱에 든 미완성 카드 | **전투 진입 시 자동 제외 + 안내(C 변형)** — 미완성 카드만 빼고 진입 + "준비 중 N장 제외" 토스트. 남은 장수가 최소 미달일 때만 진입 차단 + 안내. **저장된 덱(deckStore)은 불변**(전투용 임시 필터). |
| 3 | 오프라인 | **특례 없음(A)** — 판정이 순수 로컬이라 오프라인이어도 항상 판정 가능. 오프라인 = 그냥 "아직 미완성". |
| 4 | 실패 처리 + 재시도 카운트 | **서버 컬럼(canonical_item.walk/attack_retry_count) + N=3** — 초과 시 상세 화면에서 [다시 시도]/[카드 삭제](삭제=유저 선택). Alembic 5번째. |
| 5 | 덱빌더 UX | **회색 비활성 + 기존 ⏳ 뱃지 + 탭 안내(A)** — 기존 `disabled`(Opacity 0.4) 재사용, 미완성 타일 탭 시 사유 스낵바. |

---

## 핵심 원칙 (회귀 방지)
- **sim·골든 무접촉.** 편성 게이트·전투진입 필터·실패 UI는 전부 렌더/데이터/편성 로직. `features/battle/sim/`의 어떤 파일도 수정하지 않는다. 전투 골든 테스트는 preset/mock 덱(canonicalKey='')을 쓰므로 필터가 아무것도 제외하지 않아 **byte-identical**.
- **기존 헬퍼 재사용.** `motionPending`(game_models.dart:272)이 편성 판정의 단일 소스. 신규 판정식 금지.
- **저장 덱 불변.** 경계 2의 "자동 제외"는 전투에 넘기는 **임시 리스트**만 필터링. `deckStore.activeDeck`는 절대 변형하지 않는다(유저가 담은 덱 보존, 포즈 완성되면 다음 전투부터 다시 포함).
- **데이터 심 유지.** UI는 `OwnedCard` 직접 소비 현행 그대로. 새 상태관리 도입 없음.

---

## 데이터 모델 변경

### 백엔드 — canonical_item 재시도 카운트 (경계 4)
`canonical_item`에 **2컬럼 신규**: `walk_retry_count`·`attack_retry_count` (`Optional[int]`, nullable, `None≡0`). walk_status/attack_status·*_requested_at 옆에 나란히. **Alembic 다섯 번째 실전 마이그**(체인 …→f60fd6895459→신규, 전부 nullable 패턴 동일).

`_POSE_COLUMNS`(canonical_repo.py)를 3-tuple → **4-tuple**로 확장:
```
_POSE_COLUMNS = {
  "walk":   ("walk_status",   "walk_sprite_base64",   "walk_requested_at",   "walk_retry_count"),
  "attack": ("attack_status", "attack_sprite_base64", "attack_requested_at", "attack_retry_count"),
}
```

**설계 노트(캐시 아키텍처의 일관 적용, 비대칭 아님):** 각 카운트는 **원인이 있는 곳**에 산다. 포즈 생성의 원인(idle 스프라이트 + Kontext)은 유저 무관하게 동일 → 실패도 유저 무관하게 동일 → 그래서 retry_count는 canonical(글로벌 생성물)에 위치. 반면 카드 소유는 per-user → [카드 삭제]는 collection(유저 소유)에 위치. 즉 canonical=글로벌 생성물 / collection=유저 소유라는 기존 캐시 아키텍처를 그대로 따른 것.
- **유저 A의 [다시 시도] 성공 시 같은 물체의 다른 유저도 즉시 혜택**(글로벌 dedup의 자연 확장 — B가 나중에 같은 물체를 찍으면 이미 ready인 포즈를 캐시 히트).
- **[카드 삭제]는 per-user**: 유저의 OwnedCard 로컬 제거(`<id>.walk/attack.png`), 글로벌 canonical은 미삭제 → 타 유저는 여전히 그 아이템으로 재시도·성공 가능.

### 클라 — 무변경
`OwnedCard`는 필드 추가 없음. 편성 판정은 로컬 바이트(walkArtBytes/attackArtBytes)만 보는 기존 헬퍼로 충분. 실패 상태(status/retryCount)는 **상세 화면이 필요 시 서버에서 온디맨드 조회**(로컬 영속 상태 추가 안 함).

---

## 경계 1 — mock/프리셋 예외 (canonicalKey)
**결정:** 별도 플래그 없이 `canonicalKey.isEmpty`가 예외 판별자. 근거: 명시 플래그 0건(코드 전수), `motionPending(c) = c.canonicalKey.isNotEmpty && (…)`이 이미 빈 key를 false로 처리(game_models.dart:270-273). mock 12장 전부 canonicalKey=''(mock_data.dart), 구조적으로 walk/attackArtBytes를 가질 수 없음.

**함수(신규, game_models.dart 모듈 스코프):**
```dart
/// 편성 가능 = 모션 완성(또는 mock/프리셋 예외). motionPending의 반대.
bool equipReady(OwnedCard c) => !motionPending(c);
```
- 실촬영 카드(canonicalKey 있음)만 실제 게이트. prod엔 canonicalKey='' 카드 없음(recognize가 항상 key 부여) → 예외는 사실상 dev mock 전용.
- 이 한 함수가 경계 2·5의 판정 소스.

---

## 경계 5 — 덱빌더 게이트 (회색 + ⏳ + 탭 안내)
**현황:** `_PickerCard`에 `disabled` 배선 이미 존재(현재 `!selected && !_canAdd` = 예산/슬롯). disabled → `Opacity(0.4)` + `onTap=null`(deck_builder_screen.dart:94,249-252). motionPending 카드는 이미 우하단 ⏳ 뱃지 표시(:313). **예산블록엔 ⏳ 없음 → ⏳가 이미 두 사유를 시각 구분.**

**변경:**
1. **순수 사유 함수(deck_logic.dart 신규):**
```dart
/// 피커에서 이 카드를 담을 수 없는 사유(담을 수 있으면 null). 이미 담긴 카드(selected)는 항상 제거 가능→null.
String? pickerBlockReason(OwnedCard c, List<OwnedCard> draft, {required bool selected}) {
  if (selected) return null;
  if (!equipReady(c)) return '모션 준비 중이에요 — 완성되면 편성할 수 있어요';
  if (draft.length >= kMaxDeckSize) return '덱이 가득 찼어요 (최대 8장)';
  if (wouldExceedBudget(draft, c)) return '덱 예산을 초과해요';
  return null;
}
```
2. **_PickerCard 배선:** `disabled = !selected && pickerBlockReason(card, _draft, selected: selected) != null` (motionPending 포함, 시각은 기존 Opacity 0.4 그대로 — ⏳ 뱃지가 사유 구분자).
3. **탭 안내(신규 동작):** 현재 disabled 타일은 `onTap=null`이라 탭이 죽어있음. 변경 → disabled여도 탭은 살려 **스낵바로 사유 표시**(예산블록도 동일하게 사유 스낵바). 탭 핸들러:
```
onTap: () {
  final reason = pickerBlockReason(card, _draft, selected: _inDraft(card));
  if (reason != null) { showSnackBar(reason); return; }  // 담기 거부 + 안내
  _toggle(card);
}
```
`_canAdd`는 `pickerBlockReason(...) == null`로 대체(단일 소스). 시각은 disabled=회색 유지.

---

## 경계 2 — 전투 진입 자동 제외 + 안내 (구체)
**"자동 제외" 로직이 사는 곳: 순수 함수(deck_logic.dart) + 호출은 홈 "전투 시작" 핸들러(`home_screen.dart`, Navigator.push 직전).** battle_screen 진입점이 아니라 **홈 버튼 핸들러**에 두는 이유: 화면 전환·Flame 게임 생성 전에 판정·안내가 끝나 UX 우월(전투 진입 실패를 화면 깜빡임 없이 처리). deckStore는 미변형.

**상수(game_models.dart, kMaxDeckSize·kDeckBudgetMax 옆):**
```dart
const int kMinBattleDeckSize = 4; // 전투 성립 최소 장수 = BattleConfig.handSize(현재 4). 가드 테스트로 드리프트 방지
```
**순수 함수(deck_logic.dart 신규):**
```dart
class BattleDeckResult {
  final List<OwnedCard> kept;    // equipReady 카드만(완성)
  final int excludedCount;       // 준비 중이라 제외된 수
  const BattleDeckResult(this.kept, this.excludedCount);
  bool get playable => kept.length >= kMinBattleDeckSize;
}

BattleDeckResult battleDeckFrom(List<OwnedCard> active) {
  final kept = active.where(equipReady).toList(growable: false);
  return BattleDeckResult(kept, active.length - kept.length);
}
```

**홈 "전투 시작" 배선(home_screen.dart onPressed):**
```
final r = battleDeckFrom(deckStore.activeDeck);
if (!r.playable) {
  showSnackBar('준비 중 카드가 많아 전투를 시작할 수 없어요 (최소 $kMinBattleDeckSize장 필요)');
  return;                                  // 진입 차단
}
if (r.excludedCount > 0) {
  showSnackBar('준비 중 카드 ${r.excludedCount}장을 빼고 시작해요');   // 안내 토스트
}
Navigator.push(... BattleScreen(playerDeck: r.kept, seed: ...));   // 완성 카드만 전달
```
- **최소 장수 기준 = `kMinBattleDeckSize` = 4** (= `BattleConfig.handSize`, 전투 손패 크기 = 전투가 성립하는 하한). game_models.dart에 상수로 두되(deck_logic이 sim을 import하지 않도록), **가드 테스트** `kMinBattleDeckSize >= BattleConfig.handSize`로 드리프트 방지. (원하면 8로 올려 "완성 8장만 전투" 엄격 모드 가능 — 현재는 "안 막힘" 우선이라 4.)
- **둥실 0 보장:** BattleScreen은 `r.kept`(전부 equipReady)만 받음 → 렌더에 미완성 카드 없음.
- **덱 불변:** `deckStore.activeDeck`는 원본 8장 유지(준비 중 카드 포함). 다음 전투 때 그 카드가 완성됐으면 자동 포함.
- **AI 덱 무관:** aiPresetDeck은 mock(canonicalKey='')이라 equipReady=true → 필터가 제외 0(항상 8장). 필터는 플레이어 덱에만 적용.

---

## 경계 3 — 오프라인 (특례 없음, 문서화)
`motionPending`/`poseReady`/`equipReady`는 순수 로컬 바이트만 검사(네트워크·판정시 디스크 I/O 0; 바이트는 기동 시 로컬 디스크에서만 하이드레이트). **오프라인이어도 판정은 항상 즉시 가능** → "판정 불가로 규칙 완화" 케이스가 존재하지 않는다. 오프라인의 실제 효과는 "새 포즈를 못 받음"뿐(poll이 에러를 null로 삼킴, no-throw) → 그 카드는 계속 미완성=편성 대기(온라인 복귀 시 완성). **오프라인 감지 코드 없음**(현 no-throw 설계 유지). 이 절은 "의도적으로 아무것도 안 함"을 명시하는 문서.

---

## 경계 4 — 실패 재시도 (백엔드 카운트 + 상세 화면 UI)
**현황:** 백엔드에 이미 `failed` 상태 존재(canonical_item.py: none/pending/ready/failed). `decide_kick`이 failed를 즉시·무제한 재킥(pose_pipeline.py:35). 클라는 failed 인지 못함(poll이 pending/failed 둘 다 null). retry 카운트 컬럼 없음.

### 백엔드
1. **컬럼**(위 데이터 모델): walk/attack_retry_count.
2. **`POSE_MAX_RETRIES = 3`**(pose_pipeline.py 상수).
3. **`decide_kick`에 retry_count 인자 추가**(순수, 시그니처 변경 — 기존 decide_kick 테스트 갱신):
```
def decide_kick(status, requested_at, now, retry_count):
    if status == READY:  return False
    if status == FAILED: return (retry_count or 0) < POSE_MAX_RETRIES  # 소진되면 자동재킥 중단
    if status == PENDING: return requested_at is None or (now - requested_at) >= STALE_THRESHOLD
    return True  # none / None
```
   → failed는 3회까지 자동 재시도, 초과하면 auto-kick 멈추고 유저의 [다시 시도] 대기.
4. **카운트 갱신(canonical_repo.set_pose_result 캡슐화):** 성공(status=ready) → retry_count **0으로 리셋**. 실패(status=failed) → retry_count **+1**. request_pose는 retry_count를 읽어 decide_kick에 전달.
5. **응답에 retryCount 노출:** `GET /pose/{key}?kind=`의 status 응답(WalkStatusResponse/AttackStatusResponse 및 PosePayload/AttackPosePayload)에 `retryCount: int` 추가(클라가 failed-소진 판정용).
6. **[다시 시도] 엔드포인트(신규):** `POST /api/v1/cards/pose/{key}/retry?kind=walk|attack` → retry_count=0 리셋 + status=none으로 되돌린 뒤 `request_pose(kind)`(idle 있으면 즉시 재킥). 응답=갱신된 status.

### 클라 — 실패 UI가 뜨는 화면·조건 (구체)
**화면: `card_detail_screen.dart`(카드 상세).** 조건: 상세 진입 시, 로컬에 아직 없는 포즈(`poseReady(card, kind)==false`)에 한해 `GET /pose/{key}?kind=`로 `{status, retryCount}` 온디맨드 조회. 포즈별 행 렌더:
- **`status=='ready'`이거나 로컬 바이트 있음** → `✓ 완료`.
- **조회 성공 && `status=='failed' && retryCount >= 3`** → `✗ 생성 실패` + **[다시 시도]** · **[카드 삭제]** 버튼.
- **그 외**(pending / failed<3 / none) → `⏳ 준비 중`(서버가 자동 재시도 중).
- **⚠️ 조회 실패/오프라인(네트워크 에러·타임아웃·비200) → `⏳ 준비 중` 폴백.** 서버 상태를 모르는데 "생성 실패"를 띄우면 거짓이므로, **실패 UI([다시 시도]/[삭제])는 오직 조회가 성공해 `failed && retry>=3`를 확인했을 때만** 노출. 조회 불가는 로컬 판정(아직 미완성=⏳)을 그대로 유지. 즉 실패 UI는 서버 확증이 있을 때만, 그 외 모든 불확실은 ⏳로 수렴.

**액션:**
- **[다시 시도]** → `POST …/pose/{key}/retry?kind=` → 다시 `⏳ 준비 중`으로, 재폴/재조회.
- **[카드 삭제]** → `collection_store.removeCaptured(card)`(로컬 OwnedCard + `<id>.walk/attack.png` 삭제) → 상세 pop. **글로벌 canonical은 미삭제**(per-user).

**타일(컬렉션·덱빌더)은 로컬 판정 유지:** 타일 뱃지는 계속 ⏳(=motionPending, 로컬)만 — pending·failed를 구분 안 함(둘 다 "아직 미완성"). 서버 의존 실패 UX는 **상세에만**(타일은 서버 호출 0 유지, 방금 머지된 "폴링0" 원칙 보존). failed 카드도 로컬 바이트 null → motionPending true → 덱 게이트에서 차단됨(일관).

**클라 서비스(walk_pose_service.dart) 추가:** `fetchPoseStatus(kind, key) -> ({String status, int retryCount})?`(GET, **no-throw·nullable**: 네트워크 에러·타임아웃·비200 → **`null` 반환**, 상세 화면은 null을 "조회 불가"로 보고 ⏳ 폴백 — 절대 실패 UI 아님), `retryPose(kind, key)`(POST retry, no-throw). 기존 pollPose(bytes)·requestPose는 그대로.

---

## sim / 골든 불변 (확인)
- **수정 파일에 `features/battle/sim/` 없음.** 편성 게이트(deck_logic·deck_builder)·전투진입 필터(deck_logic·home_screen)·실패 UI(card_detail·pose service)·백엔드(canonical/pose_pipeline/cards/schemas/Alembic) — 전부 sim 밖.
- **골든 byte-identical:** 전투 골든/리플레이 테스트는 preset/mock 덱(canonicalKey='') 사용 → `equipReady=true` → `battleDeckFrom`이 제외 0·`kept`=원본 → 전달 덱 동일 → 렌더/시뮬 입력 불변. `decide_kick` 시그니처 변경은 **백엔드 Python**(Dart sim 아님)이라 골든 무관.
- **BattleSim assert 불변:** kept.length는 항상 `>= kMinBattleDeckSize(=handSize 4)`일 때만 진입 → `assert(len >= handSize)` 항상 통과.

## 후방호환
- **retry_count 컬럼 nullable·None≡0:** 구 canonical 행(카운트 없음)→None→0 취급, decide_kick·set_pose_result 정상. 구 실패 카드는 다음 request 때 0부터 카운트 시작.
- **응답 retryCount 추가는 가산:** 구 클라(필드 무시)는 무영향; 신 클라만 소비.
- **저장 덱·mock:** 기본 activeDeck=mock 8장(canonicalKey='')→전부 equipReady→전투진입 필터 제외 0(기존 동작과 동일). 회귀 없음.
- **schemaVersion(로컬 JSON) 무변경**(OwnedCard 필드 미추가).

## 테스트 전략
- **경계 1·5(순수):** `equipReady`(mock=true·완성=true·미완성=false), `pickerBlockReason`(selected→null·미완성→모션사유·가득→슬롯사유·예산초과→예산사유·우선순위). deck_builder 위젯 스모크(미완성 카드 회색·탭 스낵바·담기 거부).
- **경계 2(순수+위젯):** `battleDeckFrom`(제외 카운트·kept 완성만·playable 임계), `kMinBattleDeckSize >= BattleConfig.handSize` 드리프트 가드. home_screen 스모크(제외>0 토스트·미달 차단·정상 진입) — deckStore 불변 확인.
- **경계 4 백엔드:** `decide_kick`(failed<3→재킥·failed>=3→중단·ready→false·pending stale), set_pose_result(성공 리셋·실패 +1), retry 엔드포인트(리셋+재킥), 응답 retryCount 노출. **기존 decide_kick 테스트는 인자 추가로 갱신**(리팩터 아님·의도된 동작 변경).
- **경계 4 클라:** card_detail 상태별 렌더(ready ✓ / 조회성공+failed>=3 액션 / 그외 ⏳ / **조회 실패(null)→⏳ 폴백·실패 UI 안 뜸**), fetchPoseStatus(성공·null)·retryPose·removeCaptured 배선(fake 서비스). 오프라인/에러 케이스에서 [다시 시도]/[삭제] 버튼 부재를 명시 단언.
- **회귀:** 기존 배틀 골든/시뮬 전부 그린(입력 덱 불변 증명). `flutter test` + `DEBUG=false pytest` 전부.

## 비목표 (백로그)
- 세션 중 실시간 재폴(상세 열려있는 동안 자동 갱신) — 지금은 진입 시 1회 조회 + [다시 시도] 수동.
- retry_count per-user 분리(현재 글로벌 canonical). 실제로 유저별 실패가 갈리면 그때 user_card 계층으로.
- 덱빌더에서 미완성 카드 실패(failed) vs 준비중(pending) 시각 구분(타일). 지금은 상세에서만.
- deckStore.save 방어적 재검증(UI 우회 차단) — 전투진입 필터가 실질 안전망 역할.
- 전투 필드 내 인디케이터(정보 과밀로 계속 제외).
