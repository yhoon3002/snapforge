# 전투 사이클 E — 풀 2.5D 비주얼 설계 문서

- 날짜: 2026-06-18
- 대상: `apps/mobile/lib/features/battle/render/` + `battle_controller.dart` (순수 render)
- 상태: 승인됨 (writing-plans 단계로 이행, inline 실행)
- 상위: `docs/battle-phase1-spec.md`. 선행: 사이클 A(시뮬)·B(렌더+통합)·D(이동/충돌+lunge/flash).

## 1. 범위 & 불변

평면 플레이스홀더 렌더를 **2.5D 룩**으로 올린다: 사다리꼴 퍼스펙티브 보드 + 그림자 깔린 **아이콘 빌보드** 유닛 + **y 깊이 정렬** + idle bob + 사망 fade. D의 lunge/flash는 유지·강화. 캐릭터는 카드 아이콘 플레이스홀더 — **카드별 생성아트는 범위 밖**(별도 워크스트림).

### 불변 (건드리지 않음)
- **sim·결정성·`Commander`·`BattleState` 무변경.** 렌더는 `BattleState`만 읽는다. 사망 fade용 `removedThisStep`는 컨트롤러(통합 계층)에 **읽기 전용 파생** 추가(`damagedThisStep`와 동형) — sim 무변경.
- HUD(에너지·핸드·타이머·크라운)·`battle_screen` 구조·`unit_adapter`·`ai_preset` 재사용. config 페이싱은 사용자 핫리로드 튜닝.

## 2. BattleViewport — 퍼스펙티브 (★ 좌표 단일 소스, [필수])

선형 레터박스를 **사다리꼴 포싱**으로 교체. `logicalToScreen`/`screenToLogical` **가역 유지**(렌더와 탭 입력이 같은 변환을 공유 → 퍼스펙티브에서 배치 탭 정합).

- 보드 화면 사다리꼴: 먼 쪽(위) 좁고 압축, 가까운 쪽(아래) 넓음. 화면에 레터박스로 끼운 boardTop/boardBottom/centerX/halfWidthNear.
- `t = y/fieldH` ∈[0,1] (t=0 먼/위, t=1 가까운/아래). 퍼스펙티브 보정 (a=farScale):
  - `p(t) = a·t / (1 + (a−1)·t)` — 단조 증가(t0→0·t1→1), denom=`1+(a−1)t`∈[a,1]>0(0-division 없음). **먼 쪽 압축**: `dp/dt = a/denom²`가 t=0에서 a(작음)·t=1에서 1/a(큼) → 먼 행은 화면 적게, 가까운 행은 화면 많이.
- 세로: `screenY = lerp(boardTop, boardBottom, p)`.
- 행 스케일: `rowScale = lerp(farScale, 1, p)`. 가로 반폭 `hw = halfWidthNear·rowScale`. `screenX = centerX + (x/fieldW − 0.5)·2·hw`.
- **역변환** `screenToLogical(sx,sy)`: `p = (sy−boardTop)/(boardBottom−boardTop)`; `t = p / (a·(1−p) + p)`(닫힌 해, denom>0); `y=t·fieldH`; `rowScale=lerp(a,1,p)`; `hw=halfWidthNear·rowScale`; `x = ((sx−centerX)/(2·hw) + 0.5)·fieldW`. 정확 가역.
- **깊이 의존 크기** `scaleAt(double y)` = `baseScale·rowScale(t(y))` — 유닛/그림자가 멀수록 작아짐. (기존 깊이-무관 `lengthToScreen`는 `scaleAt`로 대체/보강.)
- `farScale`(예 0.6) 등은 시작값(핫리로드 튜닝).

## 3. battle_game 렌더 (퍼스펙티브 + 빌보드)

