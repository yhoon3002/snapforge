# 다리 교전 갭 + 근접→원거리 밀림 수정 — 설계 (이동/교전 sim)

## 개요
플레이 피드백 sim 버그 2건(Wave 1). 둘 다 이동/교전 sim이라 **한 브랜치 `fix/bridge-and-separation`**. sim 동작이 바뀌지만(의도) — **frozen 골든 값이 없어 골든 재생성 불필요**, 결정성 보존.

**규모:** `sim/battle_field.dart`(신규 predicate 1) · `sim/targeting.dart`(교전 게이트 1줄) · `sim/collision.dart`(분리 yield 분기). 렌더/생성/백엔드 무관.

## Phase 1 근본 원인 (코드 확정)

### #1 다리 교전 갭
- **교전 게이트**([targeting.dart:62-66](apps/mobile/lib/features/battle/sim/targeting.dart#L62)): `sameSide(u,t) && dist<=range`.
- **sameSide = 하드 y=riverY 라인**([battle_field.dart:41-42](apps/mobile/lib/features/battle/sim/battle_field.dart#L41)): `(a.y<riverY)==(b.y<riverY)`.
- **재현**: 두 적 유닛이 같은 다리를 역방향 크로스 → 다리 중앙(y≈320)에서 하나는 y=319(北), 하나는 y=321(南) → 거리 사거리 내지만 **sameSide=false → 안 때림.** 분리([collision.dart:41-47](apps/mobile/lib/features/battle/sim/collision.dart#L41))가 라인의 opposing 쌍을 **각자 편으로** 밀어 크로스 차단 → **교착**. sameSide 게이트 자체는 의도된 규칙(강 건너 사격 금지) — fix는 **다리에 국소**.

### #2 근접이 원거리 밀어냄
- **분리 = 대칭·무조건**([collision.dart:38-47](apps/mobile/lib/features/battle/sim/collision.dart#L38)): `push=(uu-dist)/2`, 양쪽 다 밀림. **attackType·state 체크 0.**
- **재현**: 원거리 유닛이 사거리에서 정지 사격(`state==attacking`) 중 → 전진 근접이 충돌 반경 겹침 → 분리가 양쪽 다 밀어 **원거리가 사격 위치에서 밀려남.**

## 확정 상수 (신규 정의 불필요)
| 상수 | 값 | 용도 |
|------|----|----|
| `riverHalf` | 24 | river band y = 320±24 (296–344) |
| `bridgeHalfWidth` | 28 | bridge x-band = 72±28, 288±28 |
| `bridgesX` | [72, 288] | 다리 중심 x |
| `unitCollisionRadius` | 10 | uu=2×10=**20** (최소 유닛 간격) |
| `unitAttackRange` | 22 (melee) | **uu(20) ≤ 22** → 앵커된 원거리에 근접이 20으로 붙어도 사거리 내 = 때림(yield가 근접 안 굶김) |
| `rangedAttackRange` | 55 | |

## Fix #1 — 다리 국소 교전 존
**`BattleField.onBridge(p) = inRiverBand(p) && nearBridgeX(p.x)`**(신규 predicate, 기존 상수 조합).
**`stepToward` 교전 게이트 교체**: `sameSide` → `(sameSide || (onBridge(u.pos) && onBridge(t.pos)))`.
```
canEngage = sameSide(u,t) || (onBridge(u.pos) && onBridge(t.pos))
if (canEngage && dist <= range) → attacking
```
- **둘 다** 다리 위여야 우회 → 한쪽만 다리면 sameSide 폴백(개활지 강-건너 규칙 보존).
- `moveGoal`(라우팅) 무변경 — 교전 시 stepToward가 조기 return하므로 라우팅 미도달.

## Fix #2 — state 앵커 비대칭 yield
`separateEntities` 유닛-유닛 쌍 (a,b)에서, **정확히 한쪽만 `state==EntityState.attacking`이면 그쪽 앵커(고정)·상대만 전량 변위**. 둘 다 attacking or 둘 다 moving → **현행 대칭**. 정상-겹침 분기와 완전-겹침(dist<1e-6) 분기 **양쪽에 동일 규칙** 적용.
- 앵커=고정, 무버=전량(2×push)이라 겹침 해소량은 대칭과 동일(u–u 최소간격 uu 보장).
- 순수 조건(`EntityState`)·id순 유지·RNG 0 → **결정성 보존**.
- ⚠️ 둘 다 attacking을 앵커로 안 하는 이유: 둘 다 고정이면 겹침 영구화 → 대칭으로 해소.

## 핵심 원칙
- **다리 국소(#1)·state 국소(#2)** — 개활지 강-건너 규칙·moving-대칭 분리(기존 collision 테스트)는 무변경.
- **결정성 게이트** — 두 분기 모두 좌표/state 순수 조건, RNG 0, id순 유지.
- **골든 재생성 불필요** — `battle_golden_test`는 frozen 문자열 없이 (a)결정성 `runScenario()==runScenario()` (b)존재 `contains('O/o/tick')`만 → 결정적 수정이라 둘 다 그린.

## 테스트 전략 (실패 테스트 먼저)
### 단위 predicate (신규 `battle_field`/`collision` 테스트)
- **onBridge 경계**: 다리중앙(y319/321·engage) · x경계(x=100 engage / x=101 no) · y경계(band끝 296/344) · **개활지 강변(x=180 → onBridge=false)**.

### targeting (기존 뒤집기 + 신규)
- **[targeting_test.dart:64](apps/mobile/test/battle/targeting_test.dart#L64) 단언 갱신(의도 변경)**: 유닛(72,335)·적(72,318) = **둘 다 다리 위** → 현 `expect(moving)`(버그 고정) → **`expect(attacking)`**. before/after를 커밋 메시지·spec에 문서화(이 테스트 = 우리가 고치는 그 교착).
- **신규 개활지 across-river**: 유닛(180,335)·적(180,318) = 다리 밖 강 양쪽 → **`expect(moving)`**(일반 규칙 보존 증명).

### collision (기존 그린 + 신규 asymmetric)
- 기존 collision 테스트 전부 `state=moving` 기본 → 대칭 경로 무변경 → **무수정 그린**.
- **신규 asymmetric**: a=`attacking`·b=`moving` 겹침 → **a 위치 불변, b만 밀림, 최소간격 uu 보장**. 완전-겹침(dist<1e-6) asymmetric도. 대칭(둘 다 attacking/moving) 회귀.

### 시나리오 (실행 + 관찰 — 자동 가드 + 유저 육안 판정)
결정적 in-sim 시나리오. **자동 가드 = 교착 회귀 방지**(핵심 버그 재발 감지), **정성 대형 판정 = 유저 기기/육안**:
- **S1 다리 교착 재현→해소**: 두 적 유닛 같은 다리 역방향 크로스 → **가드: N틱 내 양쪽 engage(attacking) or 사망**(현행이면 영영 moving = 실패). = fix #1 핵심.
- **S2 원거리 밀림 재현→고정**: 원거리 정지 사격 중 근접 전진 → **가드: 원거리 pos 변위 ≤ ε**(앵커) + 근접이 사거리 도달. = fix #2 핵심.
- **S3 혼성 대형(chokepoint)**: 근접+원거리 혼성 전진 + 다리 병목 → **가드: 뒤의 moving 유닛이 M틱 내 정체 해소(전진 또는 우회)** = 앵커가 통과를 영구 차단 안 함. 정성(탱커 앞/딜러 뒤 대형)은 유저 판정.
- **S4 다리 끝 삼각 교착(추가1)**: A 다리 위(onBridge)·B 다리 끝 바로 밖(river band 벗어남·반대편·range 내) → onBridge(B)=false라 교전 불가 → **가드: A가 band 벗어나 B편으로 걸어가 K틱 내 engage**(제2 교착 없음 확인). y=344/296±ε 경계가 새 교착 지점 아님을 실증.

### 회귀
- `flutter test test/battle/` 전부(골든 결정성·존재·sim_purity 그린) + `flutter analyze`.

## ⚠️ 검증-판정 (a priori 결정 안 함)
- **S3 chokepoint · S4 삼각교착**의 *정성적 대형/자연스러움* = **유저 기기·육안 판정**. 자동 가드는 "영구 교착/정체 없음"만 보장.
- 나쁘면 yield 규칙 정련(예: **교전 상대에게만 앵커**=targetId 매칭 시만 anchor / 그 외 대칭) — plan 후 iterate.

## 비목표 (백로그)
- 밸런스(Wave 2: healK·타워데미지·HP스케일·melee:ranged 분포·예산 58) — 별도 battle_config 패스.
- locomotion 조건화(Wave 3)·원소별 투사체(Wave 4).
- 앵커 규칙 고도화(교전-상대-한정 앵커)는 S3/S4 판정 후 필요 시.
