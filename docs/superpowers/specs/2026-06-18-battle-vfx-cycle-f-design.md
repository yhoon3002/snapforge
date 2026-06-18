# 전투 사이클 F — 전투 VFX (공격 가독성) 설계 문서

- 날짜: 2026-06-18
- 대상: `apps/mobile/lib/features/battle/render/` + `battle_controller.dart` + 읽기 계약 `sim/battle_state.dart`(+빌더 `sim/battle_sim.dart`)
- 상태: 승인됨 (§2 과발사 수정 반영 → writing-plans 단계, inline 실행)
- 상위: `docs/battle-phase1-spec.md`. 선행: 사이클 A(시뮬)·B(렌더)·D(이동/충돌)·E(2.5D 비주얼).

## 1. 범위 & 불변

목표: **"누가 누구를 때리는지" 한눈에**. D/E의 약한 lunge/flash를 명확한 투사체·타격 모션·임팩트·데미지 숫자로 강화. 순수 render(게임플레이 무변경).

### 불변 (E와 동일) + 유일한 예외 1
- sim 결정성·tick 로직·`Commander`·전투 수치 **무변경**. 모든 VFX는 **렌더 전용 상태**(E의 `_ghosts`/`_elapsed`처럼 `battle_game` 거주, sim 절대 미접촉).
- **유일한 예외(사용자 승인):** `EntitySnapshot`에 **읽기전용 2필드 추가** — `int? targetId`, `int attackCooldownTicks`. 둘 다 sim이 이미 계산·유지하는 값([battle_sim.dart:122](../../apps/mobile/lib/features/battle/sim/battle_sim.dart#L122), `e.attackCooldownTicks`)을 **읽기 계약에만 노출**. tick의 어떤 결정에도 분기하지 않음 → 결정성·sim 동작·골든 덤프(`debugAsciiField`는 두 필드 미포함) **전부 불변**. `targetId`는 nullable, `attackCooldownTicks`는 기본값 부여로 기존 생성처 무파손.
- Cycle C(효과 ability=게임플레이), 카드별 생성아트, 화면 셰이크/사운드는 **범위 밖**.

## 2. 신호 (읽기전용, sim 무변경) — ★ 과발사 수정 포함

- `EntitySnapshot`: 기존 `state`('attacking')·`facing`·`pos`·`hp`·`maxHp`·`isStructure` + **신규 `targetId`·`attackCooldownTicks`**.
- 컨트롤러 파생(둘 다 **순수 자유함수**로 추출 → 직접 단위테스트, 컨트롤러는 `_prev`/`_current`로 위임. `damagedThisStep`/`interpolateEntities` 패턴과 동형):
  - **`attacksThisStep(prev, current) → List<AttackEvent{attackerId, targetId}>`** — **실제 발사만**.
    - 발사 판정: 공격자의 쿨다운이 **이번 틱 리셋(점프 up)** = `current.attackCooldownTicks > prev.attackCooldownTicks`. sim에서 쿨다운은 발사 시에만 `attackIntervalTicks`로 증가하고 그 외엔 감소/정지하므로([battle_sim.dart:150-155](../../apps/mobile/lib/features/battle/sim/battle_sim.dart#L150-L155)), 증가 = 발사. `prev`에 없는(이번 틱 스폰) 엔티티는 발사 아님으로 처리(스폰 틱 즉시 발사 불가, 보수적).
    - 짝: 발사한 공격자의 **현재 `targetId`**(null/사망 타깃 제외).
    - **과발사 해결:** 포커스 파이어(타워+근접이 한 유닛 집중)에서도 victim의 합산 피해율이 아니라 **각 공격자의 실제 발사(쿨다운 리셋)** 에만 동기 → 타워는 자기 인터벌(≈1/s)대로만 투사체/strike 발동.
  - **`damageAmountsThisStep(prev, current) → Map<int victimId, double delta>`** — `prev.hp − current.hp > 0`인 victim의 피해량(렌더는 반올림 `-X`). HP바 동기용.
- `removedThisStep`/`damagedThisStep`와 같은 **다중틱 프레임 한계**(컨트롤러가 마지막 두 스냅샷만 보유 → 한 프레임 5틱 중 이전 서브틱 발사는 누락). 프레임은 보통 1틱이라 실제 빈도 낮음 — v1 수용.

## 3. VFX (전부 렌더 전용, `battle_game`)

- **투사체(F2, 최대 가독성):** `attacksThisStep` 쌍 중 **`isStructure`(타워/킹)** 공격자 → 머즐에서 타깃으로 ~120–180ms 비행하는 렌더 투사체 스폰. 도착 시 **임팩트 스파크**. 유닛(근접)은 투사체 없음. 비행은 렌더 타이머(sim 즉시 데미지와 분리).
- **근접 타격 모션(F3):** 현재 `facing*4` 약한 lunge **폐기** → `attacksThisStep`의 **유닛** 공격자에 **windup→strike→recoil** 1회 모션(앤티시페이션 이징: 살짝 뒤로 → 앞으로 잽 → 복귀, 렌더 타이머, `scaleAt` 깊이 반영). 타격 시 **임팩트 스파크**(F2 헬퍼 재사용).
- **임팩트 스파크:** 피격 지점에 짧게 확장·페이드(렌더 파티클). 원거리=투사체 도착 시, 근접=타격 시.
- **데미지 숫자(F4):** `damageAmountsThisStep`로 victim 위치에 `-X` 떠오르며 페이드. **HP바와 동기(피격 즉시 팝)** = sim 진실. 혼전 어수선 시 짧은 윈도 병합/소수점 정리는 튜닝 여지.
- **유지:** D/E의 피격 flash(흰 틴트, `damagedThisStep`)·깊이정렬·빌보드·그림자·idle bob·사망 fade 전부 보존.

## 4. 타이밍 일관성 (명시적 결정)

- HP바: 스냅샷 구동, **즉시**(sim 진실, 불가피).
- 데미지 숫자: 피격 **즉시 팝**(HP바 동기).
- 투사체: 발사 틱 스폰 → 렌더 비행 → **도착 시 스파크**(장식). **노트(승인):** 원거리는 숫자(발사 틱)가 볼트 도착(~150ms)보다 **앞섬** — 일단 그대로, 플레이에서 어색하면 원거리 숫자만 도착 시점으로 이동(투사체 속도로도 조절). 근접은 트레일 없음.

## 5. 테스트

- **F1 (TDD, 순수 + 결정성 가드):**
  - `targetId` 스냅샷 채워짐: 유닛이 타워를 타깃하면 `snapshot.targetId == tower.id`.
  - **`attacksThisStep` 과발사 수정 단언(필수):** 손으로 만든 prev/current로 — 두 공격자(A·B)가 같은 victim을 `targetId`로 가리키되 **A만 쿨다운 점프(0→interval), B는 감소(15→14)** → 결과는 `(A→victim)` **하나만**(B 제외). 발사 안 한 쪽 미포함 확정.
  - `damageAmountsThisStep`: prev−current hp delta 정확.
  - **결정성 가드:** 기존 골든·리플레이·순수성(sim/ no-flutter) 전부 통과(새 두 필드는 pure 데이터, 어떤 결정에도 미분기).
- **F2–F4 (시각):** 수동 `flutter run` + `battle_screen` 빌드 스모크.

## 6. 변경/유지 파일

| 구분 | 파일 |
| --- | --- |
| sim(읽기 계약 +2필드) | `sim/battle_state.dart`(`EntitySnapshot.targetId`·`attackCooldownTicks`), `sim/battle_sim.dart`(스냅샷 빌더에 `targetId: e.targetId`·`attackCooldownTicks: e.attackCooldownTicks`) |
| 컨트롤러(읽기 파생, 순수 함수 + 위임) | `battle_controller.dart`(`AttackEvent`, 자유함수 `attacksThisStep`/`damageAmountsThisStep` + 컨트롤러 위임 메서드) |
| render(전부 렌더 전용) | `render/battle_game.dart`(투사체·임팩트 스파크·근접 windup→strike→recoil·데미지 숫자) |
| 유지 | 그 외 sim 전체·결정성·`Commander`·HUD·`battle_viewport`·어댑터·`ai_preset`·config |

## 7. 분해 & 실행 순서 (inline — 시각 튜닝 반복)

- **F1 — 신호 seam** (`targetId`·`attackCooldownTicks` 노출 + 컨트롤러 `attacksThisStep`/`damageAmountsThisStep`, **TDD** + 결정성 가드). **먼저 끝내 계약·과발사 수정 확정.**
- **F2 — 날아가는 투사체 + 임팩트 스파크**(구조물). 수동 튠.
- **F3 — 근접 windup→strike→recoil**(lunge 대체) + 근접 스파크. 수동 튠.
- **F4 — 데미지 숫자(-X)**. 수동 튠.
- **F5 — 전체 검증 + 수동 플레이 + CLAUDE.md.**

## 8. 범위 밖
Cycle C(효과 ability=게임플레이), 카드별 생성아트, 화면 셰이크/사운드/줌·파티클 시스템 일반화.
