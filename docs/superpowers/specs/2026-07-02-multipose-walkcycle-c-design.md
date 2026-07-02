# 멀티포즈 워크사이클 C (walk) — 본설계

날짜: 2026-07-02
상태: **본설계 (구현 대상)**. 일관성 spike 통과(Kontext walk = go) 후 실제 C 1차.
관련:
- spike 설계/결과: `docs/superpowers/specs/2026-07-01-multipose-consistency-spike-design.md` (VERDICT: C 가능)
- 백로그: `docs/superpowers/specs/2026-06-30-multipose-walkcycle-c-backlog.md` (3블로커·접근표)
- 렌더 B(전신 스프라이트·의사워크): `06e6146` — C의 폴백이자 렌더 재사용 기반
- 컬렉션 영속화: `2e6f44f` — C의 walk 로컬 저장이 확장할 검증된 인프라
- Alembic: `407a3d5` — C의 스키마 변경이 첫 실사용할 마이그레이션 인프라

---

## 1. 목표 · 비목표

**목표**: 촬영한 카드가 전투 필드에서 **이동 중일 때 실제 걷기 포즈(walk 스프라이트)**로 보이게 한다. 정지 시 idle. 생성은 촬영을 막지 않는 **비동기**로, 물체당 1회 캐시.

**비목표 (1차 제외 — 나중)**:
- **다중프레임 워크사이클**(다리 교대 애니메이션). 1차는 idle↔walk **단일 포즈 2장 교체**만.
- attack/기타 포즈, facing/flip(향) — spike에서 부분적, 별도 R&D.
- 인배틀 실시간 폴링(전투 중 walk 즉시 반영).
- ARQ/프로덕션급 잡 큐, 오브젝트 스토리지(1차는 idle과 동형으로 base64 컬럼 + 로컬 파일).

**핵심 원칙**: **C는 B의 강화, B는 항상 폴백.** walk가 없거나(pending/failed/오프라인/미생성) 정지 중이면 idle+bob/sway(렌더 B) 그대로. C는 얹기만 하며 기존 경로를 바꾸지 않는다.

## 2. 배경 · 전제 (spike 검증 결과)

- **Kontext = walk 일관성 O.** `fal-ai/flux-kontext/dev`가 3형태(우유팩/가위/화분)×3seed 모두 같은 크리처로 걷기 포즈 생성(몸체·색·얼굴·부속물 보존). img2img는 부적합(정체성O 포즈X).
- **지연 극변동**: Kontext dev 15s~16분(이상치 3/9). → **포즈 생성은 반드시 비동기.** 촬영-블로킹 UX 불가. idle 카드는 즉시, walk는 백그라운드 생성·캐시.
- 현 백엔드에 **ARQ/Redis/큐/BackgroundTasks 없음** — `generate-art`는 sync HTTP(클라가 await, 120s). 따라서 walk(최대 16분)는 sync 호출 불가 → **서버 BackgroundTask + 클라 폴링** 패턴.
- idle 스프라이트는 이미 **canonical_item에 물체당 1회 캐시**(server) + **로컬 `<id>.png`**(client). walk도 같은 두 곳에 캐시한다(물체당 dedup + 오프라인 렌더).

## 3. 아키텍처 개요 (서버 캐시 + 클라 폴링)

```
[촬영] → recognize/generate-art (기존, 무변경) → idle 카드 즉시 수집
                                                      │
        수집/앱시작 시 canonicalKey 있는 카드에 대해   ▼
클라: POST /cards/generate-pose ──► 백엔드: idle sprite 가드 통과?
                                        ├─ ready  → 즉시 ready 반환(재킥 X)
                                        ├─ pending(신선) → 재킥 X
                                        ├─ pending(stale 20분↑) → 재킥
                                        └─ none/failed → status=pending + walk_requested_at=now
                                                          + BackgroundTask 시작 ──► 즉시 {walkStatus} 반환
                                                                 │ Kontext(idle→walk) → rembg → keep_largest
                                                                 ▼
                                                   canonical_item.walk_sprite_base64 저장 + status=ready
                                                   (예외 시 status=failed)
클라: GET /cards/pose/{key} 폴링(수집 직후 짧게 + 앱 시작 시) ──► ready면 walk bytes 수신
        → CollectionStore가 로컬 저장(`<id>_walk.png`) + OwnedCard.walkArtBytes 세팅 + notify
                                                      │
[전투] battle_game: card.walkArtBytes != null && 이동중 → walk 스프라이트, 아니면 idle+bob/sway
```

