# 소프트 앵커 + 접선 슬라이드 — 설계 (CR식 빗겨가기)

## 개요
`fix/bridge-and-separation` 기기 판정 후속. state-앵커 yield(0% 밀림)가 **완전 벽**이라 근접이 앵커된 원거리 **뒤에 완전히 막혀 아무것도 못 함**. 근본: 이동이 **목표 직선뿐(stepToward)**이라 막히면 우회 불가. CR식 = "어느 정도 밀리되 끝까지는 아니고, 막힌 쪽이 옆으로 빗겨 지나감." **같은 브랜치(fix/bridge-and-separation)**에 이어 붙임(분리 동작 완성).

**규모:** `sim/collision.dart` `separateEntities` 유닛-유닛 asymmetric 분기 + `battle_config` 상수 2 + 시나리오 테스트. stepToward·battle_sim·battle_field 무변경.

## 근본 원인 (기기 확정)
- 앵커(attacking)가 push 0% 흡수 → mover가 앵커를 못 밀고, 분리는 **y-축뿐**이라 옆으로 못 흐름 → 근접이 원거리 뒤 영구 정체.
- (T3 S3는 원거리가 *뒤*라 앞 유닛 사망→해소됐으나, 기기 케이스는 원거리가 *앞*(타워 사격 중, 안 죽음)이라 뒤 근접이 영구 막힘 — S3가 못 잡은 구성.)

## Fix A — 소프트 앵커
유닛-유닛 asymmetric 분기(정확히 한쪽만 `attacking`)에서 앵커가 push의 **소량**을 흡수:
- 총 겹침 해소량 `2*push`(=uu-dist)를 **앵커 `r`, mover `(1-r)`** 로 분배. `r = kAnchorSoftRatio`.
- `r=0` = 현행 완전벽 / `r=0.5` = 대칭. 기본 **~0.2**(앵커가 대체로 자리 지키되 완전 벽은 아님).
- **상한은 S2가 규정**(§테스트): 앵커(원거리) 총 변위 ≤ 10px 유지하는 최대 r.

## Fix B — 접선 슬라이드 (mover 변위만, facing 불변)
mover의 `(1-r)*2*push` 변위를 **y-축 대신 목표 향해 앵커를 돌아가는 접선 방향**으로:
- `radial = normalize(mover.pos - anchor.pos)`(밀어내기 축).
- 두 수직(perp(radial)) 중 **`dot(tangent, mover.facing) > 0`인 쪽**(목표 쪽으로 돎). 애매(`facing⊥radial`, dot≈0) 시 **id tie-break**. **RNG 0.**
- mover 이동 방향 = `normalize((1-kSlideStrength)*radial + kSlideStrength*tangent)`, 크기 = `(1-r)*2*push`. `kSlideStrength=0`→순수 분리(옛), `1`→최대 슬라이드. 기본 **~0.5**(분리+슬라이드 혼합, 반복·후속 틱에 겹침 수렴).
- **적용 범위**: mover-vs-anchor asymmetric 분기(정상-겹침 + 완전겹침 dist<1e-6)만. **symmetric(둘 다 moving/attacking)·줄세움은 y-축 무변경**(슬라이드 스코프 = 앵커 막힘만).
- **⭐ facing 불변**: separate는 `mover.pos`만 씀, **`facing`은 읽기만(무변경)**. 안 그러면 (a)다음 틱 stepToward가 접선으로 걸어가 목표 이탈 드리프트, (b)separate 2회 반복 내에서 오염 누적. "**변위만 접선, 의도는 불변**."

## 핵심 원칙
- **결정성**: 접선 side(dot/외적 부호 + id tie-break)·소프트 분배 전부 순수 조건. id순 유지, RNG 0. 골든·시나리오 `run()==run()` 불변.
- **facing 불변(§B)**: separateEntities는 `pos` 외 필드 무변경 — 테스트로 단언.
- **최소침습**: `separateEntities` asymmetric 분기 국소 + 기존 `facing` 활용. 신규 pass·stepToward 변경·새 state 0.
- **스코프 보존**: 개활지 강-건너·다리 교전(canEngage)·moving-moving 대칭·타워 분리·강 코리도 클램프 무변경. 코리도 클램프가 슬라이드 x를 다리 폭으로 되돌림(다리 이탈 방지).

## 튜닝 상수 (`battle_config`, 기기 조정)
- `kAnchorSoftRatio` ~0.2 (A, S2-바운드).
- `kSlideStrength` ~0.5 (B).

## 테스트 전략
### 단위 (collision_test)
- **⭐ facing 불변**: mover에 알려진 `facing` 세팅 → `separateEntities` → `mover.facing == 원본` 단언(변위만, 의도 불변).
- **소프트 앵커**: asymmetric에서 앵커가 `~r*2push` 소량 변위(0<변위<mover변위), 겹침 해소(≥uu). `r=0`이면 완전벽 회귀.
- **접선 슬라이드 방향**: 앵커가 mover 정면(`facing`이 앵커 향함)일 때 mover 변위에 **접선 성분 존재**(순수 y 아님) + side가 `facing` 쪽. 결정적(2회 동일).
- **symmetric 무변경**: 둘 다 moving/attacking → 기존 y-대칭(회귀).

### 시나리오 (bridge_separation_scenario_test)
- **S5 신규(기기 케이스)**: me 원거리가 **적 타워 앞 사격 중**(anchored) + me 근접 후속. **가드 = crossing**(근접 y가 원거리 y를 *넘어선* 틱 존재) **+ 이후 근접 anyDamage**(타워/적 타격). ⚠️ y-전진만 아님 — 옆에 나란히 멈춤(반쯤) 배제.
- **S5 2-melee 변형**: 근접 2기 후속 → **둘 다 crossing**(조합성 첫 관문을 가드 안으로).
- **S1~S4 무수정 그린**: 다리 교전(canEngage)·원거리 위치고수·교착해소 회귀. **S2(원거리 변위 ≤10)가 A 상한을 규정.**

### 회귀
`flutter test test/battle/` 전부(골든 결정성 포함) + `flutter analyze`.

## ⚠️ 검증-판정 (a priori 결정 안 함)
- **조합성 리스크**(반복 pairwise 슬라이드가 상쇄/진동): S5 2-melee 가드가 자동 첫 관문. + **혼잡 시나리오(근접 다수 원거리 하나 뒤) 실행·덤프**로 관찰 — 접선이 실제로 흐르나, 진동/역류 없나. **정성 대형 = 유저 기기 육안.**
- 나쁘면(2-melee 가드 실패 or 혼잡 진동) → **"가장 가까운 blocking anchor 1개에만 슬라이드 국한"** 등 정련. plan 후 iterate.

## 비목표 (백로그)
- Wave 2 밸런스·Wave 3 locomotion·Wave 4 투사체.
- 앵커 규칙 추가 고도화(교전-상대-한정 등)는 조합성 판정 후 필요 시.
- 일반 A*/네비 우회(직선+슬라이드로 충분; 과설계 회피 = YAGNI).
