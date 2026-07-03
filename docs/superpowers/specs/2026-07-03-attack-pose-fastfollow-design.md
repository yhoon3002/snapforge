# Attack 포즈 fast-follow — 설계 (pose 일반화 + attack + 생성중 인디케이터)

## 개요
전투에서 공격 순간 **attack 포즈**를 스왑(walk의 fast-follow, E축 미룬 것). walk 인프라를 **포즈-일반화(옵션 B: 코드 일반화 + DB per-pose 컬럼)**해 attack을 두 번째 포즈로 얹는다. 병종별(근접 lunge / 원거리 shoot) 프롬프트 분기. 공격 포즈 창은 병종 무관 공통, 병종 연출(_Strike lunge / 투사체)은 분리. + 포즈 생성 중 카드에 "모션 준비 중" 인디케이터.

**핵심 원칙(회귀 방지):** walk 코드를 generic `PosePipeline`으로 **리팩터하는 태스크**와 **attack을 파라미터로 추가하는 태스크**를 **분리**한다. 리팩터 T는 기존 walk 테스트 전부 그린(동작 불변 증명), 그 다음 T에서 attack 추가. 한 T에 리팩터+신기능 안 섞음.

## 확정 결정 (브레인스토밍 축 1–4)
- **1. 포즈 모델 = 옵션 B.** 코드 일반화(`PosePipeline(kind)`) + DB per-pose 컬럼(`attack_*` 3컬럼, walk 컬럼/데이터 무변경). **wire(API 응답 필드)도 per-pose 유지**(walkStatus 리네임 X — 리팩터 게이트 "walk 테스트 무수정 그린 = 동작 불변" 순수성 보존; 코드만 generic, wire/컬럼은 per-pose). C(pose 테이블)는 5+ 포즈 확실할 때. 지금 불확실 → B.
- **2. 생성 = Kontext img2img + attack_type 분기 프롬프트.** melee=`"mid-attack, lunging forward with a melee strike, aggressive"` / ranged=`"mid-attack, firing/projecting a ranged attack forward, aiming"`(크리처 친화).
- **3. 렌더 = `_attackPose` 공통 창 분리.** 공격 발사(attacksThisStep·비구조물)마다 병종 무관 타이머. `_Strike`(lunge)=근접 전용·투사체=원거리 전용 유지. 근접 attackArt 표시 중 lunge 오프셋 ×0.4(튜닝 상수).
- **4. 인디케이터 = 타일 집계 + 상세 포즈별.** 판정=로컬 스프라이트 유무(폴링 0). 전투 필드 제외.

---

## 데이터 모델 (옵션 B)

**`PoseKind`** 개념(walk, attack). 백엔드는 평문 str 상수(`POSE_WALK="walk"`, `POSE_ATTACK="attack"`), 클라는 필요 시 enum 또는 kind 문자열.

**canonical_item 컬럼:** walk_* (기존 무변경) + **attack_* 3컬럼 신규**(Alembic 네 번째 실전):
`attack_sprite_base64`·`attack_status`·`attack_requested_at` — walk_status 동형(평문 str, nullable, NULL≡준비전).

**포즈-kind → 컬럼 매핑**(일반화의 핵심): 백엔드에 매핑 테이블
```
_POSE_COLUMNS = {
  "walk":   ("walk_status", "walk_sprite_base64", "walk_requested_at"),
  "attack": ("attack_status", "attack_sprite_base64", "attack_requested_at"),
}
```
generic 코드가 `getattr/setattr(item, col)`로 kind별 컬럼 읽고/쓴다. 컬럼은 중복이지만 3~4포즈까진 감당(N포즈=3N컬럼). walk 컬럼은 그대로라 walk 데이터/마이그 무변경.

**클라 OwnedCard:** `walkArtBytes`(기존) + **`attackArtBytes`**(신규, 기본 null). copyWith/fromJson 파라미터(toJson 무변경 — 이미지는 파일). schemaVersion 유지(가산).

---

## 백엔드 — generic PosePipeline (리팩터 T → attack T 분리)

