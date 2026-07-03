# Attack 포즈 fast-follow Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** 전투 공격 순간 attack 포즈 스왑(walk의 fast-follow). walk 파이프라인을 포즈-일반화(옵션 B)해 attack을 두 번째 포즈로 얹고, 병종별 프롬프트·공통 attack 포즈 창·생성중 인디케이터 추가.

**Architecture:** 옵션 B = 코드 일반화(`PosePipeline(kind)`) + DB per-pose 컬럼(`attack_*` 3컬럼, walk 무변경) + **wire per-pose 유지(walkStatus 리네임 X)**. 리팩터 T(walk 동작 불변 증명=기존 walk 테스트 무수정 그린)와 attack 추가 T를 분리. 렌더/인디케이터는 렌더 전용(sim/골든 무관).

**Tech Stack:** FastAPI+SQLModel+Alembic, Flutter/Dart+Flame, fal.ai Kontext img2img.

## Global Constraints

- **스테이징 명시적 파일만.** `git add -A` 금지. `apps/mobile/lib/data/card_gen_service.dart` 터널 URL 미커밋 유지(이 플랜은 이 파일 무접촉).
- **⚠️ 리팩터 게이트(회귀 방지 핵심):** 리팩터 T(T2 백엔드·T4 클라)는 **기존 walk 테스트를 한 줄도 고치지 않고 전부 그린** = walk 동작 byte 불변 증명. 테스트를 고쳐야 통과하면 리팩터가 아니라 동작 변경 → BLOCKED 보고. attack은 **별도 T(T3·T5)**에서만 추가.
- **wire per-pose 유지:** API 응답 필드 리네임 금지. walk=`{walkStatus, walkSpriteBase64}`(무변경), attack=`{attackStatus, attackSpriteBase64}`(병렬). 코드는 generic(kind), wire/컬럼은 per-pose.
- **골든/sim 불변:** attack 없는 카드(preset 전부)는 현행 렌더 그대로 → 기존 battle 골든 byte-identical. RNG 0.
- **후방호환 3층:** attack_* nullable NULL≡준비전 / 구 canonical→init 재개가 attack 킥 / 구 JSON attackArtBytes 없음→null. schemaVersion 유지.
- **테스트:** 백엔드 `cd apps/backend && DEBUG=false pytest`. 클라 `cd apps/mobile && flutter test`.

---

## 파일 구조
**백엔드:** `app/models/canonical_item.py`(attack_* 컬럼+POSE 상수) · `alembic/versions/<hash>_add_attack_pose_columns.py`(신규) · `app/services/pose_pipeline.py`(kind 일반화) · `app/services/canonical_repo.py`(set_pose_*) · `app/integrations/fal_gen.py`(generate_pose+attack 프롬프트) · `app/routers/cards.py`(kind 파라미터).
**클라:** `lib/data/walk_pose_service.dart`(PoseClient 일반화) · `lib/data/collection_store.dart`(ensurePose) · `lib/data/local_collection_repository.dart`(addPose/_poseFile) · `lib/data/models/game_models.dart`(attackArtBytes + motionPending 헬퍼) · `lib/features/battle/render/battle_game.dart`(_attackCache·_attackPose·스왑) · `lib/features/battle/render/pose_select.dart`(attackPoseOn) · 인디케이터 위젯(card_widgets/타일/상세).

**레이어 게이트:** T1 마이그 → T2 백엔드 리팩터 → T3 백엔드 attack → T4 클라 리팩터 → T5 클라 attack → T6 렌더 → T7 인디케이터.

---

## Task 1: canonical_item attack_* 컬럼 + POSE 상수 (Alembic 네 번째 실전)

**Files:** Modify `apps/backend/app/models/canonical_item.py`; Create `apps/backend/alembic/versions/<hash>_add_attack_pose_columns.py`; Test `apps/backend/tests/test_migrations.py`(기존 가드).

**Interfaces:** Produces `canonical_item.attack_sprite_base64/attack_status/attack_requested_at`(전부 nullable, NULL≡준비전); 상수 `POSE_WALK="walk"`·`POSE_ATTACK="attack"`.

