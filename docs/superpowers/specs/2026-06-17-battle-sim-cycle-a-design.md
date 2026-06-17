# 전투 시뮬 사이클 A — 순수 시뮬 코어 설계 문서

- 날짜: 2026-06-17
- 대상: `apps/mobile/lib/features/battle/sim/` (순수 Dart) + `lib/data/models/card_element.dart`(추출)
- 상태: 승인됨 (writing-plans 단계로 이행)
- 상위 스펙(source-of-truth): `docs/battle-phase1-spec.md`

## 1. 범위

Phase 1 전투의 **순수 시뮬레이션 코어**만 구현한다(스펙 구현순서 1–6단계). 즉 필드·엔티티·틱 루프·이동/타깃팅/교전·타입 배수·타워/승리판정·에너지/핸드/배치·단순 AI까지. **Flame 렌더·HUD·홈 통합·효과(ability)는 범위 밖**(사이클 B·C).

산출물: 입력으로 구동되고 결정적이며 단위/골든 테스트로 검증되는 `BattleSim` (UI 없이 헤드리스로 한 판이 전개·종료됨).

### 비범위
- 렌더(Flame), HUD, 홈 "전투 시작" 연동, 결과 화면 → 사이클 B.
- 효과 ability 컴포넌트(보호막·회복·가속·폭발 등) → 사이클 C. 사이클 A의 `EffectId`는 `none`만 사용(필드는 미리 둠).
- 서든데스 연장전(동점은 v1에서 무승부).

## 2. 설계 불변 원칙
- `sim/` 전체 **순수 Dart** — `package:flutter` import 금지(전용 가드 테스트로 강제).
- **입력 기반·결정적**: 고정 timestep `tick()`, 시드 단일 RNG, wall-clock/`DateTime.now`/무시드 `Random` 금지.
- **시뮬은 렌더를 모름**: 매 틱 불변 스냅샷 `BattleState`만 노출.
- 입력 인터페이스 `BattleInput`은 AI/사람/네트워크 공통 → PvP는 *교체*로 전환.
- 배치 비용 = 카드 `deckCost`(1~4). 스탯 총량 100·타입 RPS 규칙 유지.

## 3. 순수성 ↔ 재사용 충돌 해결 (추출)

`game_models.dart`는 `material.dart`(Color/IconData)를 import하므로 순수 시뮬이 직접 못 쓴다. 최소·비파괴 추출:

- **신규** `lib/data/models/card_element.dart` (순수, no flutter):
  - `enum CardElement { metal, organic, liquid, electronic, mineral }` (game_models에서 이동).
  - `double elementMultiplier(CardElement attacker, CardElement defender)` — 금속>유기물>액체>전자>광물>금속. 유리 1.3 / 불리 0.8 / 그 외 1.0.
- `game_models.dart`: 맨 위에서 `export 'card_element.dart';` (+ 기존 `enum CardElement` 정의 제거하고 이 파일에 의존). `colorForElement`/`labelForElement`는 game_models에 유지. → 기존 `import '.../game_models.dart'` 사용처(컬렉션/덱 등) **무수정**.
- 시뮬은 `card_element.dart`만 import. `OwnedCard → UnitSpec` 어댑터는 **사이클 B**.

## 4. 모듈 구성 (`lib/features/battle/sim/`)

