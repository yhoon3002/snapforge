# 전투 사거리 확장 v1 (근접/원거리) — 설계

## 개요
카드에 **병종(attackType: 근접/원거리)** 축을 추가한다. Claude가 촬영 인식 때 물체 의미로 병종을 판정하고 canonical_item에 캐시한다. 원거리 유닛은 **sim range만 길고 즉발**(투사체 없음·결정성 자명)이며, **렌더에서 날아가는 코스메틱 투사체(구조물 것 재사용) + lunge 잽 없음**으로 근접과 시각 구분된다. 밸런스 페널티·병종별 attack 포즈는 v1 비목표(수치 조정·fast-follow).

**설계 원칙:** 기존 카드/골든/결정성 **불변**. 병종은 순수 가산 축 — 없으면 근접(기존 동작).

## 확정된 결정 (브레인스토밍 축 A–F)
- **A. 종류:** 2종(근접/원거리). 중거리(3종)는 v2 백로그.
- **B. 병종 판정:** Claude 인식 판정(element/effect처럼). 스탯 규칙·랜덤 배제(게임 정체성=물체 의미 기반).
- **C. 투사체 수준:** 즉발 + 코스메틱 투사체(sim은 range만 병종별). 진짜 투사체(이동·빗나감·차단)는 v2.
- **D. 결정성:** 자동 보존(공격 메커닉 무변경, range만 병종의 결정적 함수).
- **E. 공격 모션:** 모션/VFX만(근접 lunge / 원거리 투사체+no-lunge). 병종별 attack 포즈 스프라이트는 fast-follow.
- **F. 밸런스:** v1 페널티 없음. 원거리 range 중간값(~55)만. OP 판명 시 `battle_config` HP/데미지 배수 한 줄(kDeckBudgetMax 선례).

## 검증된 sim 사실 (plan 전 코드 확인)
1. **이동 멈춤 = `unit.range` 참조** ([targeting.dart:63](../../../apps/mobile/lib/features/battle/sim/targeting.dart)): `if (sameSide && distanceTo(target) <= unit.range) { state=attacking; return; }`. 공격 게이트([battle_sim.dart:153](../../../apps/mobile/lib/features/battle/sim/battle_sim.dart))도 `e.range`. **같은 소스** → range 병종화만으로 원거리가 55에서 멈춰-쏨(공짜 카이팅, 별도 상수 불필요).
2. **강 건너 사격**: sameSide 체크가 이동멈춤(:62-63)·공격게이트(:154) **양쪽**. 유지 → 원거리도 강 건너 못 쏨, 다리 우회. v1 변경 0.
3. **투사체 분기 = `isStructure`** ([battle_game.dart:120-134](../../../apps/mobile/lib/features/battle/render/battle_game.dart)): 구조물=투사체 / 유닛=strike 잽. 여기에 `|| ranged` 추가.
4. **직렬화 패턴**: OwnedCard toJson/fromJson은 enum을 `.name`으로 저장 + `_enumByName(values, j[key], fallback)`로 로드(키 없으면 fallback). attackType도 동형.

## 데이터 모델 — `AttackType`
신규 enum `AttackType { melee, ranged }` — 순수(CardElement/EffectId 동형).
- Dart: `apps/mobile/lib/data/models/attack_type.dart`(flutter 무관), `game_models.dart` re-export.
- Python: `apps/backend/app/models/enums.py`.

흐름:
| 계층 | 추가 | 기본/비고 |
|---|---|---|
| `OwnedCard` | `attackType` | **기본 `melee`**. copyWith·toJson(`attackType.name`)·fromJson(`_enumByName(..., melee)`) |
| `UnitSpec` | `attackType` | 기본 melee. `unit_adapter`가 `c.attackType` 매핑 |
| `Entity.range` | 병종 파생 | `melee→unitAttackRange(22)`, `ranged→rangedAttackRange(신규~55)` |
| `EntitySnapshot` | `attackType`(읽기전용) | 렌더 투사체 게이트. **sim 동작·결정성 무변경** |
| `CardPayload`(schemas/card.py) | `attackType` | recognize/generate 응답에 실려 클라로 |
| `canonical_item` | `attack_type`(컬럼) | 캐시. NULL≡melee |

## 레이어 1 — 마이그레이션 (Alembic 세 번째 실전)
- `canonical_item.attack_type` 컬럼: **평문 str(`'melee'|'ranged'`), nullable, NULL≡melee** — walk_status 선례 동형(신규 DB enum 없음·drift 클린·후방호환 자명). 메모리 `[[backend-migrations-state]]` 방침(enum 억지 정렬X) 정합.
- `app/models/canonical_item.py`에 컬럼 + 상수(`ATTACK_MELEE/ATTACK_RANGED`) 모듈스코프.
- autogenerate → **리뷰**(nullable·server_default 없음·enum 아님) → upgrade. drift·enum-label 가드 그린. down_revision = walk 마이그(8eb830d3caad).

## 레이어 2 — 백엔드 (인식 판정 + 캐시)
- `integrations/claude_card`: `_PROMPT` JSON 스펙에 `"attackType": "melee|ranged"` 추가 + 가이드 **"기본 근접(melee). 명백히 발사/투척/분사/빔과 연관된 물체만 원거리(ranged). 크리처로 해석하되 원거리 남발 금지."** `FALLBACK_DRAFT`에 `"attackType": "melee"`.
- `services/card_normalize`: `attackType`을 그대로 통과 + **이상값/누락→melee 정규화**. **스탯 예산 불변**(병종은 stat 무관). 순수.
- `services/canonical_repo`: `card_to_values`가 attack_type 저장, `item_to_card`(또는 응답 매핑)가 반환. **NULL→melee**.
- `schemas/card.py CardPayload`: `attackType: str = "melee"`.
- HIT = 저장된 병종. **구 캐시 행(attack_type NULL) → melee, 재생성 불필요.**

