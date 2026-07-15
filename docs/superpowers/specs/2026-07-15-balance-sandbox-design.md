# 밸런스 샌드박스 모드 — 설계 (Wave 2 밸런스 도구)

## 개요
밸런스 관찰용 전투 모드: **① 내 엘릭서 무한 · ② 상대 타워 튼튼(안 깨짐) · ③ 상대도 유닛 소환**. 홈 전투시작에서 디버그 토글로 진입. **핵심: sim 로직은 조건부 우회만 — 오버라이드 전부 기본 OFF → 골든/기존 테스트 byte-identical by construction.**

**Phase 1 확정(조사됨):** ③ 상대 소환은 **이미 라이브·결정적**(`AiCommander` 매 틱, 쿨다운 30틱, 덱 순환, `BattleRng(seed+1)`) = **신규 작업 0.** 실작업 = ①②(오버라이드 2) + 종료/토글/배지/나가기 배선.

**규모:** `sim/sandbox_config.dart`(신규 pure) + `battle_sim`(우회 3지점) + `battle_field.towersFor`(seam) + `battle_controller`·`battle_screen`(스레딩·배지·나가기) + `home_screen`(토글). 이동/충돌/생성/백엔드 무관.

## 확정 결정 (축 A–D)
| 축 | 결정 |
|----|------|
| A 토글 | 홈 전투시작 옆 **"샌드박스" 디버그 토글**(명시 라벨·실수 방지) → `BattleScreen(sandbox:)` → Controller → Sim 스레딩. **전투 화면에 모드 배지**("샌드박스") — 밸런스 관찰 오염 방지. |
| B 오버라이드 | `SandboxConfig`(불변, 기본 전부 OFF): `infiniteEnergy`·`towerHpMultiplier(1.0)`·`unlimitedTime`. |
| C AI 소환 | **기존 재사용, 신규 0.** `aiDeployIntervalTicks` 노브는 v2(기본값 유지). |
| D 게이트 | 기본 OFF → sim 동작 불변 = **byte-identical**. sandbox=on은 신규 테스트. |

## 데이터 모델 — `SandboxConfig` (신규 `sim/sandbox_config.dart`, pure)
```dart
class SandboxConfig {
  final bool infiniteEnergy;      // 예산 체크 우회(코스트 차감/표시 UI 유지, 바닥서 안 막힘)
  final double towerHpMultiplier; // 타워 maxHp 배수(기본 1.0, 샌드박스 예: 10)
  final bool unlimitedTime;       // 타임아웃 종료 스킵(관찰용 안 끝남; 킹 파괴는 여전히 종료)
  const SandboxConfig({this.infiniteEnergy = false,
      this.towerHpMultiplier = 1.0, this.unlimitedTime = false});
}
```
스레딩: `BattleScreen({..., SandboxConfig sandbox = const SandboxConfig()})` → `BattleController(..., sandbox)` → `BattleSim(..., sandbox)`. **기본 = 전부 OFF = 현행.**

## 오버라이드 지점 (sim 조건부 우회)
- **① 무한 엘릭서** — `battle_sim.dart:105` 예산 게이트를 우회: `if (!sandbox.infiniteEnergy && getEnergy() < spec.cost) return;`. **코스트 차감(:112)·리젠(:65-70)·HUD 표시 무변경** — 유저 요구대로 "숫자·차감은 보이되 바닥서 안 막힘"(에너지 낮아도 배치 가능). 음수 방지 위해 setEnergy는 0 클램프(HUD 정합; 없으면 추가).
- **② 튼튼 타워** — `battle_field.towersFor(Owner o, {double towerHpMultiplier = 1.0})` seam: `TowerSpec(hp: BattleConfig.kingHp * mult, …)`. `BattleSim` ctor가 `towersFor(o, towerHpMultiplier: sandbox.towerHpMultiplier)` 전달. 기본 1.0 = 현행.
- **① 종료(unlimitedTime)** — `battle_sim.dart:200` 타임아웃 종료를 게이트: `if (!sandbox.unlimitedTime && _tick >= matchDurationTicks) {…}`. **킹 파괴 종료(:181-197)는 무변경**(튼튼타워라도 킹 깨지면 정상 종료).

