# 전투 VFX 폴리시 — 데미지 팝 + 파편 사망 (렌더 전용)

## 개요
전투 타격/사망 연출 강화 2종. **둘 다 렌더 전용**(sim·골든 무접촉). 순서 **T-A(숫자 팝, 반나절) → T-B(파편 사망, 킬러)**. #1(원소×dominant-color 타격)은 후속 spec.

전부 `render/battle_game.dart`의 private VFX 상태/스폰 사이트에 국소. sim(`features/battle/sim/`)·`battle_controller` 신호 무변경.

## 핵심 원칙 (골든 게이트)
- **렌더 전용.** 모든 VFX는 `BattleGame` private 필드(`_ghosts`/`_damageNumbers`/신규 `_Shard`…), sim/BattleState 쓰기 경로 0. sim은 `_runner.step()`으로만 진행([battle_game.dart:31-32](apps/mobile/lib/features/battle/render/battle_game.dart#L31-L32) 클래스 doc).
- **골든 byte-identical.** sim 골든/리플레이 테스트 = **state dump**라 렌더 VFX 무관 → 기존 배틀 골든/시뮬/`battle_vfx_signals`/screen 스모크 **무수정 그린**. e.id 시드로 리플레이 **시각**도 결정적(추가 보너스, 골든과 별개).
- **폴백 불변.** 스프라이트 없는(아이콘) 유닛·구조물은 현행 연출 유지.

---

## T-A — 데미지 숫자 팝 (탄성 + 상성 위계)
**현황:** `_DamageNumber(x,y,amount,heal)` — 고정 폰트 `13*sc`, 직선 상승 `26*prog`, 흰/초록 2색([battle_game.dart:453-477, 670-678](apps/mobile/lib/features/battle/render/battle_game.dart#L453-L477)). `heal` bool이 "플래그 변형" 선례.

**변경(커브·색만, topY 앵커 유지):**
- **탄성 스케일:** 수명 앞 구간에서 `0 → overshoot(~1.3) → 1.0` 정착(작게→튀고→정상). 기존 상승 궤적(`26*prog`)은 **그대로**. 순수 헬퍼 `popScale(progress)`.
- **상성 위계:** `elementMultiplier(attacker.element, defender.element)`(순수, [card_element.dart:6-17](apps/mobile/lib/data/models/card_element.dart#L6-L17)) 재계산 → **×1.3(유리)=확대+강조색 / ×0.8(불리)=축소+흐린색 / ×1.0=기본**.
  - **attacker 상관:** 데미지 숫자는 피격자(defender)에 뜸 → render 루프에서 `attacksThisStep`의 `AttackEvent(targetId==피격자)`로 attacker를 찾아 element 조회. 비-공격 데미지(explode AoE 등)는 상관 안 됨 → 기본 tier(1.0).
  - ⚠️ **hp delta(실드 흡수 후) 아니라 순수 multiplier로 tier** — 실드로 데미지 0이어도 유리 상성이면 강조(연출 목적).
- **구현:** `_DamageNumber`에 `tier`(또는 `mult`) 필드 추가 + `_drawDamageNumbers`에 스케일 커브·색 분기. **새 Canvas API 0**(TextPainter 그대로). 수명(0.8s) 유지.

---

## T-B — 파편 사망 (스프라이트 타일 분할)
**현황:** 사망 = `_Ghost`(id keyed Map) 아이콘+단색 도형 페이드 0.45s — 실제 스프라이트 미사용([battle_game.dart:112-129, 396-419, 623-635](apps/mobile/lib/features/battle/render/battle_game.dart#L112-L129)). `ui.Image`는 cardId당 캐시·`onRemove`에서만 dispose(사망 후 참조 안전). `canvas.save/rotate/translate`는 파일에 **0회 사용**(신규 도입).

**설계:**
- **타일 분할:** 사망 시점 활성 `poseImg`(art/walk/attack 중, [battle_game.dart:362-363](apps/mobile/lib/features/battle/render/battle_game.dart#L362-L363) 선택 로직 재사용)의 `ui.Image`를 **4×4=16 타일**로. 유닛은 전신 비크롭이라 **원본 종횡비 이미지를 4등분**한 srcRect(구조물 정사각 크롭 로직과 다름). 순수 헬퍼 `shardSrcRect(imgW, imgH, tileIndex)`.
- **파편별 파라미터:** velocity(바깥+위), rotation, fade(alpha), 약한 gravity. `canvas.save→translate(파편 위치)→rotate(각도)→drawImageRect(타일 src, dst)→restore`.
- **결정적 시드:** 파편 각도·속도·회전을 `hash(e.id, tileIndex)`로 결정 → RNG 없음, **리플레이 동일 연출**. 순수 헬퍼 `shardSeed(entityId, tileIndex) → (angle, speed, spin)`.
- **고스트 대체(스프라이트 유닛만):** `poseImg != null`(artBytes/walk/attack 있음) 유닛 사망 → **파편**(고스트 페이드 대체). **아이콘 유닛(스프라이트 없음)·구조물 → 기존 `_Ghost` 페이드 유지**(폴백 불변). 즉 removed 루프에서 has-sprite 분기.
- **성능 상한(신규):** 전역 활성 파편 cap `_kMaxShards`(제안 **128**). 사망 시 16파편 스폰이 cap 초과하면 **신규 스폰 스킵**(진행 중 파편 유지 — 오래된 것 급삭제 시 깜빡임). 수명 `_Shard.duration ~0.5s`, `update()` 기존 age/removeWhere 패턴.
- **컨테이너:** 신규 `_Shard` 클래스(List형, `_bursts` 동형). 스폰 훅 = `_ghosts` 채우는 removed 루프(카드→이미지 조회 이미 그 자리, [battle_game.dart:112-125](apps/mobile/lib/features/battle/render/battle_game.dart#L112-L125)).

---

## 결정성/불변 (확인)
- **sim 무접촉:** 수정은 `render/battle_game.dart`뿐(+순수 헬퍼 파일). `features/battle/sim/` 무변경.
- **골든 byte-identical:** sim 골든/시뮬/리플레이 = state dump → VFX 무영향. `battle_vfx_signals`(신호 순수함수) 무변경(우린 신호를 읽기만). e.id 결정적 시드는 리플레이 시각 일관성용(골든 무관).
- 예산·타입상성 sim 로직·cost 무관(상성은 렌더에서 **읽기전용 재계산**만).

## 테스트 전략
- **순수 헬퍼 단위(신규):** `popScale(progress)`(0→overshoot→1)·`shardSrcRect`(4×4 등분·경계)·`shardSeed(e.id,idx)`(결정적·동일 입력 동일 출력)·상성 tier 매핑(multiplier→tier). flutter import 없이 순수.
- **회귀(골든 게이트):** 기존 `test/battle/*`(골든·시뮬·리플레이·`battle_vfx_signals`·screen 스모크) **무수정 전부 그린** = 렌더 전용 증명. `flutter analyze` clean.
- **위젯 스모크:** 전투 화면 크래시 없음(파편/팝 배선 후).

## 비목표 (백로그)
- #1 원소별 형태 × dominant-color 타격 이펙트(후속 spec — dominant color 추출 위치[수집시 저장 vs 렌더 캐시] 포함).
- 파편 물리 고도화(충돌·바운스·지면 착지). 파편 이미지 프리슬라이스 캐싱(현재 매 프레임 srcRect 계산).
- 구조물 파편(현재 유닛만).
