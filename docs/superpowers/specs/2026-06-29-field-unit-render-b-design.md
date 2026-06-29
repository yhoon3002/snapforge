# 필드 유닛 렌더 B — 설계 (de-crop + 의사 워크)

날짜: 2026-06-29
브랜치: `feat/field-unit-render-b` (main `fb54ebf` 기준)
관련 이전 결정: concept-gen 로드맵 메모(필드 렌더 A/B/C 중 B 선택, 2026-06-24)

## 1. 목표 · 비목표

**목표**: 전투 필드의 유닛 빌보드를 "원형 토큰(중앙 정사각 크롭)"에서 "**발밑 앵커로 세운 전신 스프라이트 + 의사 워크 모션**"으로 바꾼다.

**비목표(명시적 제외)**:
- **flip(진행방향 좌우반전)** — 현재 스프라이트 프롬프트가 `"centered full body"`(정면)라 flip이 의미 없음. 측면/¾ 프롬프트 + canonical 캐시 재생성은 **생성 파이프라인 변경**이라 렌더 전용 B의 범위 밖. 별도 "스프라이트 향(orientation) 생성 워크스트림"으로 연기.
- **진짜 워크사이클(다중 프레임/리깅)** — t2i 단일 스틸 한계. 별도 대형 작업(C).
- **타워/킹(`isStructure`)** — 전신 크리처 아님. 현 RRect 빌보드 유지.

## 2. 불변식 (절대 변경 금지)

- **렌더 전용**: 변경은 `apps/mobile/lib/features/battle/render/battle_game.dart`의 그리기 코드에 국한. `sim/`·`battle_controller`의 상태 전이·스냅샷 덤프·결정성 **무변경**.
- 따라서 기존 `test/battle/*`의 시뮬 골든·리플레이·순수성 가드 테스트는 **수정 없이 전부 그린**이어야 한다(회귀 기준).
- 좌표/깊이 스케일 단일 소스 [`battle_viewport.dart`](../../../apps/mobile/lib/features/battle/render/battle_viewport.dart) (`logicalToScreen`/`scaleAt`) 재사용 — 새 퍼스펙티브 상수 도입 금지.
- 수치(높이·진폭·주기·임계값·클램프)는 **렌더 상수**로 두어 핫리로드 튜닝(프로젝트 워크플로).

## 3. 핵심 기하 — 공통 세로 앵커

세운 스프라이트의 **높이 `H = 3r`은 모든 유닛 공통**(시작 Medium, `r = 14·scaleAt(y)`). 종횡비는 **가로 `W`만** 바꾼다. 따라서 세로 앵커 3개가 모든 유닛에 공통으로 정의된다:

- `feetY  = ground.dy`            — 접지점. 베이스 링·그림자·healAura 글로우.
- `bodyMidY = ground.dy − 1.5·r`  — 몸통 중앙. 교전/이펙트 충돌 지점.
- `topY  = ground.dy − 3·r`       — 머리 위. HP바·데미지 숫자 기점.

여기서 `ground = logicalToScreen(pos)`. (잽 모션은 투영 전 논리 `lx/ly`에 facing 오프셋을 더해 `ground` 자체를 흔드므로 위 앵커는 자동으로 따라감.)

> 이유: 현재 코드의 흩어진 매직 오프셋(`r*1.6`, `14*sc`, `22*sc`)은 전부 **옛 부유 토큰**(중심 ≈ground−1.6r, 반경 14) 기준이다. 발밑 앵커로 바꾸면서 이 오프셋을 새 앵커로 옮기지 않으면 VFX가 새 캐릭터의 무릎 높이에 떠 캐릭터에서 떨어진다.

## 4. de-crop 드로우 (`_drawArtImage` 교체)

- **크롭/외곽선 제거**: 현 중앙 정사각 크롭(`side=min(w,h)`)과 외곽 원 라인 삭제. `src = 전체 이미지`.
- **발밑 앵커 rect**: `dst = Rect.fromLTWH(ground.dx − W/2 + swayX, topY + bobY, W, H)` (bottom = feetY + bob). 종횡비 보존.
- **종횡비 + 클램프 가드(concern 2)**:
  - `aspect = (img.width > 0 && img.height > 0) ? img.width / img.height : 1.0` (비정상 치수 → 정사각 폴백).
  - `W = (H · aspect).clamp(2·r, 5·r)`.
  - 클램프 발동(극단 비율, 드묾) 시 전체 src를 클램프된 dst에 그려 **경미한 가로 왜곡 허용**(군집 깨짐 방지가 우선). letterbox 아님.
- **소유자 베이스 타원링(concern: 디스크 제거 대체)**: 발밑 `feetY`에 소유자색 반투명 타원 링.
  - 나 = `0xFFEF9F27`(주황), 적 = `0xFFD85A30`(빨강). 기존 그림자 oval은 그 아래 유지(접지감).
  - 베이스 링·그림자는 **지면 고정**(bob/sway 안 함) — 현 그림자 정책과 동일.
- **z-정렬**: 현 y-정렬 + id tiebreak 유지 → 군집 겹침은 깊이순 자연 처리(추가 분산 없음).