**dedup**: walk는 canonical_key 기준 물체당 1회 생성. 같은 물체를 여럿이 찍어도 첫 요청만 생성, 이후 캐시.

## 4. 백엔드

### 4.1 canonical_item 스키마 확장 (첫 실제 Alembic 마이그레이션)

`app/models/canonical_item.py`에 3컬럼 추가(전부 nullable/기본값 — 기존 행 안전):
- `walk_sprite_base64: Optional[str] = Field(default=None)` — 생성된 walk 스프라이트(rembg 후 PNG base64).
- `walk_status: str = Field(default="none")` — `"none" | "pending" | "ready" | "failed"`. **평문 str**(DB enum 아님 — 신규 enum-label 마이그 마찰 회피, backend-migrations-state 결정 정합). 상수는 `app/services/pose_pipeline.py`에 `WALK_NONE/PENDING/READY/FAILED`.
- `walk_requested_at: Optional[datetime] = Field(default=None)` — pending 진입 시각(stale 복구 판정용).

**마이그레이션 절차(Alembic 인프라 첫 실사용)**: 모델 수정 → `alembic revision --autogenerate -m "add walk pose columns to canonical_item"` → **수동 리뷰**(autogenerate가 pgvector Vector·enum 라벨·server_default를 자주 틀림 — 새 컬럼만 add_column인지 확인, 기존 enum/Vector 건드리지 않는지 확인) → `alembic upgrade head`. drift 가드(`test_no_drift`)는 마이그 후 그린이어야 하고, 신규 DB enum 없으니 enum-label 가드 무변경.

### 4.2 fal_gen: walk 생성 (Kontext)

`app/integrations/fal_gen.py`에 순수 함수 추가(기존 t2i `generate`와 병존):
```
async def generate_walk(idle_png: bytes, *, seed: int = 1) -> bytes
```
- spike 검증 파라미터: `fal-ai/flux-kontext/dev`, `image_url`(idle 업로드) + walk 지시 프롬프트(spike의 `WALK_INSTR`: "Keep this creature identical … Change only the pose to a clear walking pose, mid-stride, legs apart. Plain background."), `num_inference_steps=28`, `guidance_scale=2.5`, `seed`.
- idle 업로드: spike의 `upload_image`(fal_client.upload_async → data_uri 폴백) 패턴을 정식 함수로.
- 반환은 **rembg 전 raw**. rembg/keep_largest는 파이프라인에서(idle 경로와 동형).
- FAL_KEY 없으면 기존 stub 규약과 동일하게 처리(개발 편의) — stub은 idle을 그대로 echo(walk 생성 스킵 표시).

### 4.3 POST /cards/generate-pose (킥 + BackgroundTask)

`app/routers/cards.py` + `app/services/pose_pipeline.py`(신규, 순수 로직 분리).

요청: `{ "canonicalKey": "<slug>" }`. 응답: `{ "walkStatus": "<none|pending|ready|failed>" }`.

로직(`pose_pipeline.decide_kick(item, now) -> bool`로 순수 분리 → 테스트 용이):
1. canonical_key로 `canonical_item` 조회. 없으면 404.
2. **idle 가드**: `item.sprite_base64` 없으면(null) → 킥 안 함, `walk_status`(그대로 none) 반환. (degraded idle은 허용 — Kontext가 정체성 보존.)
3. `walk_status == "ready"` → 즉시 ready 반환(재킥 X).
4. `walk_status == "pending"`:
   - `walk_requested_at`이 있고 `now - walk_requested_at < STALE_THRESHOLD`(20분) → **신선**, 재킥 X, pending 반환.
   - 경과 20분↑(서버 재시작 등으로 태스크 유실 추정) → **stale**, 재킥 진행(아래 5로).
5. 킥: `walk_status="pending"`, `walk_requested_at=now` 저장(커밋) → `BackgroundTask(_run_walk_generation, key)` 등록 → `{walkStatus:"pending"}` 반환.

BackgroundTask `_run_walk_generation(key)`(자체 DB 세션 획득):
- item 재조회 → idle sprite 디코드 → `fal_gen.generate_walk` → `fal_bg.remove_background` → `keep_largest_in_sprite` → `walk_sprite_base64` 저장 + `walk_status="ready"`.
- 예외 시 `walk_status="failed"`(+ 로그). failed는 다음 generate-pose 호출에서 재킥 허용(4의 none/failed 분기).

`STALE_THRESHOLD = timedelta(minutes=20)` (Kontext 최대 16분 + 여유). 상수는 `pose_pipeline`.

### 4.4 GET /cards/pose/{key} (폴링)

