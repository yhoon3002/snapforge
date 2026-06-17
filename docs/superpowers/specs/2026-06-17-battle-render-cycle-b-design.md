# 전투 사이클 B — 렌더 + HUD + 통합 설계 문서

- 날짜: 2026-06-17
- 대상: `apps/mobile/lib/features/battle/`(render/통합) + `lib/data/models/game_models.dart`·`mock`(카드 id) + 덱 빌더 키 마이그레이션
- 상태: 승인됨 (writing-plans 단계로 이행)
- 상위 스펙: `docs/battle-phase1-spec.md`, 사이클 A: `docs/superpowers/specs/2026-06-17-battle-sim-cycle-a-design.md`

## 1. 범위

사이클 A의 순수 시뮬을 **소비**해 실제로 플레이 가능한 전투를 만든다(스펙 7–8단계): Flame 플레이스홀더 렌더, HUD, 홈 "전투 시작" 연동, 결과 화면, `OwnedCard→UnitSpec` 어댑터, `HumanCommander`. **효과 ability는 사이클 C(범위 밖).**

### 설계 불변 원칙 (이번 사이클 합의)
1. **시뮬 로직 불변.** `sim/`의 틱 파이프라인·결정성은 건드리지 않는다. 렌더는 `BattleState`를 읽고, 플레이어 입력은 `BattleInput`으로 주입. 렌더에 더 필요한 정보는 `BattleState`에 **읽기 전용** 추가만 허용(파이프라인 불변).
2. **사람도 또 하나의 Commander** — `HumanCommander`가 AiCommander와 나란히 같은 `BattleInput`을 낸다. 러너/시뮬 무변경.
3. **플레이스홀더 우선** — 색 도형/카드 아이콘. juice·생성아트는 별도 워크스트림(지금 X).
4. **어댑터가 핵심 seam** — `OwnedCard→UnitSpec`(레어도→코스트·스탯·원소, effect=none).
5. **킹 수렴 후반 난투 체감은 수동 검증** — 어색하면 플래그(킹 존 타깃 완화는 sim 변경이라 범위 밖, 후속 판단).
6. **config는 시작값** — 플레이 후 손맛 튜닝(시뮬레이터 핫리로드, 카메라 미사용).

## 2. ★ 선행 정리: 안정적 카드 id ([필수1])

`cardId = OwnedCard.name`은 **금지**(이름 유니크 보장 없음 → 핸드 순환·배치 키잉·아이콘 맵 깨짐). cardId가 퍼지기 전 지금 정리:

- `OwnedCard`에 **`final String id`** 추가(안정 고유). `mockCollection` 12장에 고유 id 부여(예: `oc-watch`, `oc-mug`… 또는 `c01`…`c12` — 안정·유니크면 됨).
- **덱 빌더/스토어의 `name` 키잉 → `id`로 마이그레이션**(사이클 A에서 `TODO(backend)`로 표기했던 부분):
  - `deck_store.dart` `_seedFromMock`: mockDeck 이름 매칭 → **mockCollection 앞 8장(또는 고정 id 목록)** 기반으로 변경.
  - `deck_builder_screen.dart` `_inDraft`/토글: `d.name == c.name` → `d.id == c.id`.
- `OwnedCard` 생성처 갱신: `mock_data.dart`(12장) + 테스트 헬퍼(`test/deck_logic_test.dart` `_card`, `test/deck_store_test.dart`). 배틀 테스트는 `UnitSpec` 사용이라 무관.
- **sim 무변경**: `UnitSpec.cardId`는 그대로 String. 어댑터가 거기에 `OwnedCard.id`를 넣을 뿐.
- 전체 스위트 통과 확인(덱 빌더 회귀 없음).

## 3. ★ 엔티티 cardId 노출 확인 ([필수2])

