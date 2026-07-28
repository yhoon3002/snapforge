# Snapforge — Claude Code 프로젝트 가이드

## 한 줄 소개
주변 물건을 사진으로 찍으면 AI가 전투 스탯을 부여해 카드로 만드는 1:1 턴제 카드 배틀러 (네이티브 모바일, 2.5D).

## 모노레포 구조
- `apps/mobile`  — Flutter 클라이언트 (현재 주 작업)
- `apps/backend` — FastAPI 서버 (Python, AI 런타임 포함). 파이썬 패키지명은 `app`
- `ml`           — 학습/프롬프트/평가
- `infra`, `docs`

## 스택
- 클라이언트: Flutter (Dart), Material 3 다크, 카메라/센서. (상태관리 riverpod·라우팅 go_router는 도입 예정, 아직 미사용)
- 백엔드: FastAPI + SQLModel + PostgreSQL(pgvector) + Redis + ARQ
- AI: VLM(속성 추출) → CLIP(디덥 임베딩) → 결정적 룰북 → Diffusion+LoRA(아트)

## 절대 지켜야 할 게임 설계 규칙 (변경 금지)
- 카드에 스칼라 "전투력"을 두지 않는다. 출력은 **타입·스탯분배·효과·레어도** 4가지뿐(레어도 의미는 아래 참조).
- 스탯: **같은 코스트·같은 효과군 = 같은 전투가치 cv(양자화, cv_t=20+15·(c−1−bump)) — 코스트 내 절대 강자 없음.** 합은 파생값(모양 따라 가변, 축 [5,95]), 파워의 단일 가격은 코스트(1~9). AI는 총량(전투 잠재력)+분배(역할 모양)를 판정, 서버가 밴드 양자화. none은 special=5 고정(+8 프리미엄 폐지 — 보상은 가격으로). (티어형 B 개정 2026-07-20, 구 룰: 합 100/108 고정)
- 타입 상성(단일 순환): **금속 > 유기물 > 액체 > 전자 > 광물 > 금속** (유리 ×1.3 / 불리 ×0.8).
- 효과는 물체 의미 → **큐레이션된 유한 풀**(가속/봉인/복사/충전/폭발/보호막/회복/간파…). **레어도 = 물체 발견 희귀도(Claude 추정, 코스메틱·전투 영향 0)**. **덱 코스트 = 스탯 파생 결정적 룰북**(`conversion/rulebook.compute_cost` / Dart `costFromStats`, 1–9, round-half-up 파리티) **+ 즉발 효과(explode/shield) +1**(이중과금 제거: 효과 위력은 special→cost로 단일 반영).
- 카드는 고유 스노우플레이크가 아니다. 사진 → 임베딩 → **정규 카탈로그(canonical_item)** 와 pgvector 유사도 매칭. 같은 물건 = 하나의 canonical_item(아트·스탯 캐시). 유저는 참조 + **개인 레이어**(원본 사진/이름/강화 레벨)만 보유.
- 정규 아이템당 변환은 **1회**, 이후 캐시 → 리롤 불가. 인기 물체는 자동 디플레(power_modifier).
- 전투 덱은 **8장 고정** + 덱 예산 → 컬렉션 크기 ≠ 파워.

전체 설계 문서: @docs/architecture.md

## 코드 컨벤션
- Flutter: Material 3. 색 투명도는 `Color.withValues(alpha:)` 사용 (`withOpacity` 금지, SDK ≥3.27). 화면은 작은 private 위젯으로 분해. 공용 위젯은 `lib/shared/`.
- **데이터 심(seam) 유지**: UI는 지금 mock 데이터(`lib/data/mock`)를 직접 읽되, 이후 리포지토리 인터페이스 + riverpod 프로바이더로 감싸 **백엔드 OpenAPI 생성 클라이언트로 구현만 교체**한다. 지금 만든 UI를 버리지 않도록 이 심을 깨지 말 것.
- 모델: `lib/data/models/game_models.dart` (CardElement, CardRarity, OwnedCard, RevealedCard + label/color 헬퍼).
- 백엔드: SQLModel + async(asyncpg). 티어 양자화(축 [5,95]·CV 20/140), MAX_DECK_SIZE=8, EMBED_DIM=512. DEBUG=true면 기동 시 테이블 자동 생성.

