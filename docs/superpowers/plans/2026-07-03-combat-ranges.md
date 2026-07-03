# 전투 사거리 확장 v1 (근접/원거리) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax.

**Goal:** 카드에 병종(attackType: melee/ranged) 축을 추가 — Claude가 인식 때 판정·캐시, 원거리는 sim range만 길고 즉발 + 렌더 코스메틱 투사체·no-lunge. 기존 카드/골든/결정성 불변.

**Architecture:** 순수 가산 축. `AttackType{melee,ranged}` enum(Dart+Py). 흐름 OwnedCard→UnitSpec→Entity.range→EntitySnapshot→render. 원거리 메커닉 = **Entity.range를 병종별로 파생하는 한 곳** 변경뿐(이동멈춤 targeting.dart:63 = 공격게이트 battle_sim.dart:153 둘 다 `unit.range` 참조라 카이팅이 공짜로 따라옴). 3층 전부 "없으면 melee" 후방호환.

**Tech Stack:** FastAPI+SQLModel+Alembic(백엔드), Flutter/Dart+Flame(클라), 순수 Dart sim.

## Global Constraints

- **스테이징은 명시적 파일만.** `git add -A`/`git add .` 금지. 각 커밋은 그 태스크 파일만 `git add <path>`. **`apps/mobile/lib/data/card_gen_service.dart` 터널 URL 라인은 미커밋 유지** — 수정 시 `git add -p`/revert-stage-restore로 그 hunk 제외, 커밋 전 `git diff --cached | grep trycloudflare` = 0 확인.
- **결정성 불변.** 전투 sim 공격 메커닉 무변경. range만 병종의 결정적 함수. RNG 신규 0.
- **골든 불변.** mock/ai_preset 카드는 전부 근접(기본값) 유지 → range 22 → 기존 골든 덤프 byte-identical. **기존 골든 파일 재생성 금지** — T4에서 무수정 통과로 증명.
- **후방호환 melee 기본값 3층:** 구 canonical 행(attack_type NULL→melee) / 구 로컬 JSON(키 없음→melee, 가산이라 `kCollectionSchemaVersion` 유지) / API 응답 누락→melee.
- **신규 DB enum 없음.** `attack_type`는 평문 str(`'melee'|'ranged'`), nullable, NULL≡melee (walk_status 선례).
- **불변 게임 규칙:** 스탯 총량(효과100·none108)·타입 상성·cost 룰북 무변경(병종은 stat 무관·예산 불변).
- **백엔드 테스트** `cd apps/backend && DEBUG=false pytest`(repo 통합=snapforge_test). **클라 테스트** `cd apps/mobile && flutter test`.

---

## 파일 구조

**백엔드:** `app/models/enums.py`(AttackType), `app/models/canonical_item.py`(attack_type 컬럼+상수), `alembic/versions/<hash>_add_attack_type.py`(신규), `app/services/card_normalize.py`(통과), `app/integrations/claude_card.py`(프롬프트+폴백), `app/services/canonical_repo.py`(저장/로드), `app/schemas/card.py`(CardPayload).

**클라:** `lib/data/models/attack_type.dart`(신규), `lib/data/models/game_models.dart`(OwnedCard+re-export), `lib/data/card_gen_service.dart`(응답 파싱·⚠️보호), `lib/features/battle/sim/unit_spec.dart`, `lib/features/battle/unit_adapter.dart`, `lib/features/battle/sim/battle_config.dart`, `lib/features/battle/sim/entity.dart`, `lib/features/battle/sim/battle_state.dart`(EntitySnapshot), `lib/features/battle/sim/battle_sim.dart`(스냅샷 생성), `lib/features/battle/render/battle_game.dart`(투사체 분기).

**레이어 게이트:** T1(마이그) → T2(백엔드) → T3(클라 모델) → T4(sim) → T5(렌더).

---

## Task 1: canonical_item attack_type 컬럼 + Alembic 마이그 (세 번째 실전) ⭐

**Files:**
- Modify: `apps/backend/app/models/enums.py` — `AttackType` enum
- Modify: `apps/backend/app/models/canonical_item.py` — `attack_type` 컬럼 + `ATTACK_MELEE/ATTACK_RANGED` 상수
- Create: `apps/backend/alembic/versions/<hash>_add_attack_type_column.py` — autogenerate
- Test: `apps/backend/tests/test_migrations.py` (기존 drift/enum-label 가드가 커버 — 신규 컬럼 반영 확인)

