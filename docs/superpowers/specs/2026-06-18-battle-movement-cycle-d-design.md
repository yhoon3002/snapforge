# 전투 사이클 D — 이동/배치 모델 교체 + 최소 가독성 모션 설계 문서

- 날짜: 2026-06-18
- 대상: `apps/mobile/lib/features/battle/` (sim의 field/movement/targeting/input + render 모션)
- 상태: 승인됨 (writing-plans 단계로 이행)
- 상위: `docs/battle-phase1-spec.md`. 선행: 사이클 A(시뮬)·B(렌더+통합).

## 1. 범위 & 불변

CR식 **자유 배치 + 강/다리 이동 모델**로 교체하고, **최소 가독성 모션**(공격 lunge·피격 flash)만 기존 평면 플레이스홀더에 얹어 **이동/배치 손맛**을 검증한다. 풀 2.5D는 **사이클 E**.

### 교체 대상
- sim: `battle_field`(레인→강+다리2), 이동/타깃(`targeting`: 레인레일→자유+다리 라우팅, 레인스코프→근접), `input`(DeployInput: lane→pos), `battle_sim`(pos 스폰·스냅샷), `entity`/`battle_state`(lane 제거), `ai_commander`/`human_commander`(pos).
- render(가벼움): `battle_game`(강·다리 그리기, 공격 lunge, 피격 flash), `battle_screen`(탭→pos), `battle_controller`(읽기전용 prevState/피해감지 추가).

### 불변 (건드리지 않음)
- 결정적 틱 파이프라인, 에너지/핸드 큐, 승리판정, **`Commander`/BattleInput 메커니즘**(sealed BattleInput · `Commander.decide→List` · 러너 라우팅), 순수성·결정성. **`battle_config` 미변경**(에너지 페이싱은 사용자가 직접 핫리로드 튜닝).
- BattleInput **메커니즘**은 불변, **DeployInput 페이로드만** lane→pos 교체.

## 2. Lane 완전 제거 ([권장])

`Lane` enum 폐기. 킹/타워 구분은 **`isKing`**(이미 Entity 보유). 좌/우는 **스폰 위치(Vec2)**일 뿐 런타임 식별 불필요.
- `Entity`에서 `lane` 제거. `EntitySnapshot`에서 `lane` 제거.
- `TowerSpec`에서 `lane` 제거 — `isKing` + `pos`만. `BattleField.towersFor`가 위치를 직접 부여(킹 1 + 좌/우 타워 2).
- 타워 cardId: `'king'` / `'tower'`(렌더는 구조물에 폴백 아이콘 사용 — 좌/우 구분 불필요).
- `DeployInput`에서 lane 제거(아래 §4).

## 3. 필드 (battle_field.dart) — CR 표준

- 좌표·치수는 기존 유지(`fieldW=360, fieldH=640, riverY=320`). **레인 개념 제거.**
- 타워: 킹 `(180, 후방)`, 좌 타워 `(72, ...)`, 우 타워 `(288, ...)` — 기존 위치 재사용(king/lane tower y는 config 그대로).
- **강**: `y=riverY` 중심 `riverHalf` 폭의 띠. 다리 외 구간은 비구조 유닛 **통과 불가 구역**. ⚠️ 강은 "빠지는" 곳이 아님 — 유닛은 절대 물(강 띠의 다리 외 x)에 들어가지 않는다(이동·분리 모두 다리 코리도로 클램프). **별도 낙하/사망 메커니즘 없음.**
- **다리 2개**: 중심 x `[72, 288]`(타워 x와 정렬), 각 `bridgeHalfWidth` 폭. (상수는 field/새 상수 — config 불변이라 battle_field 내 const로 둠.)
- **자유 배치**: 내 절반(소유자별 y) + **임의 x**(필드 범위 클램프). `inDeployZone(owner, pos)`는 y만 판정(이미 x 자유).
- 신규 순수 헬퍼:
  - `bridgesX` (= `[72, 288]`), `nearestBridgeX(double x)`,
  - `nearBridgeX(double x)` (어떤 다리의 `±bridgeHalfWidth` 안인가),
  - `bridgeBandFor(double x)` (해당 다리의 `[min,max]` x 구간),
  - `sameSide(Vec2 a, Vec2 b)` (둘 다 강 위/아래 같은 편인가 — `(a.y-riverY)`와 `(b.y-riverY)` 부호 동일, 강 띠 내는 "건너는 중"으로 별도 취급),
  - `inRiverBand(Vec2 p)` (`|p.y-riverY| < riverHalf`).

## 4. DeployInput (input.dart) — 위치 페이로드