- [ ] **Step 1: 컬럼 + 상수** — `canonical_item.py`, walk 컬럼(`walk_status` 등) 바로 아래 + WALK_* 상수 근처:
```python
    attack_sprite_base64: Optional[str] = Field(default=None)
    attack_status: Optional[str] = Field(default=None, nullable=True)  # None ≡ 준비전
    attack_requested_at: Optional[datetime] = Field(default=None, nullable=True)
```
```python
# (WALK_* 상수 근처 모듈스코프)
POSE_WALK = "walk"
POSE_ATTACK = "attack"
```
- [ ] **Step 2: autogenerate** — Run: `cd apps/backend && alembic revision --autogenerate -m "add attack pose columns"`. Expected: `<hash>_add_attack_pose_columns.py` 생성, down_revision=`ef0c5a367f9c`(attack_type 마이그).
- [ ] **Step 3: 리뷰** — 생성물이 `op.add_column('canonical_item', ...)` **3개만**(attack_sprite_base64/attack_status/attack_requested_at), 다른 컬럼·enum·Vector·타테이블 노이즈 0. `import sqlmodel` 필요 시 추가(baseline). server_default 없음(nullable). downgrade=drop 3컬럼 대칭.
- [ ] **Step 4: 적용 + 드리프트** — Run: `DEBUG=true python -m app.scripts.reset_db && DEBUG=false pytest tests/test_migrations.py -v`. Expected: reset 완료; drift+enum-label 가드 PASS.
- [ ] **Step 5: 전체 그린 + 커밋** — Run: `DEBUG=false pytest -q`.
```bash
git add apps/backend/app/models/canonical_item.py apps/backend/alembic/versions/<hash>_add_attack_pose_columns.py
git commit -m "feat(pose): canonical_item attack_* 3컬럼(nullable·NULL≡준비전) + POSE_WALK/ATTACK 상수 + Alembic 네 번째 실전"
```

---

## Task 2: 백엔드 pose_pipeline generic화 (리팩터 T — walk 동작 불변)

**Files:** Modify `apps/backend/app/services/pose_pipeline.py`·`app/services/canonical_repo.py`·`app/integrations/fal_gen.py`·`app/routers/cards.py`·`app/schemas/card.py`; Test: 기존 `tests/test_pose_pipeline.py`·`test_pose_generation.py`·`test_pose_router.py`(**무수정**).

**Interfaces:**
- Consumes: `POSE_WALK`(T1); 기존 `decide_kick`·`set_walk_*`·`generate_walk`.
- Produces: `_POSE_COLUMNS` 매핑; `request_pose(session, item, kind, background, now)->str`; `_do_pose_generation(session, item, kind)`; `run_pose_generation(key, kind)`; `canonical_repo.set_pose_pending(session, item, kind, now)`·`set_pose_result(session, item, kind, sprite, status)`; `fal_gen.generate_pose(kind, idle_png, attack_type, *, seed=1)`(현재 walk만); 엔드포인트 `kind` 파라미터(기본 walk).

> ⚠️ **리팩터 게이트:** 기존 walk 테스트 3파일을 **한 줄도 고치지 않고** 전부 그린이어야 함. 이는 walk 경로(kind 기본=walk·wire walkStatus·컬럼 walk_*)가 byte 불변임을 증명. 고쳐야 통과하면 STOP·BLOCKED.