| 파일 | 책임 |
| --- | --- |
| `vec2.dart` | 순수 불변 2D 벡터(add/sub/scale/length/distanceTo). Offset 대체. |
| `battle_rng.dart` | 시드 기반 결정적 RNG(xorshift64). `nextInt(max)`, `nextDouble()`. 플랫폼 무관. |
| `battle_config.dart` | 모든 튜닝 상수 일원화(§7). |
| `unit_spec.dart` | `UnitSpec`(cardId·element·attack/health/speed/special·cost·effectId) + `DeckSpec`(8장 큐 소스) + `enum EffectId { none }`(사이클 A는 none만; 효과 값은 사이클 C에서 추가). |
| `battle_field.dart` | 필드 치수·강·배치구역·타워 스폰·**레인 폴리라인 웨이포인트**(§5). 레인 전진 helper. |
| `entity.dart` | 가변 엔티티: id·owner·pos·element·base스탯·hp·maxHp·state(moving/attacking/dying)·targetId·attackCooldownTicks·lane·waypointIndex·isStructure·effectId. 파생 getter(moveSpeedPerTick·attackDamage·attackIntervalTicks·attackRange)는 config 공식. |
| `combat.dart` | 순수 함수: `damageFor(attacker, defender)` = `attack × elementMultiplier`(타워는 element 영향 X로 처리 가능), 피해 적용, 사망 판정. |
| `targeting.dart` | **레인 스코프 전방 타깃팅**(§6) + 폴리라인 이동 스텝. |
| `input.dart` | `sealed class BattleInput` + `DeployInput(cardId, lane, {double? depthY}, tick)`. |
| `commander.dart` | `abstract class Commander { List<BattleInput> decide(BattleStateView view, int tick); }`. |
| `ai_commander.dart` | 단순 AI: 에너지 차면 핸드의 감당 가능 카드를 레인(시드 RNG로 선택) 배치. |
| `battle_state.dart` | 불변 스냅샷(§8) + `debugAsciiField()`(테스트용 텍스트 덤프). |
| `battle_sim.dart` | `BattleSim`: 가변 월드 + `applyInput()` + `tick()`(결정적 파이프라인 §9) + `BattleState get state` + `BattleResult? get result`. |
| `battle_runner.dart` | 얇은 드라이버: sim + 두 Commander를 묶어 매 틱 입력 수집→applyInput→tick. |

## 5. 필드 모델 (battle_field.dart)

논리 좌표 연속값. `me`는 하단(y 큼) 방어·상단(y 작음) 공격, `ai`는 반대. 강 `y = h/2`.

시작값(§7 config): `w=360, h=640`. 레인 center-x: 좌 `72`, 중 `180`, 우 `288`(간격 108). 타워:
- `ai`(상단): king `(180,48)`, 좌타워 `(72,192)`, 우타워 `(288,192)`.
- `me`(하단): king `(180,592)`, 좌타워 `(72,448)`, 우타워 `(288,448)`.

배치구역: `me`는 `y > h/2`(자기 절반), `ai`는 `y < h/2`.

### 레인 = 킹으로 수렴하는 웨이포인트 폴리라인 (직선 아님) [필수 2]
킹타워가 진영당 1개(후방 중앙)라 좌/우 레인 유닛이 사이드 타워 이후 킹에 도달할 경로가 필요. 각 레인을 **웨이포인트 목록**으로 정의(패스파인딩 없음). `me` 기준(공격 방향=상단, 적=ai):
- 좌측: `[ (72, river), 적 좌타워(72,192), 적 킹(180,48) ]`
- 중앙: `[ (180, river), 적 킹(180,48) ]` (레인타워 없음, 킹타워가 방어)
- 우측: `[ (288, river), 적 우타워(288,192), 적 킹(180,48) ]`
`ai`는 미러(적=me의 타워/킹). 세 레인이 킹으로 수렴. 유닛은 자기 레인 폴리라인을 따라 `waypointIndex`를 전진(현재 웨이포인트 도달 시 다음으로). 폴리라인의 구조물 웨이포인트(타워/킹)는 §6 타깃팅에서 교전 대상이 됨.

## 6. 타깃팅 & 이동 (targeting.dart) [필수 1]

**문제 회피**: 유닛은 레인 폴리라인 위에서만 움직이므로 옆 레인 적을 2D 최근접으로 잡으면 도달 불가 락이 걸린다. 따라서:

- **이동 유닛 후보 = 같은 레인의 적 이동유닛 + 자기 레인 폴리라인 상 전방 구조물(다음 타워, 킹)** 로 먼저 필터.
- **전방 필터 + 최근접**: 후보는 "전방"인 것만 — 적 이동유닛은 자신보다 웨이포인트 진척도가 같거나 앞선 것, 구조물(타워/킹)은 항상 전방으로 간주. 그 후보들 중 **유클리드 거리 최소**를 단일 규칙으로 선택.
- **`aggroRadius`(교전 시작 거리)**: 전방 거리 ≤ aggroRadius면 타깃 락 → 그 적을 향해 전진. config로 `aggroRadius < 레인 간격(108)` 보장(교차 레인 누수 원천 차단).
- **`attackRange`(공격 사거리)**: 타깃과 거리 ≤ attackRange면 정지·공격(state=attacking). aggroRadius와 **별개 값**(aggroRadius ≥ attackRange).
- 타깃 없음 → 다음 웨이포인트로 전진(state=moving). 웨이포인트가 적 구조물이면 그 자체가 후보가 되어 자연히 교전.
- **구조물(타워)의 타깃팅은 예외**: 이동하지 않으므로 사거리 내 **2D 최근접 적**(레인 무관) 공격. 모바일 유닛만 레인 스코프 적용.