응답: `{ "walkStatus": "...", "walkSpriteBase64": <str|null> }`. ready일 때만 walkSpriteBase64 채움. 클라가 이걸 폴링해 ready면 내려받는다. (idle 카드 payload는 무변경 — walk는 별도 엔드포인트로 분리해 기존 recognize/generate-art 응답 스키마를 건드리지 않음.)

## 5. 클라이언트

### 5.1 OwnedCard.walkArtBytes + 직렬화

`lib/data/models/game_models.dart`(또는 OwnedCard 정의처): `final Uint8List? walkArtBytes;`(기본 null). `copyWith`에 추가. `toJson`/`fromJson`은 **파일 참조 방식**(idle `artBytes`가 `<id>.png`인 것과 동형) — JSON엔 walk 유무 플래그만, 바이트는 `<id>_walk.png`. **후방호환**: 구 JSON(walk 필드 없음) → walkArtBytes null.

### 5.2 card_gen_service: 네트워크 2함수

`lib/data/card_gen_service.dart`:
- `Future<String> requestWalkPose(String canonicalKey)` — POST `/cards/generate-pose`, 반환 walkStatus.
- `Future<Uint8List?> pollWalkPose(String canonicalKey)` — GET `/cards/pose/{key}`, ready면 walkSpriteBase64 디코드해 반환, 아니면 null.
- 둘 다 실패(네트워크/타임아웃) 시 throw 대신 안전값(빈 status/null) — 촬영·전투 절대 안 막음.

### 5.3 CollectionStore 오케스트레이션

`lib/data/collection_store.dart`가 소유(카드+영속화+notify 단일 소유자):
- **수집 후**(`add`): 카드에 `canonicalKey` 있고 `walkArtBytes==null`이면 `_ensureWalk(card)` 발사(비블로킹, no-throw).
- **init 시**: 로드된 카드 중 `canonicalKey` 있고 walkArtBytes==null인 것들에 `_ensureWalk` 재개(다음 세션 폴).
- `_ensureWalk(card)`: `requestWalkPose` → 짧은 폴링 루프(상한 N회·간격, 예: 즉시/3s/10s… 몇 회 후 중단) `pollWalkPose` → ready bytes면 로컬 저장(repo) + 카드 walkArtBytes 세팅 + `notifyListeners`. 상한 내 미완료면 조용히 종료(다음 앱 시작 init에서 재개).
- **중복 방지**: 진행 중 canonicalKey 집합으로 동시 `_ensureWalk` 가드.

### 5.4 LocalCollectionRepository 확장 (검증된 영속화에 순수 추가)

`lib/data/local_collection_repository.dart`:
- `addWalk(String id, Uint8List walkBytes)` — `<id>_walk.png` 원자적 쓰기(.tmp→rename, 기존 Future체인 직렬화 재사용). `_safeId` 가드 적용.
- load 시 `<id>_walk.png` 존재하면 하이드레이트해 walkArtBytes 채움.
- removeCaptured가 `<id>_walk.png`도 함께 삭제(고아 방지).
- **⚠️ idle 경로 무변경**: walk는 추가 파일·추가 필드일 뿐. 기존 idle 저장/로드/삭제 로직은 손대지 않는다.

## 6. 렌더 (field-B 재사용)

`lib/features/battle/render/battle_game.dart`:
- **이동 판정**: 렌더 B가 이미 쓰는 prev/current 위치 변위(`_kMoveEps`) 재사용.
- **스왑**: `card.walkArtBytes != null && moving` → walk 스프라이트 그림. 아니면 idle + bob/sway(렌더 B 그대로).
- walk 이미지도 `_artCache`에 cardId+포즈 키로 1회 디코드(프레임당 디코드 금지, `onRemove` dispose) — idle 캐시와 동형.
- walk는 이미 걷는 포즈라 sway 최소/생략, bob은 유지 가능(렌더 상수). **단일 포즈 교체**(다중프레임 애니메이션 아님).
- **렌더 전용**: sim·결정성·골든 무변경. walkArtBytes 없으면 렌더 B 경로 그대로(회귀 없음).

## 7. 실패 · 지연 · 기대관리