- `class DeployInput extends BattleInput { final String cardId; final Vec2 pos; ... }` (lane/depthY 제거).
- `battle_sim._deployFor`: x를 `[0, fieldW]` 클램프 → `inDeployZone(owner, posClamped)` 검증 → `Entity.unit(pos: posClamped)` 스폰(에너지/핸드 규칙 불변).
- `HumanCommander.enqueueDeploy(String cardId, Vec2 pos)` → `decide`가 `DeployInput(pos, tick)`로 틱 스탬프.
- `BattleScreen` 탭: `screenToLogical(tap)` → pos, `inDeployZone(me, pos)`면 `enqueueDeploy(cardId, pos)`.
- `AiCommander`: 시드 RNG로 내 절반 임의 x(`margin..fieldW-margin`)·고정 깊이 y의 pos 생성.

## 5. 이동·타깃 (targeting.dart) — 근접 + 다리 라우팅

### 타깃 획득 (근접)
- 이동 유닛: aggro 반경 내 **2D 최근접 적 유닛**(방향·레인 무관). 없으면 **최근접 적 구조물**(킹+타워, 살아있는 것 중 최근접). 동률 → **id 작은 쪽**(결정적).
- 구조물(타워): 사거리 내 2D 최근접 적(기존 유지).

### 이동 목표 (다리 라우팅 — 코너 컷 금지 [필수])
목표가 있는 쪽 반면을 `targetSide = sign(target.y - riverY)`. 유닛이 **이미 목표 쪽 반면이며 강 띠 밖**이면 "건넘 완료". **3-케이스**:
1. **건넘 완료(목표와 같은 편, 강 띠 밖)**: 목표 직행.
2. **미건넘 + 다리 폭 밖**(`!nearBridgeX(unit.x)`): **최근접 다리 입구**로(`goal = (nearestBridgeX(unit.x), riverY)`) — x를 다리에 정렬.
3. **미건넘 + 다리 폭 안**(건너는 중): **x를 그 다리 폭에 고정**한 채 **y만 `targetSide` 방향으로 전진**(`goal = (해당 다리 center x, targetSide 쪽 y)`). 강 띠를 벗어나 목표 쪽 반면에 닿으면 다음 틱 1번으로 직행.

**강 구간 x 하드 클램프**: 한 스텝 이동 후, `inRiverBand(unit.pos)`이고 건너는 중이면 `unit.pos.x`를 해당 다리 폭 `[min,max]`로 **클램프**한다 → 수치 드리프트로도 강에 못 빠짐. (코너 컷 방지의 안전장치.)

### 교전 (강 건너 공격 불가)
- **같은 편 + 사거리 내**일 때만 `attacking`(정지). 라우팅 중이면 `moving`.
- **WATCH (v1 그대로):** 이 same-side 게이트를 **구조물(타워)에도** 적용한다. 다만 타워가 강 건너 유닛을 못 쏴 **다리 존 압박이 약할 수** 있음 — **수동 플레이에서 타워가 수동적이면** 구조물을 예외 처리(타워는 강 건너 사거리 내 최근접 공격). 다리 커밋은 라우팅으로 자연히 되므로, **떨림(bridge jitter)이 보일 때만** 다리 폭 고정을 강화.

## 5-2. 충돌·분리 (겹침 방지) [추가 필수]

유닛이 한 점에 쌓이지 않게 — CR처럼 서로 못 겹치고 밀린다. **결정적 분리 패스**를 sim에 추가(순수 함수 `collision.dart`로 분리, 테스트 용이). RNG 없음.

- **충돌 반경**(`battle_config`에 신규 상수 — 이번 사이클 명시적 예외): `unitCollisionRadius`(렌더 크기쯤), `towerObstacleRadius`(타워 크기쯤), `separationIterations`(안정화 반복, 예 2).
- **이동 후** `separateEntities(all)` 호출(틱 파이프라인 순서: 타깃·이동 → **분리** → 교전 → 사망).
  - **유닛–유닛**: id 오름차순 쌍. 거리 < 두 반경합이면 밀어 분리. `separationIterations`회 반복.
    - **항상 y축(다리 긴 방향)으로 분리** — y 작은 쪽 ‑y, 큰 쪽 +y. 완전 겹침은 작은 id가 자기 편 쪽 y(me=+y, ai=‑y). (구현 결정: 반경 방향 밀기는 개활지에서 x 드리프트→유닛이 양 다리로 흩어져 중앙 도달 실패. y축 분리는 드리프트 없이 진행 방향 줄 세움. 다리 코리도 일관. **개활지 측면 산개 없음 — 세로 줄. 손맛은 수동 검증.**)
  - **유닛–타워**: 타워는 **안 밀리는 장애물** — 유닛만 `unitR+towerR` 밖으로 밀림. **단, 그 적 타워를 직접 타깃 중인 유닛은 예외**(밀어내기 스킵) — 안 그러면 `unitR+towerR(34) > 공격사거리(22)`라 유닛이 타워를 영영 못 때림. 지나가는(타깃 아님) 유닛은 밀림.
  - **강 코리도 + 경계 클램프**: 분리 후 강 띠 안 유닛은 x를 다리 코리도로 클램프(물 진입 금지, 코너컷 클램프와 일관). pos는 필드 범위로 클램프.