- [ ] **Step 1: 컬럼 매핑** — `canonical_repo.py`(또는 pose_pipeline)에 kind→컬럼 매핑:
```python
_POSE_COLUMNS = {
    "walk":   ("walk_status", "walk_sprite_base64", "walk_requested_at"),
    "attack": ("attack_status", "attack_sprite_base64", "attack_requested_at"),
}
```
- [ ] **Step 2: canonical_repo set_pose_* (set_walk_* 대체)** — `set_walk_pending`/`set_walk_result`를 kind 파라미터화:
```python
async def set_pose_pending(session, item, kind: str, now) -> None:
    status_c, _, req_c = _POSE_COLUMNS[kind]
    setattr(item, status_c, "pending")
    setattr(item, req_c, now.replace(tzinfo=None) if now.tzinfo else now)
    session.add(item); await session.commit()

async def set_pose_result(session, item, kind: str, sprite_b64, status: str) -> None:
    status_c, sprite_c, _ = _POSE_COLUMNS[kind]
    setattr(item, sprite_c, sprite_b64); setattr(item, status_c, status)
    session.add(item); await session.commit()
```
(기존 set_walk_pending/result 호출부는 set_pose_*(..., "walk", ...)로 교체. 또는 set_walk_*를 얇은 위임 래퍼로 남겨 무변경 최소화 — 구현자 판단, 단 walk 테스트가 set_walk_*를 직접 호출하면 래퍼 유지.)
- [ ] **Step 3: fal_gen.generate_pose (generate_walk 일반화)** — 프롬프트 리졸버(현재 walk만):
```python
def _pose_instr(kind: str, attack_type: Optional[str]) -> str:
    if kind == "walk":
        return WALK_INSTR
    raise ValueError(f"unknown pose kind {kind}")  # attack은 T3에서

async def generate_pose(kind: str, idle_png: bytes, attack_type=None, *, seed: int = 1) -> bytes:
    image_url = await _upload_png(idle_png)
    instr = _pose_instr(kind, attack_type)
    r = await fal_client.run_async(KONTEXT_MODEL, arguments=_pose_args(image_url, instr, seed=seed))
    ...
```
`generate_walk`는 `return await generate_pose("walk", idle_png, seed=seed)` 위임(기존 호출·테스트 무변경).
- [ ] **Step 4: pose_pipeline kind 파라미터화** — `_do_walk_generation`→`_do_pose_generation(session, item, kind)`(idle→generate_pose(kind, idle, item.attack_type)→rembg→set_pose_result(kind)), `run_walk_generation`→`run_pose_generation(key, kind)`, `request_walk`→`request_pose(session, item, kind, background, now)`(kind→컬럼으로 status/requested 읽기, decide_kick, set_pose_pending(kind), run_pose_generation(kind, key) 킥). `request_walk`는 `request_pose(..., "walk", ...)` 위임 래퍼로 남겨 엔드포인트/테스트 무변경.
- [ ] **Step 5: 엔드포인트 kind (wire per-pose)** — `schemas/card.py`: `GeneratePoseInput`에 `kind: str = "walk"` 추가(가산). `cards.py`: `generate_pose`가 `request_pose(session, item, body.kind, ...)` 호출. `get_pose`에 `kind: str = "walk"` 쿼리 추가 → kind→컬럼으로 status/sprite 선택. **응답 필드는 walk일 때 `{walkStatus, walkSpriteBase64}`(무변경)·attack일 때 `{attackStatus, attackSpriteBase64}`** — kind별 응답 스키마(walk=기존 WalkStatusResponse/PosePayload, attack용은 T3). walk 요청(kind 생략)은 기본 walk → 응답 무변경.
- [ ] **Step 6: ⚠️ 리팩터 게이트 실행** — Run: `DEBUG=false pytest tests/test_pose_pipeline.py tests/test_pose_generation.py tests/test_pose_router.py -v`. Expected: **전부 PASS, 테스트 파일 무수정**(`git status`로 테스트 파일 modified 아님 확인). 이게 walk 동작 불변 증명.
- [ ] **Step 7: 전체 그린 + 커밋** — Run: `DEBUG=false pytest -q`.
```bash
git add apps/backend/app/services/pose_pipeline.py apps/backend/app/services/canonical_repo.py apps/backend/app/integrations/fal_gen.py apps/backend/app/routers/cards.py apps/backend/app/schemas/card.py
git commit -m "refactor(pose): pose_pipeline kind 일반화(request_pose/_do_pose_generation/set_pose_*·_POSE_COLUMNS·generate_pose) — walk wire/테스트 무변경(동작 불변 게이트)"
```

---

## Task 3: 백엔드 attack 프롬프트 + kind=attack (신기능 T)

**Files:** Modify `apps/backend/app/integrations/fal_gen.py`·`app/schemas/card.py`·`app/routers/cards.py`; Test `apps/backend/tests/test_pose_generation.py`(attack 추가)·`test_pose_router.py`(attack).

