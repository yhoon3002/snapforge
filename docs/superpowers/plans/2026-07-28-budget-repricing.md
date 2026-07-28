# 명시 4 예산·에너지 재산정 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** kDeckBudgetMax 58→40·energyMax 14→10 + AI 프리셋 재시드(52→40) + 스모크 게이트.

**Architecture:** 상수 2곳+시드 1곳(소스), 기대값 테스트 3곳 갱신 + 신규 스모크·회귀 가드. 경량 트랙(리뷰 1회). 스펙: `2026-07-28-budget-repricing-design.md`.

**Tech Stack:** 순수 Dart(sim)·flutter_test.

## Global Constraints

- 골든 시나리오 궤적 불변(예산 비의존·에너지 캡 미도달 — 스펙 분석) — 전체 그린으로 확증.
- secondsPerEnergy 2.0·kMaxDeckSize 8 불변.
- 완료 게이트: `flutter test` 전체 그린.

### Task 1: 상수·시드·기대값 일괄 (원자적 — 나눠 커밋하면 중간 상태가 레드)

**Files:**
- Modify: `apps/mobile/lib/data/models/game_models.dart:15` (kDeckBudgetMax)
- Modify: `apps/mobile/lib/features/battle/sim/battle_config.dart` (energyMax·주석·TODO 제거)
- Modify: `apps/mobile/lib/features/battle/ai_preset.dart` (명시 id 재시드)
- Modify: `apps/mobile/test/battle/battle_config_test.dart:10`, `apps/mobile/test/deck_logic_test.dart`(상수·초과·경계), `apps/mobile/test/deck/deck_eligibility_test.dart:52`(주석)

**Interfaces:** `aiPresetDeck()` 시그니처 불변(구성만 교체: oc-03·11·02·06·05·08·07·12 = 예산 40).

- [ ] Step 1: 소스 3파일 수정(스펙 수치 그대로), 테스트 기대값 갱신(58→40·14→32·경계 36+4/+5·energyMax 10).
- [ ] Step 2: Run `flutter test test/deck_logic_test.dart test/battle/battle_config_test.dart test/battle/ai_preset_test.dart` → PASS.
- [ ] Step 3: Commit `feat(balance): 명시4 재산정 — budget 58→40·energyMax 14→10·AI 프리셋 40 재시드`

### Task 2: 스모크 + 회귀 가드

**Files:**
- Create: `apps/mobile/test/battle/budget_pacing_smoke_test.dart`
- Modify: `apps/mobile/test/battle/ai_preset_test.dart` (예산·효과 트리오 가드 추가)

- [ ] Step 1: 스모크 작성 — 기본덱(앞8) vs aiPresetDeck, AiCommander 양측, 시드 {11,22,33} 풀매치: 각 매치 `sim.result != null`(타임아웃 내)·비구조 유닛 데미지 교환, 시드 합산 승부 신호(크라운≥1 또는 winner!=draw) ≥ 1.
- [ ] Step 2: ai_preset_test에 `예산 합 == 40 && ≤ kDeckBudgetMax`·효과 트리오 포함 가드.
- [ ] Step 3: Run `flutter test` 전체 → PASS(골든 포함). FAIL 시 원인 규명(특히 스모크 무승부 3연속이면 페이싱 finding으로 보고).
- [ ] Step 4: Commit `test(balance): 명시4 스모크(풀매치 성립)·AI 프리셋 예산 가드`

## Self-Review 결과
- 스펙 커버리지: 산정값 2종=T1, 재시드=T1, 검증 게이트 1·2·3=T2. 갭 없음.
- 타입 일관성: aiPresetDeck 시그니처 불변 — 소비처(HUD·컨트롤러 테스트) 무수정.