**Interfaces:**
- Produces: `canonical_item.attack_type: Optional[str]`(nullable, NULL≡melee); 상수 `ATTACK_MELEE="melee"`, `ATTACK_RANGED="ranged"`.

> ⭐ 검증: autogenerate가 **attack_type 컬럼만** 잡나(Vector/enum/타테이블 노이즈 0), 수동수정 최소(SQLModel import 줄), nullable로 함정 회피, drift·enum-label 가드 그린.

- [ ] **Step 1: AttackType enum 추가** — `app/models/enums.py`에 (파일 하단, 기존 `ElementType`/`Rarity` 패턴):

```python
class AttackType(str, Enum):
    melee = "melee"
    ranged = "ranged"
```

- [ ] **Step 2: canonical_item 컬럼 + 상수** — `app/models/canonical_item.py`. walk 상수 근처에 상수 추가하고, walk 컬럼 근처에 컬럼 추가(**평문 str·nullable**, walk_status 동형):

```python
# (walk 상수 근처 모듈스코프)
ATTACK_MELEE = "melee"
ATTACK_RANGED = "ranged"
```
```python
    # (walk_status 컬럼 근처, 클래스 필드)
    attack_type: Optional[str] = Field(default=None, nullable=True)  # None ≡ melee
```

- [ ] **Step 3: autogenerate 마이그레이션 생성**

Run: `cd apps/backend && alembic revision --autogenerate -m "add attack_type column"`
Expected: `alembic/versions/<hash>_add_attack_type_column.py` 생성. down_revision=`8eb830d3caad`.

- [ ] **Step 4: 생성물 리뷰 (수동)** — 생성된 마이그 파일 열어 확인:
  - `op.add_column('canonical_item', sa.Column('attack_type', ... nullable=True))` **한 줄만**(다른 컬럼·enum·Vector·타테이블 변경 없음).
  - `import sqlmodel` 필요하면 상단 추가(baseline 패턴). server_default 없음(nullable이라 기존 행 NULL).
  - upgrade/downgrade 대칭(downgrade=drop_column).

- [ ] **Step 5: 마이그 적용 + drift 가드**

Run: `cd apps/backend && DEBUG=true python -m app.scripts.reset_db && DEBUG=false pytest tests/test_migrations.py -v`
Expected: reset_db `drop_all + alembic upgrade head 완료`; drift 가드(compare_metadata 빈 diff) + enum-label 가드 PASS. attack_type 컬럼 존재.

- [ ] **Step 6: 전체 백엔드 그린 + 커밋**

Run: `DEBUG=false pytest -q` → 기존 전부 PASS.
```bash
git add apps/backend/app/models/enums.py apps/backend/app/models/canonical_item.py apps/backend/alembic/versions/<hash>_add_attack_type_column.py
git commit -m "feat(range): canonical_item attack_type 컬럼(평문 str·nullable·NULL≡melee) + AttackType enum + Alembic 세 번째 실전"
```

---

## Task 2: 백엔드 병종 판정 (프롬프트 + 정규화 + 캐시) ⭐

**Files:**
- Modify: `apps/backend/app/integrations/claude_card.py` — `_PROMPT` attackType 필드+가이드, `FALLBACK_DRAFT`
- Modify: `apps/backend/app/services/card_normalize.py` — attackType 통과·정규화(기본 melee)
- Modify: `apps/backend/app/services/canonical_repo.py` — `card_to_values` 저장 + 응답 매핑 로드
- Modify: `apps/backend/app/schemas/card.py` — `CardPayload.attackType`
- Test: `apps/backend/tests/test_card_normalize.py`(또는 기존 정규화 테스트 파일), `apps/backend/tests/test_claude_card.py`, `apps/backend/tests/test_canonical_repo.py`

**Interfaces:**
- Consumes: `AttackType`·`ATTACK_MELEE/RANGED`(T1).
- Produces: 정규화된 card dict에 `attackType: "melee"|"ranged"`; `CardPayload.attackType: str`; canonical 저장/로드 attack_type.

> ⭐ 검증: 안티-스큐 가이드 "기본 근접, 명백히 발사/투척/분사만 원거리". 누락/이상값→melee. 구 캐시 행 NULL→melee.

- [ ] **Step 1: card_normalize 실패 테스트** — 정규화가 attackType을 통과·기본 melee·이상값 방어하는지:

```python
def test_normalize_attack_type_passthrough_and_default():
    base = {"name": "n", "element": "metal", "attack": 25, "health": 25,
            "speed": 25, "special": 25, "effect": "none", "rarity": "common",
            "description": ""}
    assert normalize_card({**base, "attackType": "ranged"})["attackType"] == "ranged"
    assert normalize_card(base)["attackType"] == "melee"           # 누락→melee
    assert normalize_card({**base, "attackType": "bogus"})["attackType"] == "melee"  # 이상값→melee
```
(엔트리포인트 확정 = `normalize_card(draft: dict) -> dict`, card_normalize.py:67 — 반환 dict(:94~)에 `"attackType"` 키 포함. 예산 불변 단언 기존 테스트 유지.)

- [ ] **Step 2: 실패 확인** — `DEBUG=false pytest tests/test_card_normalize.py -k attack_type -v` → FAIL(키 없음/기본 안 됨).

- [ ] **Step 3: card_normalize 구현** — 정규화에서 `attackType = card.get("attackType")`가 `{"melee","ranged"}`에 없으면 `"melee"`로 세팅해 결과 dict에 포함. 스탯/예산 로직 무변경.

- [ ] **Step 4: 통과 확인** — `pytest tests/test_card_normalize.py -k attack_type -v` → PASS.

- [ ] **Step 5: 프롬프트 + 폴백** — `claude_card.py`:
  - `_PROMPT` JSON 스펙에 `"attackType": "melee|ranged"` 추가(effect/rarity 줄 옆).
  - 가이드 문장 추가: `"attackType은 기본 근접(melee). 명백히 발사/투척/분사/빔과 연관된 물체만 원거리(ranged) — 크리처로 해석하되 원거리 남발 금지."`
  - `FALLBACK_DRAFT`에 `"attackType": "melee"` 추가.

- [ ] **Step 6: 스키마 + 캐시** — `schemas/card.py CardPayload`에 `attackType: str = "melee"`. `canonical_repo.card_to_values`(:23)가 `values["attack_type"] = card.get("attackType", "melee")` 저장. `canonical_repo.item_to_card`(:41)가 반환 dict에 `"attackType": item.attack_type or "melee"` 추가(NULL→melee).

- [ ] **Step 7: 캐시 저장/로드 + NULL→melee 테스트** — `tests/test_canonical_repo.py`(async·snapshot_test DB): ranged 카드 upsert 후 get → attack_type=="ranged"; attack_type 미지정(구 캐시 시뮬)→응답 매핑 melee.

```python
async def test_attack_type_roundtrip_and_null_default(session):
    vals = repo.card_to_values({**_CARD, "attackType": "ranged"}, key="k", source_b64="s", degraded=False)
    item = await repo.upsert(session, values=vals, force=False)
    assert item.attack_type == "ranged"
    assert repo.item_to_card(item)["attackType"] == "ranged"
    # 구 캐시 시뮬: attack_type NULL → item_to_card가 melee로 정규화
    item.attack_type = None
    assert repo.item_to_card(item)["attackType"] == "melee"
```

- [ ] **Step 8: 전체 그린 + 커밋**

Run: `DEBUG=false pytest -q`.
```bash
git add apps/backend/app/integrations/claude_card.py apps/backend/app/services/card_normalize.py apps/backend/app/services/canonical_repo.py apps/backend/app/schemas/card.py apps/backend/tests/test_card_normalize.py apps/backend/tests/test_canonical_repo.py
git commit -m "feat(range): 백엔드 병종 판정 — _PROMPT attackType+안티스큐·FALLBACK melee·정규화·캐시 저장/로드(NULL≡melee)"
```

---

## Task 3: 클라 모델 attackType 전파 + 영속화 가산

**Files:**
- Create: `apps/mobile/lib/data/models/attack_type.dart` — `AttackType` enum(순수)
- Modify: `apps/mobile/lib/data/models/game_models.dart` — re-export + OwnedCard.attackType
- Modify: `apps/mobile/lib/data/card_gen_service.dart` — ⚠️보호: 응답 파싱만 추가(터널 URL 무접촉)
- Test: `apps/mobile/test/data/owned_card_attack_type_test.dart`, `apps/mobile/test/data/card_gen_service_test.dart`(응답 파싱)