## 현재 진행 상황
백엔드 (`apps/backend`)
- 도메인1 완료: `user`, `effect`, `canonical_item`(embedding VECTOR(512)), `user_card`, `deck`, `deck_card`. pgvector 확장 + enum + 테이블 생성/기동 확인.
- **촬영→카드 파이프라인**: `services/card_normalize`(**티어 양자화**: 정합[축 [5,95]·T [40,160]]→분류→cv_target 재스케일·|cv−cv_t|≤0.5·none special=5·비유한 방어·효과풀→none·rarity=발견 희귀도; 순수) + `integrations/claude_card`(멀티모달 드래프트: name·element·stats·effect·**description**(영어 시각묘사)·canonical_key, **effect 분류 가이드**=none 강제X·어떤 값으로도 안 쏠림, `parse_draft`=펜스제거+fallback) + `image_normalize`(업로드→RGB JPEG·HEIC) + 스프라이트(**FAL_KEY 있으면** `fal_gen`[**라벨 기반 text→image**: `build_creature_prompt`이 {object}=canonical_key+{description} 주입한 creature 템플릿, `_safe` 살균, **기본 flux/dev·themed·guidance 3.5**(기기 A/B 승자, `DEFAULT_MODEL/TMPL/GUIDANCE`) + `model·tmpl·guidance` A/B 노브(sdxl↔flux·body↔themed; Flux는 negative 무시→`POSITIVE_GUARD`); t2i — 사진 픽셀 비의존]+`fal_bg`[rembg], 없으면 stub echo). 사진 크롭/격리는 **제거**(t2i라 불필요) — `object_isolate`는 게이트용 `main_object_cover`+생성스프라이트 `keep_largest_in_sprite`만. 키는 `.env`(CLAUDE_API_KEY·CLAUDE_MODEL·FAL_KEY, 미커밋). 설계/계획: `docs/superpowers/specs|plans/2026-06-18-capture-character-pipeline*`, `2026-06-19-concept-generation*`(img2img→t2i 전환).
- **A1 canonical 캐시 + 2콜(stateful, DB 사용)**: 같은 개념 물체를 슬러그 dedup으로 `canonical_item` 하나에 캐시. **`POST /api/v1/cards/recognize`**(rembg 빈프레임 게이트[cover<0.03→retake]→Claude+`canonical_key` 슬러그[빈 key→retake, 비ascii→캐시우회]+`description` 왕복+캐시조회: **HIT**=캐시카드+스프라이트 즉시·capture++ / **MISS**=인식만, insert X) → **`POST /api/v1/cards/generate-art`**(MISS만, multipart 사진[A2 source만]+인식JSON: **라벨 기반 t2i**[`model·tmpl·guidance`·`force` 쿼리 노브(기본 flux/themed/3.5)·검증 400·응답 `X-Gen-Config` 헤더]→rembg→**검증 사다리**[clean(rembg통과)=정상캐시 / pre-rembg=degraded캐시 / 재시도(seed) / **null placeholder=미캐시**(원본 사진 rung 제거→raw 출력·캐시독 차단)]→`canonical_repo.upsert` ON CONFLICT[DO NOTHING+승자재조회 / **force=DO UPDATE**]) → **`DELETE /api/v1/cards/canonical/{key}`** + `?force=true`(양콜: recognize=HIT스킵·generate=덮어쓰기). `CanonicalItem` 확장(canonical_key UNIQUE·effect_key·sprite_base64·source_image_base64·degraded; **embedding=A2 backfill**). 핸드오프=**클라 payload**(`RecognitionResult`) — ⚠️ 글로벌 카탈로그 변조 위험, **멀티유저 전 최소-Redis 하드닝 필수**. 스키마 적용=dev **`python -m app.scripts.reset_db`**(drop+create). 테스트: `DEBUG=false pytest`(순수 slug/validate/build_creature_prompt·파이프라인 mock[clean/degraded/재시도/placeholder]·엔드포인트 mock + **repo 통합**[postgres+pgvector, `snapforge_test` DB·`tests/conftest.py`]). 옛 img2img 캐시는 `reset_db`/`?force=true`로 갱신. 설계/계획: `docs/superpowers/specs|plans/2026-06-19-canonical-cache-a1*`, `2026-06-19-concept-generation*`.
- **구현됨**: `conversion/rulebook.compute_cost`(스탯 파생 1–9, Dart `costFromStats` 파리티, `docs/superpowers/balance_cost_parity.json` 공유 픽스처).
- 미구현: **A2**(CLIP 임베딩 backfill·pgvector 유사도 dedup·Alembic·풀 Redis 토큰·인증/admin), 효과풀 시드, 나머지 4개 ERD 도메인, 오브젝트 스토리지(sprite/원본 현재 base64 컬럼).