## 레이어 3 — 클라 (모델 전파 + 영속화 가산)
- `game_models.dart`: OwnedCard.attackType(기본 melee) + copyWith + toJson(`attackType.name`) + fromJson(`_enumByName(AttackType.values, j['attackType'], AttackType.melee)`). **가산 → `kCollectionSchemaVersion` 유지(=1).**
- `card_gen_service.dart`(보호파일 — 터널 URL 라인 무접촉): `ownedCardFromResponse`가 응답 `attackType` 파싱(기본 melee). RecognitionResult 전파.
- LocalCollectionRepository: attackType은 JSON 메타로 저장됨(추가 파일 없음). idle/walk 경로 무변경.

## 레이어 4 — sim (range 병종화 + 골든 증명)
- `battle_config`: `rangedAttackRange = 55` 추가(핫리로드. 참고: unit22/aggro80/tower80~90/collision~20).
- `Entity` 생성: `range: spec.attackType == AttackType.ranged ? BattleConfig.rangedAttackRange : BattleConfig.unitAttackRange`. **이 한 곳만.**
- `UnitSpec.attackType` + `unit_adapter` 매핑 + `EntitySnapshot.attackType` 노출.
- **나머지 sim 전부 무변경**(타깃팅·stepToward·즉발·쿨다운·분리·sameSide).
- **결정성(D):** 공격 메커닉 바이트-동일, range만 카드의 결정적 함수 → 같은 덱+시드→같은 결과. RNG 0.
- **⭐ 골든 불변 증명(축 2점):** 골든 replay의 mock/ai_preset 카드는 **전부 근접 유지**(기본값) → range 22 → 덤프 **byte-identical**. 이를 T에서 **명시적으로 증명**(기존 골든 파일 무수정 통과 = field-B "96/96 진짜 통과" 방식). 원거리 검증은 **별도 신규 sim 테스트**(명시적 ranged UnitSpec으로 "55에서 멈춰 공격·22 유닛보다 먼저 교전")로, 기존 골든 안 건드림. ai_preset도 근접 유지(0-churn) — 원거리 체감은 플레이어 캡처 카드/기기.

## 레이어 5 — 렌더 (원거리 no-lunge + 투사체 재사용)
- 공격 VFX 분기([battle_game.dart:120-134](../../../apps/mobile/lib/features/battle/render/battle_game.dart)): `if (atk.isStructure || atk.attackType == AttackType.ranged) { _Projectile } else { _Strike 잽 + 스파크 }`.
- → 원거리 유닛 = 투사체(구조물 것 재사용·색=원소색) + **strike 잽 미트리거(lunge 없음)**. 근접 = 기존 그대로.
- `EntitySnapshot.attackType` 읽어 게이트. 스프라이트는 idle/walk 그대로(attack 포즈 v1 없음). **field-B/walk 렌더 경로 무변경**(근접 카드 불변).

## 후방호환 기본값 사슬 (3층 "없으면 근접" 일관)
1. 구 canonical 행: `attack_type` NULL → melee(백엔드 read + card_normalize).
2. 구 로컬 JSON: `attackType` 키 없음 → fromJson `_enumByName(..., melee)`. **가산 → schemaVersion 유지.**
3. API 응답 누락: `ownedCardFromResponse`/CardPayload 기본 melee.

## 테스트 전략
- **백엔드**: card_normalize attackType 통과·이상값→melee·예산 불변 / claude_card parse_draft attackType·FALLBACK melee / canonical_repo 저장·로드·NULL→melee / 마이그 drift+컬럼.
- **클라**: AttackType enum / OwnedCard 기본 melee·toJson·fromJson(키 없음→melee)·copyWith / unit_adapter 매핑 / ownedCardFromResponse 기본 melee.
- **sim**: Entity range 파생(melee22/ranged55) / **기존 골든 byte-identical 증명**(preset 근접) / 신규 ranged 테스트(55 멈춤·교전 거리) / 결정성·attacksBetween 불변.
- **렌더**: 투사체 분기(ranged→투사체+no-strike / melee 불변) / EntitySnapshot.attackType 노출.

## 레이어 게이트 & 진행
마이그 → 백엔드 → 클라 → sim → 렌더. 각 레이어 완료 시 이전 레이어 그린. **subagent-driven, T당 spec+quality 2리뷰.** 브랜치 `feat/combat-ranges`(main 기준).
스테이징: 명시적 파일만(`git add -A` 금지). `card_gen_service.dart` 터널 URL 라인 미커밋 유지([[explicit-staging-rule]]).

## 비목표 (v1 제외 · 백로그)
중거리(3종) · 진짜 투사체 sim(빗나감/차단) · 병종별 attack 포즈 스프라이트 · 명시 밸런스 페널티 · AI preset 원거리 카드 · 강 건너 사격.

## 튜닝/미해결 (플레이하며)
- `rangedAttackRange` 값(55 시작) · 원거리 OP 시 HP/데미지 배수 · Claude 병종 판정 분포(스큐 관찰).