**Interfaces:**
- Consumes: 없음(신규 축).
- Produces: `AttackType{melee,ranged}`; `OwnedCard.attackType`(기본 `AttackType.melee`) + copyWith·toJson(`attackType.name`)·fromJson(키 없음→melee); `ownedCardFromResponse`가 응답 attackType 파싱.

> ⭐ 검증: 기본 melee, 가산이라 schemaVersion 유지, 구 JSON(키 없음)→melee. idle/walk 영속화 회귀 무변경.

- [ ] **Step 1: AttackType enum 실패 테스트** — `test/data/owned_card_attack_type_test.dart`:

```dart
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/game_models.dart';

OwnedCard _c({AttackType? at}) => OwnedCard(
      id: 'g', name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: 'k',
      attackType: at ?? AttackType.melee);

void main() {
  test('기본 melee', () => expect(const OwnedCard(
      id: 'g', name: 'n', element: CardElement.metal, rarity: CardRarity.common,
      icon: Icons.star, level: 1, attack: 25, health: 25, speed: 25, special: 25,
      effectName: '', effectDesc: '', canonicalKey: 'k').attackType, AttackType.melee));

  test('copyWith(attackType)', () {
    expect(_c().copyWith(attackType: AttackType.ranged).attackType, AttackType.ranged);
  });

  test('toJson attackType.name', () {
    expect(_c(at: AttackType.ranged).toJson()['attackType'], 'ranged');
  });

  test('fromJson 키 없으면 melee(구 JSON 후방호환)', () {
    final j = _c().toJson()..remove('attackType');
    expect(OwnedCard.fromJson(j).attackType, AttackType.melee);
  });

  test('fromJson 값 로드', () {
    expect(OwnedCard.fromJson(_c(at: AttackType.ranged).toJson()).attackType,
        AttackType.ranged);
  });
}
```

- [ ] **Step 2: 실패 확인** — `flutter test test/data/owned_card_attack_type_test.dart` → FAIL(AttackType/필드 없음).

- [ ] **Step 3: AttackType enum 생성** — `lib/data/models/attack_type.dart`:

```dart
/// 병종(공격 사거리 종류). 순수 — flutter 무관. sim/렌더/데이터 공유.
enum AttackType { melee, ranged }
```
`game_models.dart` 상단에 `export 'attack_type.dart';`(또는 re-export 패턴 맞춤).

- [ ] **Step 4: OwnedCard 확장** — `game_models.dart` OwnedCard:
  - `final AttackType attackType;` 필드 추가(`canonicalKey` 근처).
  - 생성자에 `this.attackType = AttackType.melee,`(기본값).
  - `copyWith` 시그니처에 `AttackType? attackType` 추가, 본문 `attackType: attackType ?? this.attackType,`(**나머지 필드 전부 보존 확인**).
  - `toJson`에 `'attackType': attackType.name,` 추가.
  - `fromJson`에 `attackType: _enumByName(AttackType.values, j['attackType'], AttackType.melee),` 추가.
  - **`kCollectionSchemaVersion` 무변경**(가산).

- [ ] **Step 5: 통과 확인 + 영속화 회귀** — `flutter test test/data/` → 신규 5 + 기존(owned_card_walk·local_repo·collection_store·persist 등) 전부 PASS.

- [ ] **Step 6: 응답 파싱(card_gen_service ⚠️보호)** — `ownedCardFromResponse`가 응답 attackType 파싱: `attackType: _attackTypeByName(j['attackType'])`(없으면 melee). `card_gen_service_test.dart`에 "응답 attackType 파싱·누락→melee" 테스트 추가. **터널 URL 라인 무접촉** — 커밋 시 `git add -p`로 그 hunk 제외.

- [ ] **Step 7: 커밋 (⚠️ 터널 URL 제외 스테이징)**

Run: `flutter test test/data/` 그린.
```bash
git add apps/mobile/lib/data/models/attack_type.dart apps/mobile/lib/data/models/game_models.dart apps/mobile/test/data/owned_card_attack_type_test.dart apps/mobile/test/data/card_gen_service_test.dart
# card_gen_service.dart는 attackType hunk만: git add -p apps/mobile/lib/data/card_gen_service.dart (터널 URL default 라인 제외)
# 커밋 전: git diff --cached | grep -c trycloudflare  → 0 확인
git commit -m "feat(range): OwnedCard.attackType(기본 melee)+copyWith/toJson/fromJson(가산·schemaVersion 유지) + 응답 파싱"
```

---