### 리팩터 T (walk 동작 불변)
`pose_pipeline.py`를 kind 파라미터화. walk-전용 함수를 generic으로:
- `decide_kick(status, requested_at, now)` — 이미 generic(순수), 유지.
- `request_pose(session, item, kind, background, now) -> str` — request_walk 일반화. `_POSE_COLUMNS[kind]`로 status/requested 읽기·쓰기, `run_pose_generation(kind, key)` 킥. idle 가드(item.sprite_base64) 동일.
- `_do_pose_generation(session, item, kind)` — _do_walk_generation 일반화. idle 디코드 → `fal_gen.generate_pose(kind, idle, item.attack_type)` → rembg → `set_pose_result(kind, ...)`.
- `run_pose_generation(key, kind)` — BackgroundTask 진입.
- `canonical_repo.set_pose_pending(session, item, kind, now)`·`set_pose_result(session, item, kind, sprite, status)` — set_walk_* 일반화(kind→컬럼 매핑, tz-naive 정규화 유지).
- `fal_gen.generate_pose(kind, idle_png, attack_type)` — 프롬프트 리졸버: kind=walk→기존 WALK_INSTR / kind=attack→attack_type 분기(melee|ranged instr). 기존 generate_walk는 generate_pose(walk,...) 위임 또는 대체.
- 엔드포인트 `cards.py`: `POST /generate-pose {canonicalKey, kind?}`(kind 기본 "walk" — **가산**, 구 walk 클라 요청 무변경) → `request_pose(kind)`. `GET /pose/{key}?kind=walk|attack`(기본 walk).
- **⚠️ wire는 per-pose 유지(외부 계약 보수적):** 응답 필드를 리네임하지 않는다. walk 응답 = `{walkStatus, walkSpriteBase64}`(**무변경**), attack 응답 = `{attackStatus, attackSpriteBase64}`(신규·병렬). 즉 **코드는 generic(kind)·wire는 per-pose 필드**(per-pose 컬럼과 동형). 이유: walkStatus→poseStatus 리네임은 클라 파서/walk 테스트를 함께 바꿔야 해 리팩터 게이트의 "동작 불변 증명"이 사라진다. 리네임 실익=코드 미관뿐이라 wire는 per-pose로 둔다.
- **리팩터 게이트:** 기존 walk 테스트(pose_pipeline·pose_generation·pose_router) + 클라 walk 파서 **무수정 전부 그린 = walk 동작 byte 불변 증명**. 리팩터 T는 내부 코드만 generic화(엔드포인트/응답/클라 파서/테스트 무변경). 이게 게이트의 순수성.

### attack T (파라미터 추가)
- `fal_gen`: attack 프롬프트(melee/ranged) 상수 + 리졸버 attack 분기.
- 테스트: `request_pose(kind="attack")` decide/kick·`_do_pose_generation("attack")` melee/ranged 프롬프트 선택·attack_* 캐시·엔드포인트 kind=attack.
- MISS 핸드오프: attack_type은 이미 canonical에 있으니(combat-ranges) 서버가 attack 생성 시 자체 참조 — 신규 핸드오프 불필요.

---

## 클라 — generic pose service (리팩터 → attack)
- `walk_pose_service.dart` → pose service 일반화: `PoseClient.requestPose(kind, key)`·`pollPose(kind, key)`(HTTP kind 파라미터). **파서는 per-pose 필드 유지**(walk=`walkStatus`/`walkSpriteBase64` 무변경, attack=`attackStatus`/`attackSpriteBase64` 병렬) — kind별 필드명 읽기(코드 generic·wire per-pose). 기존 walk 파서/테스트 무변경(리팩터 게이트).
- `CollectionStore.ensureWalk` → `ensurePose(kind, card)` 일반화(dedup·폴링·no-throw 동일). `add()`·`init()` 재개가 **walk + attack 둘 다** 트리거(포즈별 in-flight dedup).
- `local_collection_repository.dart`: `<id>.walk.png`(기존) + `<id>.attack.png`. 로드 시 두 파일 하이드레이트 → walkArtBytes/attackArtBytes. addPose(kind) 일반화.
- `OwnedCard.attackArtBytes` 전파.

