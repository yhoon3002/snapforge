# 전투 사이클 C — 효과 ability 시스템 설계 문서

- 날짜: 2026-06-18
- 대상: `apps/mobile/lib/features/battle/sim/`(효과 코어) + `battle_controller.dart`(렌더 신호) + `render/`(VFX) + thin wiring(adapter/mock)
- 상태: 승인됨 (writing-plans 단계, inline+TDD 실행)
- 상위: `docs/battle-phase1-spec.md`. 선행: A(시뮬)·B(렌더)·D(이동)·E(2.5D)·F(VFX).

## 1. 범위 & 불변

ability **시스템 + 대표 효과 3개**(20개 X). 효과는 **순수 결정적 sim 로직** — RNG 불필요(고정 반경·선형 `special` 스케일·**모든 페이즈 id순**). **purity guard·replay·golden 유지**(골든은 자체 `effect=none` 덱이라 무영향). 효과는 **자동 발동**(자율 유닛, 액티브 어빌리티 아님). TDD(트리거 조건·결정성). 촬영→카드 파이프라인 제외.

## 2. 효과 3개 (서로 다른 트리거 타입 — 시스템이 특정 효과에 하드코딩되지 않게)

| 효과 | 트리거 | 동작 | 세기(특수 스탯 스케일) | 대상 |
|---|---|---|---|---|
| **explode** | on-death | 사망 시 `explodeRadius` 내 **적 진영만** AoE(friendly fire 없음). **typed**(elementMultiplier, 공격 일관). **단일 패스(연쇄 없음).** | `special × explodeDamageK × 상성배수` | 적 유닛+구조물(구조물 파괴 시 크라운↑) |
| **healAura** | periodic | 매 틱 `auraRadius` 내 아군 hp 회복(maxHp clamp). 소스 생존 시. | `special × healPerSecK / tickRate`/틱 | 아군 **유닛**(자신 포함, **구조물 제외**) |
| **shield** | on-deploy | 배치 시 `shieldRadius` 내 대상에 흡수 실드 부여. **stack(가산)**, 재생 없음. | `special × shieldK` | 자신+아군 **유닛**(**구조물 제외**) |

- **특수 스탯 스케일 포함**: 세 효과 모두 `special`(0~100 예산 축)에 **선형** 비례 + config 상수. special↑ ⇒ 공/체/속↓(트레이드오프). 상수(`explodeRadius`·`explodeDamageK`·`auraRadius`·`healPerSecK`·`shieldRadius`·`shieldK`)는 **`battle_config`**(사용자 핫리로드 튜닝). 시작값 예: explodeRadius=45·explodeDamageK=1.2, auraRadius=60·healPerSecK=0.6, shieldRadius=55·shieldK=2.0.

## 3. 결정성 보장 (★ 필수)

- **explode 연쇄 없음**: death-trigger 진입 시 **`victims = entities.where(hp<=0 && effect==explode).toList()`** 로 **먼저 동결**(이번 틱 전투사망 ∧ 폭발 보유). 그 후 `victims`만 순회하며 AoE. AoE(`applyDamage`)가 다른 폭발 유닛을 죽여도 그 유닛은 `victims`에 없으니 **이번 컷에 안 터짐**. **변이 중 컬렉션 순회 금지**(동결 사본 순회, AoE는 hp만 변경). 연쇄는 추후 fast-follow.
- **중첩 교환법칙(같은 틱·같은 대상)**:
  - **heal = 가산 + maxHp clamp** → 교환법칙 OK(여러 소스 합산 후/각 적용 후 clamp 동일 결과). id순 처리.
  - **shield = stack(`shieldHp += amount`)** → 가산이라 순서 무관. **refresh(덮어쓰기) 금지**(순서 의존). id순 처리.
- 모든 효과 페이즈는 **id 오름차순** 정렬 순회(기존 `_stepEntities` 패턴).

## 4. 아키텍처 — 트리거 훅 모듈 (`sim/effects.dart`, 순수)

효과를 **트리거 타입**으로 조직(특정 효과 하드코딩 X). 각 함수 내부 `EffectId` switch:
- `applyPeriodicEffects(List<Entity> ordered)` — 매 틱(healAura).
- `resolveDeaths(List<Entity> entities) → CrownDelta{me, ai}` — 사망 트리거(explode). **§3 동결** 후 단일 패스. explode가 구조물 파괴 시 크라운 델타 반환(battle_sim이 `_meCrowns/_aiCrowns`에 가산).
- `applyDeployEffect(Entity deployed, List<Entity> entities)` — 배치 시(shield).
- `applyDamage(Entity defender, double amount) → bool died` — **공유 헬퍼**: `shieldHp` 먼저 흡수(`absorbed = min(amount, shieldHp)`) → 잔여를 hp. `combat.applyAttack`과 explode AoE **둘 다 사용**(일관 + 실드 보편 적용).

`_stepEntities`는 훅만 호출(sim 비대 방지). 효과 추가 = 해당 트리거 함수에 case 추가.

## 5. tick 파이프라인 해소 지점 (`_stepEntities`)

```
1) 타깃+이동            (기존)
1.5) 분리               (기존)
2) periodic [신규]      ← applyPeriodicEffects (aura, 전투 전 top-up)
3) 교전/공격            (기존; applyAttack이 applyDamage로 shield 흡수)
4) death-trigger [신규] ← resolveDeaths (explode, §3 동결·단일패스) → 크라운 가산
5) 사망 제거            (기존 removeWhere hp<=0)
```
on-deploy(shield)는 `_deployFor`에서 엔티티 추가 직후 `applyDeployEffect`.

## 6. 새 sim 상태 + 렌더 신호 (F 선례 — 읽기전용 출력만)