Flutter (`apps/mobile/lib`)
- `core/theme/app_theme.dart` — AppColors + buildAppTheme(다크)
- `features/shell/home_shell.dart` — 하단 5탭(홈/컬렉션/촬영/상점/프로필) IndexedStack
- `features/home/home_screen.dart` — 홈 허브(HUD, 랭크 바, 덱 미리보기, 전투 시작)
- `features/capture/capture_screen.dart` — 카메라 뷰파인더 + 셔터(무음 스트림 프레임). **2콜 상태머신(`_Phase`): 셔터→찍힌 프레임 미리보기+재촬영/이걸로 → `recognizePhoto`(인식) → HIT 즉시 리빌 / MISS "OO 인식!"+처리애니 → `generateArt` → 리빌**.
- `features/capture/card_reveal_screen.dart` — 촬영 후 카드 공개(스탯 바 애니메이션 + **생성 아트 `artBytes`** 표시). 생성 카드면 "수집"→`collectionStore.add`.
- `data/card_gen_service.dart`(**2콜**: `recognizePhoto`/`generateArt`·`RecognitionResult`[raw=핸드오프, **description** 왕복]·`parseRecognize`[retake/null-card 안전매핑]·`ownedCardFromResponse`, `kBackendBaseUrl`=`--dart-define=BACKEND_URL`), `data/collection_store.dart`(`CollectionStore` ChangeNotifier, mock 시드+`add`, 전역). `OwnedCard.artBytes`(null→`icon` 폴백). 컬렉션·전투 `cardLookup`은 collectionStore.
- 전투 빌보드는 **생성 스프라이트 이미지** 표시: `battle_game.onLoad`에서 cardId당 1회 `ui.Image` 디코드 캐시(`_artCache`, 프레임당 디코드 금지) → `_drawArtImage`(`_drawIcon` 자리만 교체, 위치·스케일·flash·bob·VFX 그대로 + **렌더 floor**: 중앙 정사각 크롭·외곽 라인), artBytes 없으면 아이콘 폴백. `onLoad` 디코드는 per-card try/catch, `onRemove`에서 dispose.
- `features/collection/collection_screen.dart` + `card_detail_screen.dart` — 컬렉션 그리드(collectionStore 구독, artBytes 이미지) + 상세
- `features/deck/deck_builder_screen.dart` — 덱 빌더(8슬롯 4×2, 컬렉션 피커 토글, 예산/저장조건). `deck_logic.dart`(순수: 예산·저장조건·사유), `data/deck_store.dart`(활성 덱 인메모리 심 = `deckStore` ChangeNotifier, mockCollection 앞 8장 시드). 홈 미리보기 탭→진입, 저장 시 store 구독으로 실시간 갱신.
- `shared/card_widgets.dart` — StatBar, RarityPill, CostBadge, DottedSlot(공용 위젯)
- 덱 코스트는 스탯 파생(`costFromStats` 룰북, 1–9) + 즉발 효과 +1(explode/shield). 예산 상한 `kDeckBudgetMax=40`(명시4 재산정 2026-07-28: 실물 평균 cost ~5, energyMax=10), `kMaxDeckSize=8`. 카드 식별은 `OwnedCard.id`(안정 고유 키, name 아님).
- `features/battle/sim/` — **순수 Dart 전투 시뮬 코어**(사이클 A·D). 실시간(클래시 로얄식) `BattleSim`: 결정적 틱 파이프라인(에너지→입력FIFO→이동·**분리**·교전·사망→승리), 에너지/핸드 큐(RNG-free), 시드 RNG, `Commander`/`AiCommander`/`BattleRunner`(입력 공통 → PvP는 교체). 순수(`sim/`는 flutter import 금지, 가드 테스트).
- **효과 ability(사이클 C)** — 트리거 훅 모듈 `sim/effects.dart`(`applyPeriodicEffects`·`applyDeployEffect`·`resolveDeaths`→`CrownDelta` + 공유 `combat.applyDamage`[실드 흡수]). 효과 3개(트리거별): **explode**(on-death AoE, **§동결·단일패스**[AoE 사망 미연쇄]·typed elementMultiplier·적 진영만·구조물 파괴 크라운)·**healAura**(periodic 반경 내 아군 **유닛** 회복, maxHp clamp 교환법칙)·**shield**(on-deploy 자신+아군 **유닛** 흡수 실드 **stack**). 세기=`special` 선형 스케일(상수 `battle_config`). 파이프라인: 분리 후 **periodic→교전(실드 흡수)→death-trigger(explode)→제거**. on-deploy는 `_deployFor`. RNG 미사용(결정적). `EffectId`는 `data/models/effect_id.dart`(순수, re-export). 효과 풀 확장(20개)·폭발 연쇄는 미구현(fast-follow).
- 이동/배치(**사이클 D**, 레인 폐기): **CR식 자유 배치**(내 절반 임의 x, `DeployInput`=`Vec2 pos`) + **강 + 다리 2개**(통과 불가 구역, 낙하 아님) + **근접 타깃**(aggro 내 2D 최근접) + **다리 라우팅**(반대편이면 최근접 다리로 우회 후 직행, 강구간 x 하드 클램프=코너컷 금지) + **same-side 교전**(강 건너 공격 X) + **결정적 충돌·분리**(`collision.dart`: 항상 y축 분리로 드리프트 방지, 타워=장애물이나 타깃 중인 적 타워는 예외, 강 코리도 클램프). `Lane` 완전 제거(킹/타워=`isKing`). 충돌 상수는 `battle_config`(예외 추가). **WATCH(수동 검증): 타워 same-side라 강 건너 수동적일 수 있음; 개활지 측면 산개 없음(세로 줄).**
- `features/battle/` (사이클 B 렌더+통합, D 모션, **E 풀 2.5D**, **F 전투 VFX**, **C 효과 VFX**) — `battle_controller.dart`(고정 30Hz timestep + prev/current 보간[스폰즉시·사망드롭] + 입력 라우팅 + `damagedThisStep`/`removedThisStep`/`prevState` + **VFX 신호 순수함수 `attacksBetween`(=실제 발사: 쿨다운 점프, 포커스파이어 과발사 없음)·`damageAmountsBetween`·`healAmountsBetween`(hp 증가분) + 위임 `attacksThisStep`/`damageAmountsThisStep`/`healAmountsThisStep`**, ChangeNotifier), `render/battle_game.dart`(**2.5D**: 깊이정렬 아이콘 빌보드 + 그림자 + HP바 + **강/다리 사다리꼴 + 피격 flash + idle bob[아이콘만,그림자 고정] + 사망 fade 고스트**, **F VFX**: **날아가는 투사체[구조물]+임팩트 스파크 + 근접 windup→strike→recoil(약한 lunge 폐기)+근접 스파크 + 떠오르는 데미지 숫자(-X, HP바 동기)** + **C 효과 VFX: explode 버스트·heal +X(초록)·shield 버블(상태 구동)** — 전부 렌더 전용 상태, 스폰은 sim 틱당 1회 게이트), `render/battle_hud.dart`(에너지·핸드·타이머·크라운, 감당불가 회색), `render/battle_viewport.dart`(**사다리꼴 퍼스펙티브 좌표 단일 소스**: `logicalToScreen`/`screenToLogical` 가역[`p(t)=a·t/(1+(a−1)t)`, `a=farScale`] → 퍼스펙티브에서도 탭 배치 정합 + `scaleAt(y)` 깊이 스케일), `battle_screen.dart`(GameWidget+HUD+결과, 카드탭→필드 임의지점 탭 배치), `unit_adapter.dart`(**OwnedCard→UnitSpec seam**: cardId=id·cost=deckCost·effect=c.effect), `ai_preset.dart`(mockCollection 고정 8장; oc-06 healAura·oc-07 explode·oc-08 shield = 양 덱 등장), `sim/human_commander.dart`(사람=Commander, 틱 스탬프). 홈 "전투 시작"→플레이 가능. **VFX·bob/fade는 전부 렌더 전용 상태(sim·결정성 무관). `EntitySnapshot`은 읽기전용 `targetId`·`attackCooldownTicks`·`shieldHp`·`effect` 노출(sim 동작·결정성 무변경).** 카드별 생성아트는 별도 워크스트림.
- `CardElement`/`elementMultiplier`는 `lib/data/models/card_element.dart`(순수, no flutter)로 분리, `game_models.dart`가 re-export → 기존 사용처 무수정.
- 테스트: 덱 빌더(`deck_logic`·`deck_store`·`deck_builder_screen`) + `test/battle/*`(시뮬 골든·리플레이·순수성 가드 + 어댑터·프리셋·HumanCommander·뷰포트·컨트롤러·HUD·화면 스모크 + `battle_vfx_signals`[attacksBetween 과발사·damageAmountsBetween·healAmountsBetween] + `effects_test`[shield/healAura/explode 트리거·§동결 연쇄없음·typed·교환법칙]). 전체 통과.
- 미구현 탭: 상점, 프로필. 미구현: 효과 풀 확장(20개)·폭발 연쇄(fast-follow), 카드별 생성아트.