- **walk는 즉시 아님.** 생성이 15s~16분 변동이라, 촬영 직후 첫 전투는 **idle+bob/sway**로 싸운다. walk는 생성 완료+로컬 다운로드 후 보이며 **주로 다음 세션부터** 반영된다(빠른 생성이면 같은 세션 후속 전투에서 뜰 수도 있으나 보장 아님). **인배틀 실시간 폴링은 1차 비목표.**
- **폴백 계층**: walk pending/failed/오프라인/미생성/canonicalKey 없음 → 전부 idle+bob/sway(렌더 B). 촬영·수집·전투를 절대 막지 않는다.
- **stale-pending 복구**: 서버 재시작으로 BackgroundTask가 유실돼 status가 pending에 갇혀도, 20분↑ 경과 시 다음 generate-pose가 재킥(§4.3-4). dev uvicorn 잦은 재기동 대응.
- **failed 재시도**: failed 상태는 다음 generate-pose에서 재킥 허용(§4.3-4). 클라 init/수집 시 재요청으로 자연 재시도.

## 8. 테스트

**백엔드**:
- `pose_pipeline.decide_kick` 순수 단위: none→킥 / ready→노킥 / pending 신선→노킥 / pending stale(20분↑)→킥 / idle sprite null→노킥 / failed→킥.
- `generate_walk`(fal mock): Kontext 호출 인자(모델·steps·guidance·seed·image_url) + rembg 경로.
- 엔드포인트(mock BackgroundTask): generate-pose가 상태 전이(none→pending, walk_requested_at 세팅) + dedup(pending 재호출 노킥) + idle 없으면 404 아님·none 반환 + 404(없는 key). GET pose(ready면 sprite 포함, 아니면 null).
- 마이그레이션: walk 3컬럼 생성 확인 + `test_no_drift` 그린 + enum-label 가드 무변경 + add_column 데이터보존(기존 canonical 행 유지).

**클라**:
- `LocalCollectionRepository` **회귀+신규**: 기존 idle round-trip 그대로 그린(회귀) + 구 JSON(walk 필드 없음)→walkArtBytes null 무크래시(후방호환) + walk round-trip(addWalk→load 하이드레이트) + removeCaptured가 `<id>_walk.png`도 삭제 + `_safeId` walk 경로 가드.
- `card_gen_service`: requestWalkPose/pollWalkPose(fake http) 파싱·실패 안전값.
- `CollectionStore._ensureWalk`(fake repo+service): ready면 walkArtBytes 세팅+저장+notify / 미완료면 조용히 종료 / 중복 가드.
- 렌더 스왑 순수 로직: moving+walkArtBytes→walk, else idle(가능하면 순수 헬퍼로 분리해 위젯 없이).
- **field-B·기존 전투/영속화 테스트 전부 그린 유지**(회귀).

## 9. 구현 순서 · 레이어 게이트 (plan 입력)

멀티레이어라 plan ~7-9 태스크. **레이어 순서로 쌓되, 각 레이어 완료 시 그 이전 테스트가 전부 그린**이어야 다음 레이어 진입:
1. **마이그레이션 레이어**: 모델 3컬럼 + Alembic autogenerate+리뷰 + drift/enum-label 가드 그린. (스키마만; 기존 백엔드 그린.)
2. **백엔드 레이어**: `generate_walk`(fal) → `pose_pipeline`(순수 decide_kick) → generate-pose/pose 엔드포인트 + BackgroundTask. (기존 백엔드+마이그 그린.)
3. **클라 레이어**: OwnedCard.walkArtBytes+직렬화 → card_gen_service 2함수 → **LocalCollectionRepository 확장(⚠️ 두꺼운 회귀 테스트)** → CollectionStore 오케스트레이션. (기존 클라+영속화 그린.)
4. **렌더 레이어**: battle_game 스왑. (기존 field-B·전투 그린.)

특히 **레이어3의 영속화 확장 태스크**는 검증된 코드(2e6f44f)를 건드리므로 **기존 idle 경로 회귀 테스트를 두껍게**(idle round-trip·후방호환·삭제) 두고, walk는 순수 추가임을 테스트로 못박는다.

## 10. 규모 · 비목표 재확인

- **규모**: 백엔드(마이그+Kontext+엔드포인트+BackgroundTask) + 클라(직렬화+폴링+영속화확장+오케스트레이션) + 렌더(스왑). collection-persistence보다 큼. 단일 기능(walk 포즈)이라 spec 1개, plan은 레이어 4·태스크 ~7-9.
- **1차 비목표(재확인)**: 다중프레임 워크사이클, attack/facing, 인배틀 실시간 폴링, ARQ/프로덕션 큐, 오브젝트 스토리지. 전부 후속.
- **불변 보장**: 렌더·sim 결정성/골든 무변경(walk는 렌더 전용 추가). 기존 idle 파이프라인·영속화 경로 무변경(walk는 순수 추가). 신규 DB enum 없음.