---

## 렌더 — attack 포즈 스왑 (렌더 전용·sim 무관)
- `_attackCache`(cardId→attack 스프라이트, onLoad 1회 디코드·onRemove dispose — _walkCache 동형).
- **`_attackPose[id]` 공통 창**: `attacksThisStep()`의 비구조물 공격마다 타이머 시작(~0.26s, 앞 절반이 포즈 창). 병종 무관(근접·원거리 둘 다). `_Strike`(근접 lunge)·투사체(원거리)는 기존대로 병렬.
- **포즈 선택**(battle_game 유닛 렌더, poseImg 자리): `onAttackPose && attackArt != null ? attackArt : (onWalkFrame ? walkArt : (art ?? walkArt))`. 순수 판정 헬퍼(pose_select.dart): `attackPoseOn(active, hasAttack)` 또는 기존 walkFrameOn과 조합.
- **lunge 오프셋 겹침**(근접): attackArt 표시 중 strike 오프셋 ×`_kAttackPoseLungeScale`(0.4 시작, 기기 튜닝).
- **폴백 불변**: attack 없으면(attackArt null) 현행 그대로(잽 + idle/walk). walk 없는 카드도 현행. → 기존 골든/필드-B 렌더 **byte-identical**(preset 카드 attack 스프라이트 없음).

---

## 인디케이터 — "모션 준비 중"
- **판정(순수·폴링 0):** `motionPending(card) = card.canonicalKey.isNotEmpty && (card.walkArtBytes == null || card.attackArtBytes == null)`. 라벨 = "모션 준비 중"(생성 중이거나 받아오는 중 — 재시작 시 수령). 포즈별 상태: `poseReady(card, kind)`.
- **타일**(컬렉션·덱빌더): 집계 ⏳ 코너 표식(병종 좌상·코스트 우상과 다른 코너, 예 우하단). motionPending일 때만·잠금 아님. 다 받으면 사라짐.
- **상세**: 포즈별 칩(walk ✓/attack ⏳). 메타 행 또는 별도 줄.
- **전투 필드 제외**(정보 과밀).
- 렌더 전용(데이터·sim 무관). 헬퍼는 `game_models.dart` 또는 shared.

---

## 결정성/불변
sim·골든 무변경(attack은 렌더·비동기 생성). 기존 walk 동작 불변(리팩터 게이트로 증명). 예산·타입상성·cost 무관.

## 후방호환
`attack_*` nullable NULL≡준비전. 구 canonical 행(attack 없음)→attack_status NULL→클라 init 재개가 attack 생성 킥(walk 재개와 동형). walk 데이터·컬럼 무변경. 구 로컬 JSON(attackArtBytes 없음)→null→준비중. schemaVersion 유지.

## 테스트 전략
- **마이그 T**: attack_* 3컬럼 Alembic 4번째(drift·enum-label 그린, attack_type 마이그처럼 노이즈 0).
- **백엔드 리팩터 T**: generic PosePipeline — **기존 walk 테스트 전부 그린**(walk 동작 불변 증명). 컬럼 매핑·kind 파라미터.
- **백엔드 attack T**: request_pose/generate(attack)·melee/ranged 프롬프트 분기·attack_* 캐시·엔드포인트 kind.
- **클라 리팩터 T**: ensurePose(kind) 일반화 — 기존 walk 스토어/서비스/repo 테스트 그린.
- **클라 attack T**: attackArtBytes·ensurePose(attack)·`<id>.attack.png`·init 재개 walk+attack.
- **렌더 T**: _attackPose 창·attack 스왑(근접·원거리)·lunge ×0.4·**기존 골든 byte-identical**(attack 없는 preset 불변).
- **인디케이터 T**: 순수 motionPending/poseReady·타일 집계·상세 포즈별.

## 비목표 (백로그)
포즈 테이블 일반화(옵션 C)·5+ 포즈·hurt/die 포즈(고스트·스파크로 이미 처리)·전투 필드 인디케이터·GET /pose 실시간 폴링 인디케이터·중거리 병종.