## 다음 작업 (우선순위)
1. **효과 풀 확장 + 폭발 연쇄(fast-follow)**: explode/healAura/shield 3개 → 가속/봉인/복사/충전/반사/간파… `EffectId` + `effects.dart` 트리거 함수에 case 추가(시스템 무변경). 폭발 연쇄(서브틱 누적 큐)는 선택. 결정성·purity 불변.
2. **카드별 생성아트(별도 워크스트림)**: 플레이스홀더 아이콘 빌보드 → 카드별 캐릭터 스프라이트/절차 생성. 렌더 전용, sim 무관.
3. 백엔드 인증 → 나머지 도메인(`conversion/rulebook.compute_cost` 구현 완료).
4. 상점/프로필 화면.
> (사이클 D WATCH 후속 후보: 타워 same-side 예외(강 건너 사격)·개활지 측면 산개 — 수동 플레이 판단 후.)

> 참고: 방향 **턴제 → 실시간(CR식)**. 전투 source-of-truth: `docs/battle-phase1-spec.md`. 사이클 A(시뮬)·B(렌더)·D(이동/충돌)·E(2.5D)·F(VFX)·C(효과) 설계·계획: `docs/superpowers/specs|plans/2026-06-17-battle-sim-cycle-a*`, `...-battle-render-cycle-b*`, `2026-06-18-battle-movement-cycle-d*`, `2026-06-18-battle-visual-cycle-e*`, `2026-06-18-battle-vfx-cycle-f*`, `2026-06-18-battle-effects-cycle-c*`. **에너지 페이싱·전투 수치는 사용자가 `sim/battle_config.dart` 핫리로드 직접 튜닝**(테스트는 config 파생이라 무관). **VFX 수치(투사체 속도·스파크·잽 크기·데미지 숫자)는 `render/battle_game.dart` 렌더 상수 핫리로드 튜닝.**
> 덱 빌더 후속(데이터 계층 교체 시): `deckBudget` 중복 계산·`_canAdd` 셀별 재계산은 컬렉션 규모↑ 시 최적화, 단일 덱→다중 덱 확장, 영속화(현재 인메모리). 설계/계획: `docs/superpowers/specs|plans/2026-06-16-deck-builder*`.