- **보드**: 배경·강 띠·다리 2칸을 퍼스펙티브 변환한 사다리꼴/쿼드로. 강 띠 = riverY±riverHalf의 두 가로선을 변환한 띠, 다리 = bridgesX±bridgeHalfWidth 쿼드.
- **엔티티**: 논리 **y 오름차순 정렬**(먼 것 먼저 그림) → 가까운 게 위에 겹침.
  - **그림자**: 접지점 `logicalToScreen(pos)`에 깊이-스케일 타원. **지면 고정**(아래 bob과 분리).
  - **아이콘 빌보드**: 접지점 위로 세운 토큰(소유자/원소색 + 소유자 링 + 카드 `IconData`) + HP바, `scaleAt(y)`로 크기. 구조물=더 큰/높은 빌보드.
  - **lunge**(D 유지): attacking이면 facing 방향 돌출. **flash**(D 유지): 피격 흰 틴트.
  - **idle bob**: **아이콘 빌보드만** 세로 sin 흔들림(`sin(time·freq + id·phase)·bobAmp·rowScale`). **그림자는 흔들지 않음**(통째로 떠 보이지 않게). 렌더 시간 누적(게임 elapsed) 사용 — **렌더 전용**, sim 무관·결정성 무관.

## 4. 사망 fade

- 컨트롤러에 **`Set<int> removedThisStep()`** 추가: `_prev`에 있고 `_current`에 없는 id(`damagedThisStep`와 동형, 읽기 전용). **마지막 틱 제거만 잡힘 — v1 충분**(완벽히 하려면 렌더 프레임 diff, 범위 밖).
- 렌더: 사라진 엔티티의 **직전 스냅샷(`prevState`)**으로 짧게 **페이드 고스트**(빌보드+그림자 투명도↓) 재생. 렌더 전용 상태(`{id: {pos,element,cardId,start}}`), 페이드 끝나면 제거. 팝 아웃 방지.

## 5. 탭 입력 / 배치존

- `battle_screen` 탭은 이미 `BattleViewport.screenToLogical` 사용 → **퍼스펙티브 역변환 자동**, `inDeployZone`은 논리 좌표 그대로. **같은 viewport가 양방향**이라 정합 보장(코드 변경 최소).
- **배치존 하이라이트**(있거나 추가 시): 선택 시 내 절반(논리)을 **퍼스펙티브 변환한 사다리꼴**로 반투명 오버레이 → 탭 매핑과 시각 일치. (선택적 명료성 향상.)

## 6. 테스트

- **BattleViewport 퍼스펙티브(TDD, 순수)**: 왕복 가역(`logical→screen→logical ≈ 항등`) — 내부·모서리 + **강 y=riverY 및 배치존 경계(riverY±)·필드 경계 점**(배치 정밀도가 거기서 가장 중요, [보강]); 보드 모서리가 사다리꼴 모서리로; **깊이 스케일 단조**(`scaleAt(먼 y) < scaleAt(가까운 y)`).
- **controller.removedThisStep**: 단위(배치→교전으로 사망→제거 id 검출).
- 퍼스펙티브 보드·빌보드·그림자·bob·fade = 시각 → **수동(`flutter run`)**. `battle_screen` 빌드 스모크.

## 7. 변경/유지 파일

| 구분 | 파일 |
| --- | --- |
| render 교체/확장 | `render/battle_viewport.dart`(퍼스펙티브, `scaleAt`), `render/battle_game.dart`(퍼스펙티브 보드·깊이정렬 빌보드·그림자·bob·fade 고스트), `battle_controller.dart`(`removedThisStep`), `battle_screen.dart`(배치존 하이라이트 — 선택) |
| 유지 | sim 전체·`BattleState`·`battle_runner`·`Commander`·`unit_adapter`·`ai_preset`·`battle_hud`·`battle_config`(렌더 시작값 추가는 viewport 내 const 가능) |

## 8. 분해 & 실행 순서

단일 render 기능. **inline 실행**(시각 튜닝 반복, 서브에이전트가 화면 못 봄). E1의 viewport는 TDD(테스트 가능).
- **E1 — BattleViewport 퍼스펙티브 + 왕복/깊이 테스트** (먼저 끝내 **탭 정합 확정**). battle_screen 탭이 그대로 정합.
- **E2 — 퍼스펙티브 보드 + 깊이 정렬 아이콘 빌보드 + 그림자 + 깊이 스케일** (lunge/flash 유지). 수동 튜닝.
- **E3 — idle bob(아이콘만) + 사망 fade(removedThisStep + 고스트)** (+ 배치존 하이라이트 선택). 수동 튜닝.
- **E4 — 전체 검증 + 수동 플레이 + CLAUDE.md.**

## 9. 범위 밖
카드별 생성아트(별도 워크스트림), 효과 ability(사이클 C), 풀 카메라/줌·파티클.