## 5. 의사 워크 모션 (2상태, concern 3)

- **이동 판정(렌더 도출, 선택 (b) 확정)**: `battle_controller`가 보간에 쓰는 prev/current 스냅샷 위치로 `speed = (curPos − prevPos).length / dt`. `speed > kMoveEps`면 "이동 중". sim·결정성 무변경(읽기 전용). *(정확한 prev/current 접근 API는 plan에서 확정 — `prevState` 존재 확인됨.)*
- **idle bob(상시)**: `sin(_elapsed·ωIdle + e.id·φ) · Aidle · sc` (세로). 정지해도 살아있는 느낌 유지.
- **walk(이동 중 가산)**:
  - 세로 bob: `sin(_elapsed·ωWalk + e.id·φ) · Awalk · sc`
  - 가로 sway(waddle): `sin(_elapsed·ωSway + e.id·φ + ψ) · Asway · sc`
- **군집 동기화 방지(concern 3)**: idle·walk·sway **모든 오실레이터가 `e.id·φ` 위상 항을 포함**해야 한다. 빠지면 이동하는 8장이 좌우로 동시에 흔들려 "군무"가 된다. `ψ`는 bob과 sway가 잠기지 않도록 둘 사이 위상차.
- bob/sway는 **스프라이트 rect에만** 오프셋(베이스 링·그림자는 고정).

## 6. 의존 오버레이 이관 표 (concern 1 — 누락 시 VFX가 캐릭터에서 떨어짐)

`battle_game.dart`에서 유닛 좌표를 참조하는 모든 오버레이와 새 앵커:

| 오버레이 | 드로우 | 현재 세로 앵커 | 새 세로 앵커 | 비고 |
|---|---|---|---|---|
| 스프라이트 | `_drawArtImage` | `bill=ground−1.6r−bob`, 2r 크롭 | rect bottom=`feetY`(+bob/sway) | §4 |
| 소유자 표시 | `_drawBillboard`(유닛분) | 디스크+링 @bill | 발밑 타원링 @`feetY` | 신규 |
| 그림자 | `_drawShadow` | oval @ground | 유지 @`feetY` | - |
| HP바 | `_drawHpBar` | `bill.dy − r − 6` | `topY − 6` | 상단 이동 |
| 폴백 아이콘 | `_drawIcon`(유닛분) | @bill | `bodyMidY` 정합 | 앵커 이동 |
| 고스트 fade | `_drawGhosts` | `ground−1.6r` | 새 실루엣 발밑 앵커 | 모양 정합 |
| 데미지 숫자 | `_drawDamageNumbers` | `ground−22·sc−상승` | `topY − 여백 − 상승` | 상단 재기준 |
| 임팩트 스파크 | `_drawSparks` | `ground−14·sc` | `bodyMidY` | 몸통 중앙 |
| 투사체 도착 | `_drawProjectiles` | `ground−14·sc` | `bodyMidY` | 몸통 중앙 |
| explode 버스트 | `_drawBursts` | `ground−14·sc` | `bodyMidY` | 몸통 중앙 |
| shield 버블 | `_drawShields` | `ground−1.6r`, r*1.35 | `bodyMidY` 중심, 몸 감싸는 크기 | 몸통 |
| healAura 글로우 | `_drawAura` | @ground(발밑) | 유지 @`feetY` | ✓ 변경 없음 |
| 근접 잽 | `_drawEntities` | 논리 facing 오프셋(투영 전) | 유지 | - |
| 선택/타겟 링 | — | **없음**(유닛 오버레이 미존재; 탭 배치는 필드 좌표) | 없음 | 이관 대상 없음 |

**알려진 한계(범위 밖)**: VFX 세로 앵커는 유닛(H=3r) 기준 단일 `bodyMidY`로 통일한다. 구조물(타워, RRect, r=26)을 향한/발사한 VFX는 이 유닛 기준 근사로 그려진다 — 현재도 `14·sc` 단일 근사라 **회귀 아님**. 구조물별 VFX 앵커 정밀화는 후속 핫리로드 튜닝 후보.

## 7. 테스트 · 검증

- **자동**: sim 골든·리플레이·순수성·effects 테스트는 렌더 무관이라 **불변 통과**(회귀 게이트). `battle_screen` 스모크가 새 드로우 경로에서 throw 없이 빌드/렌더되는지 확인.
- **수동**: 렌더 비주얼(앵커 정합·모션·소유자색·군집 겹침·VFX 위치)은 자동 단언이 어렵다 → 핫리로드로 수동 검증. 체크: ①발밑 정합 ②VFX가 몸통/머리에 붙음 ③이동 시 워크·정지 시 idle ④8장 군집이 "군무" 안 됨 ⑤극단 비율 스프라이트 안 깨짐 ⑥소유자색 한눈 식별.

## 8. 영향 파일

- 변경: `apps/mobile/lib/features/battle/render/battle_game.dart` (드로우 경로 + 렌더 상수).
- 무변경: `sim/`, `battle_controller.dart`(읽기만), `battle_viewport.dart`, 생성 파이프라인, 모든 sim 테스트.