**Interfaces:** Consumes `generate_pose`·`request_pose`·`_POSE_COLUMNS`(T2), `attack_type`(canonical). Produces attack 프롬프트 분기; attack 응답 `{attackStatus, attackSpriteBase64}`.

- [ ] **Step 1: attack 프롬프트 실패 테스트** — `test_pose_generation.py`(async): kind="attack"·attack_type="melee"/"ranged"로 `_do_pose_generation` 시 generate_pose가 병종별 프롬프트를 받는지(monkeypatch로 generate_pose 캡처, attack_type 전달 확인) + attack_* 캐시(set_pose_result("attack")).
```python
async def test_attack_pose_melee_prompt_and_cache(session, monkeypatch):
    item = await _seed(session, idle=base64.standard_b64encode(b"idle").decode())
    item.attack_type = "melee"; await ... commit
    captured = {}
    async def fake_gen(kind, idle, attack_type=None, *, seed=1):
        captured['kind']=kind; captured['at']=attack_type; return b"raw"
    monkeypatch.setattr(pose_pipeline.fal_gen, "generate_pose", fake_gen)
    monkeypatch.setattr(pose_pipeline.fal_bg, "remove_background", lambda b: b)  # async 맞춰
    monkeypatch.setattr(pose_pipeline, "keep_largest_in_sprite", lambda b: b)
    await pose_pipeline._do_pose_generation(session, item, "attack")
    assert captured['kind']=="attack" and captured['at']=="melee"
    got = await repo.get_by_key(session, "banana")
    assert got.attack_status == "ready"
```
- [ ] **Step 2: 실패 확인** — `DEBUG=false pytest tests/test_pose_generation.py -k attack -v` → FAIL(_pose_instr가 attack에 ValueError).
- [ ] **Step 3: attack 프롬프트 구현** — `fal_gen.py`:
```python
ATTACK_MELEE_INSTR = ("... mid-attack, lunging forward with a melee strike, aggressive pose, "
                      "same creature identity, transparent background")
ATTACK_RANGED_INSTR = ("... mid-attack, firing/projecting a ranged attack forward, aiming pose, "
                       "same creature identity, transparent background")
```
`_pose_instr`에 attack 분기: `if kind=="attack": return ATTACK_RANGED_INSTR if attack_type=="ranged" else ATTACK_MELEE_INSTR`.
- [ ] **Step 4: 통과 확인** — `pytest tests/test_pose_generation.py -k attack -v` → PASS.
- [ ] **Step 5: attack 엔드포인트 응답** — `schemas/card.py`: attack용 `AttackPosePayload{attackStatus: str, attackSpriteBase64: Optional[str]}`(+ generate 응답이 walk/attack 공통이면 status만; per-pose 필드 유지 위해 attack 전용). `cards.py get_pose`가 kind=="attack"이면 attack 필드로 응답. `test_pose_router.py`: kind=attack GET → attackStatus/attackSpriteBase64.
- [ ] **Step 6: 전체 그린 + 커밋** — `DEBUG=false pytest -q`.
```bash
git add apps/backend/app/integrations/fal_gen.py apps/backend/app/schemas/card.py apps/backend/app/routers/cards.py apps/backend/tests/test_pose_generation.py apps/backend/tests/test_pose_router.py
git commit -m "feat(pose): attack 포즈 병종 프롬프트(melee lunge/ranged shoot) + kind=attack 엔드포인트(attackStatus wire)"
```

---

## Task 4: 클라 pose service generic화 (리팩터 T — walk 동작 불변)

**Files:** Modify `apps/mobile/lib/data/walk_pose_service.dart`·`collection_store.dart`·`local_collection_repository.dart`; Test: 기존 `test/data/walk_pose_service_test.dart`·`collection_store_walk_test.dart`·`local_collection_repository_test.dart`(**무수정**).

**Interfaces:** Produces `PoseClient.requestPose(kind, key)`·`pollPose(kind, key)`(per-pose 파서); `CollectionStore.ensurePose(kind, card)`; `LocalCollectionRepository.addPose(kind, id, bytes)`·`_poseFile(id, kind)`.