- **배치 점유 무관**: 같은 위치에 deploy해도 다음 틱 분리가 밀어냄(배치 거부 불필요).
- 결과: **다리 병목 + 유닛 비빔**(CR 느낌).

## 6. 최소 가독성 모션 (battle_game.dart — render만)

- **공격 lunge**: `state==attacking`이면 `facing` 방향으로 몇 px 돌출 렌더(절차적). facing은 이동 모듈에서 최근 이동/타깃 방향으로 세팅.
- **피격 flash**: 컨트롤러가 노출하는 **prev/current 스냅샷 hp 비교**로 이번 스텝 피해 입은 엔티티를 한 프레임 흰색 틴트. sim 무변경 — 컨트롤러에 읽기전용 `prevState` getter + `Set<int> damagedThisStep()`(prev.hp>current.hp인 id) 추가.
  - 캐비엇(v1 허용): 프레임당 다중 틱이면 **마지막 틱 피해만** 잡힘 — 가독성 검증엔 충분.
- **필드 그리기 교체**: 3레인 선 → **강 띠 + 다리 2칸**(다리는 강 위에 밝은 사각). 2.5D·스프라이트·idle bob·사망 fade 없음(→ 사이클 E).

## 7. 변경/유지 파일

| 구분 | 파일 |
| --- | --- |
| sim 교체 | `battle_field`·`targeting`·`entity`(lane 제거)·`input`(pos)·`battle_sim`(pos 스폰·스냅샷·분리 호출·교전 same-side)·`battle_state`(snapshot lane 제거)·`ai_commander`(pos)·`sim/human_commander`(pos) |
| sim 신규 | `sim/collision.dart`(`separateEntities` 결정적 분리) · `battle_config`에 충돌 상수 3개 추가(명시적 예외) |
| render | `battle_game`(강·다리·lunge·flash)·`battle_screen`(탭→pos)·`battle_controller`(prevState/damagedThisStep) |
| 유지 | 틱 파이프라인·`battle_runner`·`Commander` 인터페이스·`battle_rng`·`vec2`·`battle_config`·`unit_spec`·`battle_viewport`·`unit_adapter`·`ai_preset`·`battle_hud` |

## 8. 테스트

순수 sim이라 강한 단위 테스트:
- **필드**: `bridgesX`/`nearestBridgeX`/`nearBridgeX`/`bridgeBandFor`/`sameSide`/`inRiverBand`/자유-x 배치존.
- **타깃**: 근접(원거리 적 무시·최근접 선택)·구조물 폴백·id 타이브레이크.
- **다리 라우팅 [필수]**: 반대편 목표를 향해 출발한 유닛이 (a) 다리로 x 정렬, (b) **강 구간 전 틱에서 x∈다리 폭**(끝점만이 아니라 모든 틱 단언), (c) 건넌 뒤 목표 직행. 강 건너 공격 안 함.
- **배치**: 임의 x pos 스폰·구역 밖/ x범위 밖 거부. AI pos 유효(내 절반).
- **충돌·분리**: 겹쳐 배치 두 유닛 → 거리 ≥ 두 반경합 / 타워 밀착 → 타워 반경 밖(타워 불변) / **다리 위 두 유닛 → y축으로 반경 합 이상 분리(Δy>Δx)** / 강 띠 다수 → 코리도 안 / 동일 입력 2회 → 동일(결정성).
- **컨트롤러**: `damagedThisStep`(hp 하락 id 집합), `prevState`.
- **골든/리플레이**: 자유배치 시나리오로 갱신, 동일 입력/시드 → 동일. **순수성 가드** 유지.
- 렌더 lunge/flash: 자동 테스트 어려움 → 수동.
- **수동(시뮬레이터, config 핫리로드)**: 자유 배치·**다리 병목**·근접 교전 손맛 + lunge/flash 가독성. (이 사이클의 목적.) WATCH(§5) 타워 수동성 관찰.

## 9. 범위 밖
풀 2.5D(사이클 E), 효과 ability(사이클 C), 생성아트.