## 개발 실행
- 인프라: 루트에서 `docker compose up -d` (postgres+pgvector, redis)
- 백엔드: `cd apps/backend && python -m uvicorn app.main:app --reload` (venv 활성화 후; `python -m` 필수 — 시스템 uvicorn 충돌 회피). 백엔드 테스트는 `DEBUG=false pytest`.
- 백엔드 스키마(Alembic):
  - 최초/새 마이그레이션 pull 후: `docker compose up -d` → `cd apps/backend && alembic upgrade head` → uvicorn.
  - 일상 원샷 초기화(데이터 버림): `cd apps/backend && DEBUG=true python -m app.scripts.reset_db`(drop_all + alembic upgrade head).
  - 증분(데이터 보존): 모델 수정 → `alembic revision --autogenerate -m "..."` → **생성물 리뷰(pgvector/enum/server_default 수동 확인)** → `alembic upgrade head`. downgrade는 dev 편의(prod 롤백 아님).
  - 스키마 진실은 마이그레이션(create_all 은퇴).
- 촬영→카드 파이프라인(A1): `apps/backend/.env`에 `CLAUDE_API_KEY`(필수)·`FAL_KEY`(없으면 stub echo). **A1 캐시 DB: docker compose up → `DEBUG=true python -m app.scripts.reset_db`**(drop + upgrade head, A1 컬럼 반영). 백엔드 테스트 `DEBUG=false pytest`(repo 통합은 `snapforge_test` DB[pgvector]). 모바일은 `flutter run --dart-define=BACKEND_URL=http://<맥LAN/터널>`. 실기기에서 2콜 end-to-end(같은 물체 2회→MISS→HIT) 확인.
- 모바일(시뮬레이터): `cd apps/mobile && flutter run` → hot reload `r`
- 모바일(실기기 카메라 테스트): `flutter run --release -d <device-id>` — 디버그 attach가 iOS 26.5에서 불안정해서(Xcode 최신화 전까지) 릴리즈로 단독 실행해 확인.