이동 스텝: `pos += (목표방향 단위벡터) × moveSpeedPerTick`. 목표 = 락된 적 위치(접근) 또는 **현재 구조물 타깃 위치**.

> 구현 노트: 폴리라인 웨이포인트는 **구조물 타깃 순서로 실현**한다 — 비구조 타깃이 없으면 "자기 레인의 적 레인타워(생존 시) → 적 킹" 순으로 타깃하고 그 위치로 이동. 좌/우 레인은 (레인타워→킹)이 곧 폴리라인 정점이고, 중앙은 (킹)뿐이라 세 레인이 자연히 킹으로 수렴. 별도 `waypointIndex` 순회 없이 동일 경로가 나오므로 v1은 이 방식으로 구현(필수1·2 충족). `laneWaypoints` helper는 정의해 두되(렌더/디버그용) 시뮬 이동은 타깃 위치로 구동.

## 7. battle_config.dart (시작값 — 모두 튜닝 대상)

- `tickRate = 30`, `matchDurationTicks = 5400`(180s).
- 에너지: `energyStart = 5.0`, `energyRegenPerTick = 1/30`(+1/s), `energyMax = 10.0`.
- 핸드: `handSize = 4`, 덱 8장.
- 스탯→전투: `attackDamage = attack`; `maxHp = health`; `moveSpeedPerTick = (moveBase + moveK·speed)/tickRate` (`moveBase=8, moveK=0.6`, 단위/초); `attackIntervalTicks = round(atkBase/(1+speed/atkSpeedK) · tickRate)` (`atkBase=1.2s, atkSpeedK=40`); `attackRange = 22`(유닛 공통 시작값).
- 교전: `aggroRadius = 80` (< 레인 간격 108 ✓, ≥ attackRange ✓).
- 필드: `w=360, h=640`, 레인x `[72,180,288]`, 강 `y=320`, 스폰 깊이 기본 = 강 바로 뒤(`me`: `y=336`).
- 타워(스탯 100예산과 별개): 킹 `hp=600, attack=20, range=90, intervalTicks=30`; 레인타워 `hp=360, attack=18, range=80, intervalTicks=33`.
- 타입 배수: `elementMultiplier`(§3).

## 8. BattleState 스냅샷 (battle_state.dart)

불변. 매 틱 `BattleSim.state`가 새로 생성:
- `tick`, `phase`(playing/ended), `result`(없으면 null).
- `entities`: `List<EntitySnapshot>` — `id, cardId, owner, pos, hp, maxHp, state, element, facing, isStructure, lane`.
- 양측 `energy`(double), `hand`(List<cardId> 길이 4), `crowns`(부순 타워 수).
- `towers`: 편의상 entities 중 isStructure 필터(킹/레인 HP 표시용).
- `timeRemainingTicks`.
- `debugAsciiField()`: 필드를 텍스트 그리드로 다운스케일 렌더(타워 K/T, `me` 유닛 대문자·`ai` 소문자, HP 요약 라인). UI 없이 전개 검증·골든 테스트용.

`BattleStateView`(Commander용 읽기 인터페이스)는 BattleState로 충족.

`BattleResult`: `winner`(me/ai/draw), `reason`(kingDestroyed/crownsOnTimeout/draw), `endTick`.

## 9. 결정적 틱 파이프라인 (battle_sim.dart)