> ⚠️ **리팩터 게이트:** 기존 walk 클라 테스트 3파일 **무수정 전부 그린** = walk 동작 불변. walk 파서/필드(`walkStatus`/`walkSpriteBase64`) 무변경.

- [ ] **Step 1: PoseClient 일반화** — `walk_pose_service.dart`: `WalkPoseClient`→`PoseClient{requestPose(String kind, String key), pollPose(String kind, String key)}`. HTTP에 kind 파라미터(POST body `{canonicalKey, kind}`, GET `?kind=`). **per-pose 파서 유지**: kind별 필드명(`'${kind}Status'`/`'${kind}SpriteBase64'`) 읽기 — walk는 `walkStatus`(무변경). 기존 `parseWalkStatus`/`parseWalkSprite`는 남기거나 `parsePoseStatus(j, kind)`로 일반화하되 walk 필드명 그대로. `requestWalk`/`pollWalk`는 requestPose("walk",...) 위임 래퍼로 남겨 기존 테스트 무변경.
- [ ] **Step 2: ensurePose 일반화** — `collection_store.dart`: `ensureWalk`→`ensurePose(String kind, OwnedCard card)`, `_walkInFlight`→`_poseInFlight` 키를 `"$kind:${card.id}"`, `_runEnsureWalk`→`_runEnsurePose(kind, card)`, `_applyWalk`→`_applyPose(kind, id, bytes)`(kind별 OwnedCard 필드 copyWith·addPose(kind) 저장). `ensureWalk`는 ensurePose("walk",...) 위임 래퍼. `add()`·`init()`의 walk 트리거는 ensurePose("walk",...)로(무변경 동작).
- [ ] **Step 3: addPose 일반화** — `local_collection_repository.dart`: `_walkFile(id)`→`_poseFile(id, kind)`(`$id.$kind.png`), `addWalk`→`addPose(kind, id, bytes)`, `_readFromDisk`가 walk 파일 하이드레이트하던 걸 kind 루프(walk만 지금). `addWalk`/`_walkFile`은 위임 래퍼(`$id.walk.png` 경로 불변).
- [ ] **Step 4: ⚠️ 리팩터 게이트** — Run: `flutter test test/data/walk_pose_service_test.dart test/data/collection_store_walk_test.dart test/data/local_collection_repository_test.dart`. Expected: **전부 PASS·테스트 무수정**(git status). walk 동작 불변.
- [ ] **Step 5: 전체 data 그린 + 커밋** — Run: `flutter test test/data/`.
```bash
git add apps/mobile/lib/data/walk_pose_service.dart apps/mobile/lib/data/collection_store.dart apps/mobile/lib/data/local_collection_repository.dart
git commit -m "refactor(pose): 클라 pose service kind 일반화(PoseClient.requestPose/pollPose·ensurePose·addPose·_poseFile) — walk 파서/테스트 무변경(게이트)"
```

---

## Task 5: 클라 attack 포즈 (신기능 T)

**Files:** Modify `apps/mobile/lib/data/models/game_models.dart`·`collection_store.dart`·`local_collection_repository.dart`; Test `test/data/owned_card_attack_pose_test.dart`(신규)·기존 store/repo.

**Interfaces:** Consumes `ensurePose`·`addPose`·`_poseFile`(T4). Produces `OwnedCard.attackArtBytes`(기본 null)+copyWith+fromJson; attack 파일 `<id>.attack.png` 하이드레이트; init/add가 attack ensurePose 트리거.