## ⭐ 명시 항목 1 — 종료 조건 × 튼튼타워 (기존 로직 무충돌)
- 현 종료: **킹 파괴**(:181-197) OR **타임아웃 180s→크라운**(:200-208). towerHp ×10이면 킹(6000)이 안 죽어 **타임아웃으로 끝남** → `unlimitedTime`이 그걸 스킵 = 관찰용 무한.
- **⚠️ 나가기 갭(반드시 처리):** 현재 **유일한 이탈은 `_ResultOverlay`의 "홈으로"**([battle_screen.dart:94-114]), 이는 **battle 종료 시에만 표시.** `unlimitedTime`이면 종료 안 돼 오버레이가 안 뜸 → **나갈 방법이 없음.** → **샌드박스 모드에 수동 나가기 어포던스 추가**(예: 상단 좌측 "나가기" 버튼, sandbox일 때 표시 → `Navigator.pop()`). 킹 파괴 종료 시엔 기존 오버레이(홈으로) 그대로. 비-샌드박스 경로 무변경.
- 종료 로직 충돌 0: `unlimitedTime`은 타임아웃 게이트만 스킵, 킹-파괴·result·phase 로직 무변경.

## ⭐ 명시 항목 2 — 밸런스 데이터 오염 방지 (원칙)
- **샌드박스 판은 통계/승률/기록 대상이 아니다.** 현재 데이터 수집 로직 없음(해당 없음) — **forward 원칙만 spec에 명기**: 나중에 판정 스큐/승률/리플레이 기록을 붙일 때 **`sandbox` 여부로 게이트**(sandbox 판 제외). `SandboxConfig`가 그 신호원.

## 핵심 원칙 (회귀 방지)
- **⭐ 골든 byte-identical by construction.** 모든 오버라이드 = `if (sandbox.X)` 게이트, 기본값(infiniteEnergy=false·towerHpMultiplier=1.0·unlimitedTime=false)에서 **sim 동작 완전 무변경.** 기존 `test/battle/*`·골든 **무수정 그린.**
- **프로덕션 격리.** 샌드박스 = 디버그 어포던스(명시 라벨·기본 OFF)·전투 배지·수동 나가기. 실수로 안 켜지고, 켜지면 화면이 알림.
- **결정성.** 샌드박스도 동일 시드 sim(AI 이미 결정적). 오버라이드는 순수 조건 — RNG 0, 골든 결정성 불변.

## 테스트 전략
- **기본 OFF byte-identical(D)**: `SandboxConfig()` 기본으로 `BattleSim` 구동 → 기존 `test/battle/*`·`battle_golden_test` 무수정 그린(오버라이드 default=현행 증명).
- **sandbox=on 신규(sim 순수 테스트)**:
  - infiniteEnergy: energy < cost인데 `_deployFor`가 배치 성공(게이트 우회) + off면 배치 거부(회귀).
  - towerHpMultiplier: `BattleSim(sandbox: mult=10)`의 타워 `maxHp == base*10` / 기본 1.0이면 base.
  - unlimitedTime: `_tick >= matchDurationTicks` 넘어도 result==null(안 끝남) / off면 타임아웃 종료. **킹 파괴는 unlimitedTime에서도 종료**(별도 단언).
- **UI 스모크**: 홈 토글 렌더·BattleScreen sandbox 배지·나가기 버튼 pop(위젯 스모크, sandbox일 때만 노출).
- **회귀**: `flutter test test/battle/` 전부 + `flutter analyze`.

## 비목표 (v2/백로그)
- 유저 카드로 상대 덱 구성(현재 ai_preset 고정). `aiDeployIntervalTicks` 노브. 통계 게이트 실구현(수집 로직 생기면).
- 샌드박스 상태 영속화·프리셋. Wave 3/4.