`applyInput(input)`는 입력을 **FIFO 보류 큐**에 적재만. `tick()` 1회 = 고정 1/30s:
1. `tick++`.
2. 에너지 재생(양측, `+energyRegenPerTick`, `energyMax` 클램프).
3. **보류 입력 처리(삽입 순서 FIFO)** [보강]: 각 `DeployInput` 검증(핸드에 cardId 존재 · 에너지 ≥ cost · lane 유효 · depthY 없으면 기본 스폰, 있으면 배치구역 내) → 유닛 스폰 · 에너지 차감 · **핸드 큐 순환**(낸 카드 큐 뒤로, 5번째가 핸드로) [보강]. 무효 입력은 무시.
4. 타깃팅: 비구조 엔티티를 **id 오름차순**으로 §6 타깃 갱신.
5. 이동: moving 엔티티 폴리라인 전진(id 오름차순).
6. 교전: 타깃이 attackRange 내 & cooldown 0인 엔티티가 피해(id 오름차순, 구조물 포함).
7. 사망: hp≤0 → dying → 제거. 구조물 사망 시 공격측 crown +1.
8. 승리 판정: 적 킹 파괴 → `result=win(kingDestroyed)`. 아니면 `tick ≥ matchDurationTicks` → crown 비교(많은 쪽 승, 동점 → draw).

엔티티 순회는 항상 **id 오름차순**으로 결정성 보장. 핸드는 큐(RNG 없음). 따라서 RNG는 사실상 **AI 레인 선택**에서만 사용(시드 고정 시 재현).

핸드 큐: 덱 8장을 큐로 보유, `hand = 앞 4장`. 배치 시 해당 카드 큐에서 제거→뒤로 push, 다음 카드가 핸드로 충원. 완전 결정적.

DeployInput depth [보강 선택]: `depthY` 옵션. null이면 기본 스폰 깊이, 지정 시 배치구역 내 검증 후 그 y에 스폰. v1 AI는 lane-only(null).

## 10. AI (ai_commander.dart)

`Commander` 구현. 매 틱 `decide(view, tick)`: 에너지 ≥ (핸드 최저 cost)면, 감당 가능한 핸드 카드 1장 선택(결정적: 핸드 순서 우선 등) + 레인 선택(시드 RNG `nextInt(3)` 또는 반응형) → `[DeployInput(...)]` 반환. 배치 쿨다운(예: N틱)으로 과배치 방지. 사람/네트워크와 동일 `BattleInput` 출력.

## 11. 테스트

순수 코어라 강한 단위/골든 테스트 가능:
- **단위**: RNG 결정성/재현, `elementMultiplier` 5×5, `combat.damageFor`(타입 배수 적용), 레인 스코프 타깃팅(옆 레인 적 무시·전방 최근접 선택), 폴리라인 이동(웨이포인트 진척·킹 수렴), `aggroRadius` vs `attackRange` 분리 동작, 에너지 게이팅(부족 시 배치 거부), 핸드 큐 순환(낸 카드 뒤로), 타워 파괴→crown/즉시승, 타이머 만료→crown 비교/무승부, 한 틱 다중 DeployInput FIFO 순서, AI가 유효 입력 생성.
- **골든/리플레이**: (초기 덱 2개 + 시드 + 스크립트 입력) 고정 → N틱 구동 → **매 틱 `debugAsciiField` 덤프 포함** 최종 state/result 검증 [보강]. 동일 입력 2회 → 동일 결과(리플레이 결정성).
- **순수성 가드**: `sim/` 모든 `.dart`에 `package:flutter` import 없음 검사.

## 12. 데이터 흐름

```
(테스트/Runner) ─ applyInput(DeployInput) ─▶ BattleSim 보류 큐
BattleSim.tick() ─▶ 에너지→입력처리(스폰/핸드큐)→타깃팅→이동→교전→사망→승리판정
              └▶ BattleState(불변 스냅샷)  ─▶ (사이클 B: Flame 렌더가 읽음)
AiCommander.decide(state) ─▶ [BattleInput] ─▶ (Runner가) applyInput
```

## 13. 재사용 / 심(seam) 보존
- 시뮬 입력 계약은 순수 `UnitSpec`/`DeckSpec`. `OwnedCard`/`DeckStore` 연결(어댑터)은 사이클 B에서 추가 — 사이클 A는 그와 독립적으로 완결·테스트.
- `card_element.dart` 추출로 element/타입 로직을 시뮬·UI가 공유(DRY).