## Task 4: sim range 병종화 + 골든 byte-identical 증명 ⭐⭐ (이 작업의 심장)

**Files:**
- Modify: `apps/mobile/lib/features/battle/sim/battle_config.dart` — `rangedAttackRange`
- Modify: `apps/mobile/lib/features/battle/sim/unit_spec.dart` — `attackType`
- Modify: `apps/mobile/lib/features/battle/unit_adapter.dart` — attackType 매핑
- Modify: `apps/mobile/lib/features/battle/sim/entity.dart` — range 병종 파생
- Modify: `apps/mobile/lib/features/battle/sim/battle_state.dart` — `EntitySnapshot.attackType`
- Modify: `apps/mobile/lib/features/battle/sim/battle_sim.dart` — 스냅샷에 attackType 복사
- Test: `apps/mobile/test/battle/range_by_attacktype_test.dart`(신규), 기존 `test/battle/battle_golden_test.dart`(무수정 통과 증명)

**Interfaces:**
- Consumes: `AttackType`(T3), `OwnedCard.attackType`(T3).
- Produces: `UnitSpec.attackType`(기본 melee); `Entity.range`= melee→`unitAttackRange`(22)/ranged→`rangedAttackRange`(55); `EntitySnapshot.attackType`(읽기전용).

> ⭐⭐ 이 작업의 심장. **기본 근접이면 골든 byte-identical**(가정 금지 — T에서 증명). **이동멈춤(targeting.dart:63)·공격게이트(battle_sim.dart:153)가 같은 `e.range` 파생이라 range 한 곳만 바꾸면 카이팅 자동.**

- [ ] **Step 1: range 파생 실패 테스트** — `test/battle/range_by_attacktype_test.dart`:

```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/models/attack_type.dart';
import 'package:snapforge/data/models/card_element.dart';
import 'package:snapforge/features/battle/sim/unit_spec.dart';
import 'package:snapforge/features/battle/sim/entity.dart';
import 'package:snapforge/features/battle/sim/battle_config.dart';
// 추가 필요 import: Owner, Vec2 (sim 타입 — 실제 경로. 예: battle_state.dart / vec2.dart)

UnitSpec _spec(AttackType at) => UnitSpec(
      cardId: 'c', element: CardElement.metal, attack: 25, health: 25,
      speed: 25, special: 25, cost: 3, attackType: at);

void main() {
  test('melee → unitAttackRange(22)', () {
    final e = Entity.unit(
        id: 1, owner: Owner.me, spec: _spec(AttackType.melee), pos: const Vec2(0, 0));
    expect(e.range, BattleConfig.unitAttackRange);
  });
  test('ranged → rangedAttackRange(55)', () {
    final e = Entity.unit(
        id: 1, owner: Owner.me, spec: _spec(AttackType.ranged), pos: const Vec2(0, 0));
    expect(e.range, BattleConfig.rangedAttackRange);
  });
}
```
(시그니처 확정: `Entity.unit({required int id, required Owner owner, required UnitSpec spec, required Vec2 pos})` — entity.dart:59, 호출 선례 battle_sim.dart:109. `UnitSpec`는 위 8필드 + 신규 `attackType`.)

- [ ] **Step 2: 실패 확인** — `flutter test test/battle/range_by_attacktype_test.dart` → FAIL(attackType/rangedAttackRange 없음).

- [ ] **Step 3: 데이터 배선** — 순서대로:
  - `battle_config.dart`: `static const double rangedAttackRange = 55;`(unitAttackRange 근처).
  - `unit_spec.dart`: `final AttackType attackType;` + 생성자 `this.attackType = AttackType.melee,`.
  - `unit_adapter.dart` `toUnitSpec`: `attackType: c.attackType,` 추가.
  - `entity.dart`: 유닛 range 라인(현 `range: BattleConfig.unitAttackRange`)을 `range: spec.attackType == AttackType.ranged ? BattleConfig.rangedAttackRange : BattleConfig.unitAttackRange,`로. **이 한 곳만.** (구조물 range 경로 무변경.)

- [ ] **Step 4: 통과 확인** — `flutter test test/battle/range_by_attacktype_test.dart` → PASS.

- [ ] **Step 5: ⭐ 골든 byte-identical 증명** — 기존 골든/리플레이 테스트를 **재생성 없이** 실행:

Run: `flutter test test/battle/battle_golden_test.dart`
Expected: **PASS, 골든 파일 무수정**(mock/ai_preset 전부 기본 melee → range 22 → 덤프 불변). 증명: `git status`로 골든 파일이 modified 아님 확인.

- [ ] **Step 6: 원거리 동작 전용 테스트(mock 불변)** — `range_by_attacktype_test.dart`에 추가: ranged 유닛이 **55에서 멈춰 공격**(targeting.dart:63 경유), 같은 거리서 melee(22)는 아직 이동 중. 두 엔티티 배치 → `stepToward`/`_stepEntities` 몇 틱 → ranged는 dist≈55서 state=attacking·attackCooldown 발화, melee는 더 접근. (실제 sim API로 구성.)

- [ ] **Step 7: EntitySnapshot.attackType 노출** — `battle_state.dart EntitySnapshot`에 `attackType`(기본 melee) 필드 추가 + `battle_sim.dart` 스냅샷 생성부(entity→snapshot)에서 `attackType: e.attackType` 복사. **sim 동작·결정성 무변경**(읽기전용 노출). 스냅샷 테스트가 있으면 attackType 포함 확인.

- [ ] **Step 8: 전체 battle 그린 + 커밋**

Run: `flutter test test/battle/` → 신규 + 기존(골든·리플레이·순수성·vfx·effects) 전부 PASS. `flutter analyze` 클린.
```bash
git add apps/mobile/lib/features/battle/sim/battle_config.dart apps/mobile/lib/features/battle/sim/unit_spec.dart apps/mobile/lib/features/battle/unit_adapter.dart apps/mobile/lib/features/battle/sim/entity.dart apps/mobile/lib/features/battle/sim/battle_state.dart apps/mobile/lib/features/battle/sim/battle_sim.dart apps/mobile/test/battle/range_by_attacktype_test.dart
git commit -m "feat(range): sim range 병종화(melee22/ranged55, Entity 한 곳)+UnitSpec/adapter/EntitySnapshot 전파 — 골든 byte-identical 증명, 원거리 카이팅 자동(이동멈춤=공격게이트 동일소스)"
```

---

## Task 5: 렌더 원거리 no-lunge + 투사체 VFX 재사용

**Files:**
- Modify: `apps/mobile/lib/features/battle/render/battle_game.dart` — 공격 VFX 분기
- Test: `apps/mobile/test/battle/`(투사체 분기 — 신규 또는 기존 vfx 시그널 테스트 확장)

**Interfaces:**
- Consumes: `EntitySnapshot.attackType`(T4), 기존 `_Projectile`·`_Strike`.
- Produces: 원거리 유닛 = 투사체 발사 + strike 잽 미트리거.

> ⭐ 검증: 원거리=투사체(구조물 것 재사용)+no-lunge. 근접 경로 무변경(field-B/walk 렌더 불변).

- [ ] **Step 1: 분기 조건 변경** — `battle_game.dart` 공격 VFX 루프([120-134] 근처):
  기존 `if (atk.isStructure) { _Projectile } else { _Strike + spark }`를
  `if (atk.isStructure || atk.attackType == AttackType.ranged) { _Projectile } else { _Strike + spark }`로.
  → 원거리 유닛도 투사체(색=원소색), strike 잽 미트리거(lunge 없음). 근접·구조물 무변경.

- [ ] **Step 2: 렌더 회귀** — `flutter test test/battle/` → 기존 전부 PASS(근접 경로 불변). `flutter analyze` 클린.

- [ ] **Step 3: 커밋**

```bash
git add apps/mobile/lib/features/battle/render/battle_game.dart
git commit -m "feat(range): 렌더 원거리 no-lunge + 투사체 VFX 재사용(구조물 분기에 ||ranged) — 근접 경로 무변경"
```

---

## 최종 검증
- 백엔드: `cd apps/backend && DEBUG=false pytest -v` 전부 PASS.
- 클라: `cd apps/mobile && flutter test` 전부 PASS(골든 무수정). `flutter analyze` 클린.
- `git status`: dev 파일(card_gen_service.dart 터널 URL) **여전히 미커밋**(유출 0).
- 기기(별도): 원거리 카드 캡처(Claude가 ranged 판정) → 전투서 멀리서 투사체로 공격·근접은 붙어서 lunge.

## 비목표 (백로그)
중거리(3종) · 진짜 투사체 sim · 병종별 attack 포즈 · 밸런스 페널티 · AI preset 원거리 · 강 건너 사격.