- **Entity(가변, 신규):** `double shieldHp = 0`.
- **EntitySnapshot(읽기전용 +2):** `double shieldHp`, `EffectId effect`. sim 이미 계산값 → **결정성·골든 무영향**(F의 `targetId`·`attackCooldownTicks` 동형, debugAsciiField 미포함).
- **컨트롤러 파생(순수, F 동형):** `healAmountsBetween(prev, current)` = hp **증가**분 `{id: gain}`(current.hp > prev.hp) → 회복 "+X". (explode 버스트는 기존 **`removedThisStep` + 스냅샷 `effect==explode`** 로 렌더가 파생 — 새 함수 불필요. shield 버블은 `shieldHp` 매 프레임 읽기.)
- **EffectId 위치 이동:** `unit_spec.dart` → **`data/models/effect_id.dart`(순수, no flutter)**. `game_models`가 re-export(CardElement 선례), `unit_spec`도 import+re-export → `entity.dart` 등 기존 `EffectId` 참조 무수정. 값: **`none, explode, healAura, shield`**.

## 7. 렌더 VFX (Cycle F 프레임워크 재사용, 전부 렌더 전용)

- **explode** → `_Burst`(큰 확장 링/플래시; `removedThisStep`∩`effect==explode`로 직전 pos에 스폰, **F `_lastVfxTick` 틱 게이트**).
- **heal** → 초록 "+X"(F `_DamageNumber` 일반화: 색·부호 필드; `healAmountsBetween`, **틱 게이트**) + (선택) aura 소스 글로우 링(`effect==healAura` 상태 구동).
- **shield** → `shieldHp>0` 유닛에 버블 오버레이(`_drawShields`, 상태 구동 매 프레임).
- 기존 VFX(투사체·strike·스파크·데미지 숫자)·2.5D·bob/fade 보존.

## 8. 효과를 play에 연결 (thin wiring)

`OwnedCard.effect`(default none) 추가 + `unit_adapter`가 `c.effect`→`UnitSpec.effect` 매핑 + `mockCollection` 일부 카드에 효과 배정(폭탄류→explode, 힐러류→healAura, 방패류→shield). `ai_preset`(뒤 8장)·플레이어 덱(앞 8장) 양쪽에 효과 등장.

## 9. 테스트 (TDD)

- **effects(순수, `effects_test.dart`):**
  - shield: `applyDeployEffect`가 자신+반경 내 아군 **유닛**에 `shieldHp` 부여(적·반경 밖·**구조물** 제외), **stack(2회 부여=합)**.
  - `applyDamage`: 실드 우선 흡수(부분 흡수·overkill·실드 0).
  - heal: `applyPeriodicEffects`가 반경 내 아군 **유닛**(자신 포함) hp 회복·maxHp clamp(적·**구조물** 제외), **교환법칙**(2소스 순서 무관 동일).
  - **explode 연쇄 없음(핵심)**: 폭발 A가 전투사망 → A의 AoE가 폭발 B를 죽임. **B의 반경 안·A의 반경 밖**에 둔 C가 **무손상**(B가 안 터짐) 단언. + 구조물 파괴 시 크라운 델타. + **typed**(elementMultiplier 적용) 단언.
- **컨트롤러:** `healAmountsBetween`(hp 증가분, F damageAmountsBetween 동형).
- **스냅샷:** `shieldHp`·`effect` 노출 채워짐(실드 배치/폭탄 유닛).
- **결정성 가드:** 골든·리플레이·**순수성(`sim/`·`effects.dart` no flutter import)** 전부 통과.
- VFX 시각은 수동(`flutter run`) + `battle_screen` 스모크.

## 10. 변경/유지 파일

| 구분 | 파일 |
| --- | --- |
| 효과 코어(신규/수정) | `sim/effects.dart`(신규), `data/models/effect_id.dart`(이동), `sim/unit_spec.dart`(re-export), `sim/entity.dart`(shieldHp), `sim/combat.dart`(applyDamage 사용), `sim/battle_sim.dart`(periodic·death-trigger 페이즈·on-deploy 훅·스냅샷 2필드), `sim/battle_state.dart`(EntitySnapshot +2), `sim/battle_config.dart`(효과 상수) |
| 렌더 신호/VFX | `battle_controller.dart`(healAmountsBetween), `render/battle_game.dart`(burst·heal숫자·shield버블·aura글로우) |
| wiring | `data/models/game_models.dart`(OwnedCard.effect+re-export), `features/battle/unit_adapter.dart`(effect 매핑), `data/mock/mock_data.dart`(효과 배정) |
| 유지 | targeting·collision·battle_field·runner·commander·HUD·viewport·ai_preset·deck 계열 |

## 11. 분해 (inline+TDD, sim 코어 먼저)

- **C1** EffectId 이동(+re-export) + `Entity.shieldHp` + `EntitySnapshot` 2필드 + `applyDamage` 헬퍼 + 빈 `effects.dart` 훅 스텁. 컴파일 + 결정성 가드.
- **C2** shield (on-deploy + combat 흡수) — TDD.
- **C3** healAura (periodic phase) — TDD.
- **C4** explode (death phase, §3 동결·단일패스·크라운) — TDD.
- **C5** wiring (OwnedCard.effect + adapter + mock 배정) + `healAmountsBetween`.
- **C6** 렌더 VFX (burst·heal숫자·shield버블·aura글로우, 틱 게이트).
- **C7** 전체 검증 + 수동 + CLAUDE.md.

## 12. 범위 밖
효과 4개째~20개(봉인/가속/복사/충전/반사/간파…), **폭발 연쇄**(fast-follow), 액티브 어빌리티, 특수→레어도 경제, 촬영→카드.