필드 유닛 아이콘을 위해 엔티티 스냅샷에 cardId가 필요(엔티티 id ≠ cardId). **`EntitySnapshot`은 이미 `cardId`를 노출**(사이클 A Task 10). §2의 안정 id가 그 cardId가 되므로 **BattleState 변경 불필요**(원칙 1·§9 유지). 렌더는 `snapshot.cardId → OwnedCard` 맵(플레이어 덱 + AI 덱, 둘 다 mockCollection 출처라 id 공간 동일)으로 아이콘 해석. (만약 추후 정말 더 필요하면 그때만 읽기 전용 필드 추가.)

## 4. 어댑터 seam (`lib/features/battle/unit_adapter.dart`)

순수 함수(테스트 용이). sim/ 밖(OwnedCard는 flutter 결합).
- `UnitSpec toUnitSpec(OwnedCard c)`: `cardId=c.id`, `element=c.element`, `attack/health/speed/special` 직결, `cost=c.deckCost`, `effect=EffectId.none`.
- `DeckSpec toDeckSpec(List<OwnedCard> cards)`.

## 5. AI 프리셋 (`lib/features/battle/ai_preset.dart`)

`DeckSpec aiPresetDeck()` — `mockCollection`에서 **고정 8장** 선정(결정적). `toDeckSpec`로 변환.

## 6. HumanCommander (`lib/features/battle/sim/human_commander.dart`, 순수)

`Commander` 구현. 의도 큐 보유(틱 비포함): `enqueueDeploy(String cardId, Lane lane, double? depthY)`로 적재. `decide(state, tick)`가 큐를 비우며 **`DeployInput(... , tick: tick)`로 적용 시점 틱 스탬프**([보강]) 후 반환. 러너에 meCommander로 투입(러너/시뮬 무변경). 순수성 가드 테스트가 계속 강제.

## 7. 좌표 변환 단일 소스 (`lib/features/battle/render/battle_viewport.dart`) [보강]

논리 360×640 ↔ 화면을 **한 곳**에서: 화면 크기에 맞춘 scale+offset(레터박스). `Offset logicalToScreen(Vec2)`, `Vec2 screenToLogical(Offset)`(역변환). 렌더(logical→screen)와 탭 입력(screen→logical) 공유 → 불일치 방지.

## 8. BattleController (`lib/features/battle/battle_controller.dart`)

고정 timestep 드라이버 + 보간 + 입력 라우팅(통합 글루, ChangeNotifier).
- 소유: `BattleSim` + `BattleRunner` + `HumanCommander`(me) + `AiCommander`(ai).
- `advance(double dt)`: `_acc += dt; while(_acc >= 1/tickRate && sim.result==null && steps<maxStepsPerFrame){ _prev=_current; runner.step(); _current=sim.state; _acc -= 1/tickRate }`. 프레임당 최대 스텝 캡(spiral 방지). 시뮬 무변경.
- 보간: `double get alpha => (_acc * tickRate).clamp(0,1)`. 엔티티는 `_prev`↔`_current`를 **id 매칭** lerp.
  - **스폰/사망 처리([필수3])**: current에만 있으면(스폰) `_current` 위치 즉시 표시(보간 X). prev에만 있으면(사망) **렌더 드롭**. 양쪽 있으면 lerp.
- 입력: `enqueueDeploy(cardId, lane, depthY)` → humanCommander로 위임.
- 노출: 보간된 렌더 엔티티 목록, 현재 `BattleState`(HUD용), `result`.

## 9. Flame 렌더 (`lib/features/battle/render/battle_game.dart`) — 플레이스홀더 (원칙 3)

`FlameGame`. `update(dt)`: `controller.advance(dt)` 후 화면 갱신. `render`: `BattleViewport`로 논리→화면 변환해 그림.
- 배경: 3레인·강·다리·타워 베이스 = 색 도형.
- 엔티티: 소유자/원소 색 도형(유닛=원, 구조물=큰 사각) + 작은 HP 바 + `OwnedCard.icon`(cardId 맵 해석). me 하단/ai 상단.
- 보간 위치는 컨트롤러가 계산해 제공(§8 [필수3] 규칙).
- 단순화 위해 v1은 단일 커스텀 `render(canvas)`로 스냅샷 일괄 그리기(엔티티별 컴포넌트 동기화 복잡성 회피).