- [ ] **Step 1: attackArtBytes 실패 테스트** — `owned_card_attack_pose_test.dart`: 기본 null / copyWith(attackArtBytes) 세팅·나머지 보존 / fromJson(attackArtBytes 파라미터) / toJson에 attack 키 없음(파일 관리·walk 동형).
- [ ] **Step 2: OwnedCard 확장** — `game_models.dart`: `final Uint8List? attackArtBytes;`(walkArtBytes 아래) + 생성자 + copyWith(`attackArtBytes: attackArtBytes ?? this.attackArtBytes`, **모든 필드 보존**) + fromJson 파라미터 `{Uint8List? attackArtBytes}`. toJson 무변경.
- [ ] **Step 3: repo attack 하이드레이트** — `local_collection_repository.dart`: `_readFromDisk`가 `_poseFile(id, "attack")`도 읽어 `OwnedCard.fromJson(map, artBytes:, walkArtBytes:, attackArtBytes:)`. `_applyPose("attack",...)`가 addPose("attack",...) 저장.
- [ ] **Step 4: init/add attack 트리거** — `collection_store.dart`: `add()`에 `ensurePose("attack", card)` 추가(walk 옆), `init()` 재개 루프가 `if (c.attackArtBytes == null) ensurePose("attack", c)`도(walk와 나란히).
- [ ] **Step 5: 통과 + 회귀 + 커밋** — Run: `flutter test test/data/`(신규 + 기존 walk/persist 그린).
```bash
git add apps/mobile/lib/data/models/game_models.dart apps/mobile/lib/data/collection_store.dart apps/mobile/lib/data/local_collection_repository.dart apps/mobile/test/data/owned_card_attack_pose_test.dart
git commit -m "feat(pose): OwnedCard.attackArtBytes + <id>.attack.png 하이드레이트 + init/add attack ensurePose 트리거(walk 나란히)"
```

---

## Task 6: 렌더 attack 포즈 스왑 (렌더 전용·골든 불변)

**Files:** Modify `apps/mobile/lib/features/battle/render/battle_game.dart`·`render/pose_select.dart`; Test `test/battle/pose_select_test.dart`(attackPoseOn)·기존 battle(골든 무변경).

**Interfaces:** Consumes `OwnedCard.attackArtBytes`(T5)·`attacksThisStep`·`_Strike`. Produces `_attackCache`·`_attackPose[id]` 창·순수 `attackPoseOn`.

- [ ] **Step 1: attackPoseOn 순수 헬퍼 실패 테스트** — `pose_select_test.dart`: `attackPoseOn(active: bool, hasAttack: bool)` — active&&hasAttack→true, 아니면 false.
- [ ] **Step 2: 구현** — `pose_select.dart`: `bool attackPoseOn({required bool active, required bool hasAttack}) => active && hasAttack;` GREEN.
- [ ] **Step 3: _attackCache + 디코드** — `battle_game.dart`: `_walkCache` 옆 `final Map<String, ui.Image> _attackCache = {};`. onLoad walk 디코드 루프에 attack 디코드 추가(`c.attackArtBytes`, 자체 try/catch). onRemove에 _attackCache dispose+clear.
- [ ] **Step 4: _attackPose 공통 창** — `battle_game.dart`: `final Map<int, _AttackPose> _attackPose = {};` + `class _AttackPose { static const double duration = 0.26; double age = 0; }`. 공격 VFX 루프(비구조물)에서 **병종 무관** `_attackPose[ev.attackerId] = _AttackPose();`(근접의 `_strikes[..]=_Strike()` 옆·원거리도). 매 프레임 age+=dt, duration 넘으면 제거.
- [ ] **Step 5: 포즈 스왑 + lunge ×0.4** — 유닛 렌더 poseImg 자리(`final poseImg = onWalkFrame ? walkArt : (art ?? walkArt);`):
```dart
final attackArt = card != null ? _attackCache[card.id] : null;
final ap = _attackPose[e.id];
final onAttackPose = attackPoseOn(
    active: ap != null && ap.age / _AttackPose.duration < 0.5, hasAttack: attackArt != null);
final poseImg = onAttackPose ? attackArt : (onWalkFrame ? walkArt : (art ?? walkArt));
```
근접 strike 오프셋 적용부: attackArt 표시(onAttackPose) 중이면 오프셋 ×`_kAttackPoseLungeScale`(상단 상수 `const double _kAttackPoseLungeScale = 0.4;`).
- [ ] **Step 6: 골든 불변 + 커밋** — Run: `flutter test test/battle/`. Expected: attackPoseOn 테스트 + **기존 골든/리플레이/vfx 전부 그린**(preset 카드 attackArtBytes 없음→onAttackPose 항상 false→현행 경로 byte-identical, git status 골든 무수정). `flutter analyze` clean.
```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart apps/mobile/lib/features/battle/render/pose_select.dart apps/mobile/test/battle/pose_select_test.dart
git commit -m "feat(pose): 렌더 attack 포즈 스왑(_attackPose 공통창·병종무관·_attackCache·근접 lunge×0.4) — 폴백 불변·골든 byte-identical"
```