## 10. HUD + 배치 UX (`lib/features/battle/render/battle_hud.dart`, Flutter 오버레이)

`GameWidget.overlayBuilderMap`로 기존 테마/위젯 재사용. `controller`(ChangeNotifier) 구독.
- 표시: 에너지 바, 핸드 4장(`cardId→플레이어 덱 map`으로 코스트·원소·아이콘), 양 진영 타워 HP, 타이머, 크라운.
- **감당 불가 카드 회색 처리([보강])**: `cost > 현재 에너지`면 흐리게·비활성.
- 배치: 핸드 카드 탭(선택 하이라이트) → **유효 배치 구역 하이라이트([보강])**(선택 시 내 절반에 반투명 오버레이) → 필드 탭 → `screenToLogical`로 논리 좌표 → `lane=x기준`, `depthY=y` → 배치구역 내면 `controller.enqueueDeploy(...)`. 구역 밖/에너지 부족은 시뮬이 결정적 거부(하지만 회색·하이라이트로 사전 안내 → 조용한 거부 방지).

## 11. 홈 통합 + 결과 (`lib/features/battle/battle_screen.dart`)

- 홈 `home_screen.dart` "전투 시작"(line 36 `onPressed: () {}`) → `BattleScreen` push.
- 진입 시: `deckStore.activeDeck`→`toDeckSpec`(플레이어), `aiPresetDeck()`(AI), **매치마다 새 시드 생성([보강])**(예: `DateTime.now().millisecondsSinceEpoch` — UI 계층이라 허용; 테스트는 고정 시드 주입). sim/controller/game 구성.
- `result != null` → 결과 오버레이(승/패/무 + "홈으로" → `Navigator.pop`).
- 덱이 8장 미만이면(현재 항상 8) 진입 가드/안내(방어).

## 12. 테스트

- **단위(순수)**: 어댑터(`toUnitSpec`: cardId=id·cost=deckCost·원소·스탯·effect none), `toDeckSpec` 길이, `aiPresetDeck` 8장; `HumanCommander`(enqueue→decide 드레인·**tick 스탬프**); `BattleController`(`advance(0.1s)`→3틱, alpha, `enqueueDeploy`→스폰, **스폰=current즉시·사망=드롭 보간 케이스 [필수3]**); `BattleViewport` 왕복(logical→screen→logical ≈ 항등).
- **id 마이그레이션 회귀**: 덱 빌더/스토어 전체 스위트 통과(§2).
- **스모크**: `BattleScreen` 빌드 + `GameWidget` 존재.
- **수동(시뮬레이터 핫리로드)**: 실제 플레이 — **킹 수렴 후반 난투 체감 점검(원칙 5)**(어색하면 플래그만), config 손맛(원칙 6). Flame 픽셀 렌더는 자동 테스트 대신 수동.
- 사이클 A **순수성 가드** 계속 통과(HumanCommander 순수 유지).

## 13. 데이터 흐름

```
홈 "전투 시작" → BattleScreen(새 시드, 플레이어 덱→toDeckSpec, aiPresetDeck)
  → BattleController(sim+runner+HumanCommander(me)+AiCommander(ai))
Flame update(dt) → controller.advance(dt) → (고정틱) runner.step()*N → _prev/_current 스냅샷
  → render: BattleViewport(logical→screen) + 보간(스폰즉시/사망드롭)
HUD 탭(카드 선택) → 필드 탭 → screenToLogical → enqueueDeploy → humanCommander → (다음 틱) decide(tick스탬프) → sim
result → 오버레이 → 홈
```

## 14. 범위 밖 (Non-goals)
- 효과 ability(사이클 C), juice/생성아트/스프라이트, 네트워킹, 매칭/백엔드, config 대규모 튜닝.
- 킹 존 타깃 완화(원칙 5 — 필요 판명 시 sim 후속).