---

## Task 7: 생성중 인디케이터 (타일 집계 + 상세 포즈별)

**Files:** Modify `apps/mobile/lib/data/models/game_models.dart`(헬퍼)·`lib/shared/card_widgets.dart`(뱃지)·`lib/features/collection/collection_screen.dart`·`lib/features/deck/deck_builder_screen.dart`·`lib/features/collection/card_detail_screen.dart`; Test `test/data/motion_pending_test.dart`(신규).

**Interfaces:** Consumes `OwnedCard.walkArtBytes/attackArtBytes/canonicalKey`. Produces 순수 `motionPending(card)`·`poseReady(card, kind)`; 타일 집계 뱃지·상세 포즈별.

- [ ] **Step 1: 순수 판정 실패 테스트** — `motion_pending_test.dart`: `motionPending(card)` = canonicalKey 있고 (walkArtBytes==null || attackArtBytes==null)→true; 둘 다 있으면 false; canonicalKey 빈 카드→false(mock 등). `poseReady(card, 'walk')`=walkArtBytes!=null.
- [ ] **Step 2: 헬퍼 구현** — `game_models.dart`:
```dart
bool motionPending(OwnedCard c) =>
    c.canonicalKey.isNotEmpty && (c.walkArtBytes == null || c.attackArtBytes == null);
bool poseReady(OwnedCard c, String kind) =>
    kind == 'attack' ? c.attackArtBytes != null : c.walkArtBytes != null;
```
- [ ] **Step 3: 타일 집계 뱃지** — `card_widgets.dart`에 `MotionPendingBadge`(작은 ⏳ 아이콘, 어두운 원형 배경). `collection_screen.dart`·`deck_builder_screen.dart` 타일 Stack에 `if (motionPending(card)) Positioned(...우하단... MotionPendingBadge())`(병종 좌상·코스트 우상과 다른 코너).
- [ ] **Step 4: 상세 포즈별** — `card_detail_screen.dart` 메타 아래에 포즈별 상태 줄: walk `poseReady?✓:⏳` / attack `poseReady?✓:⏳`(작은 텍스트/칩).
- [ ] **Step 5: 통과 + 회귀 + 커밋** — Run: `flutter test`(신규 + 기존 그린). `flutter analyze` clean.
```bash
git add apps/mobile/lib/data/models/game_models.dart apps/mobile/lib/shared/card_widgets.dart apps/mobile/lib/features/collection/collection_screen.dart apps/mobile/lib/features/deck/deck_builder_screen.dart apps/mobile/lib/features/collection/card_detail_screen.dart apps/mobile/test/data/motion_pending_test.dart
git commit -m "feat(pose): 모션 준비중 인디케이터 — 타일 집계 ⏳ + 상세 포즈별(walk✓/attack⏳), 로컬유무 판정·폴링0·전투필드 제외"
```

---

## 최종 검증
- 백엔드 `DEBUG=false pytest -v` 전부 PASS(**walk 테스트 무수정** 확인). 클라 `flutter test` 전부·`flutter analyze` clean.
- 리팩터 게이트 회고: T2·T4 커밋에 기존 walk 테스트 파일 diff 없음(git log).
- `git status` dev파일(터널 URL) 여전히 미커밋.
- 기기(별도): ranged/melee 카드 촬영 → attack 포즈 생성(다음세션) → 전투 공격 시 병종별 포즈·근접 lunge·원거리 조준. 인디케이터 준비중→완료.

## 비목표 (백로그)
pose 테이블 일반화(옵션 C)·5+ 포즈·hurt/die 포즈·전투 필드 인디케이터·GET /pose 실시간 폴링 인디케이터.
