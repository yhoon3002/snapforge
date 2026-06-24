# 밸런스 모델 재정비 — 설계

> 브랜치: `feat/balance-model` (main에서). 큰 변경이라 설계 우선 → 리뷰 후 writing-plans.

## 1. 목표 / 동기
지금은 효과가 **두 번 과금**된다: 특수(special) 스탯 예산으로 위력 스케일 + 레어도(=효과등급)→덱코스트. 게다가 `none<shield<explode` 서열이 임의다. 새 모델은 **스탯·코스트·레어도 셋을 각기 깨끗한 단일 출처로 분리**한다.

| 축 | 단일 출처 | 전투 영향 |
|---|---|---|
| **스탯**(전투 프로필) | 100 예산 4축(특수=효과 위력) | 전부 |
| **코스트**(배치 에너지=덱 예산) | **스탯에서 결정적 계산**(룰북) | 페이싱 |
| **레어도** | **물체 발견 희귀도**(Claude 추정) | **0**(코스메틱) |

## 2. 결정(브레인스토밍)
- **코스트 범위**: **1–9 정수**(CR식). 단 분포가 높게 뭉쳐(평균 ~6.9) `kDeckBudgetMax`=**58** + `energyMax`/`regen`도 평균-7 페이싱에 재튜닝(§4.4).
- **none 프리미엄**: **+8**(none 카드 스탯 총 108).
- **레어도 추정**: **Claude 추정**(지금). `_EFFECT_RARITY` 제거.
- **사실**(조사 완료): 배치-에너지(코스트 소비)는 **이미 구현됨** — `battle_sim.dart:105`(부족 시 배치 거부)·`:112`(차감), HUD 회색([battle_hud.dart](apps/mobile/lib/features/battle/render/battle_hud.dart)). 덱예산 cost와 배치 cost는 **동일값**(`OwnedCard.deckCost = deckCostForRarity` → `UnitSpec.cost`). 따라서 새 cost 함수가 **한 곳**에서 둘 다 바꾼다.

## 3. 스탯 — none 프리미엄 (`card_normalize.py`)
- 효과 카드: **100 고정**(현행).
- **none 카드**: 특수 예산을 전투로 재분배 + **프리미엄 +8** → 총 **108**. 효과가 없는 대신 옵션-가치 보상. "절대 강자 없음" 유지(스탯 +8 ≈ 효과 가치).
- 구현 스케치:
```python
_NONE_PREMIUM = 8
def normalize_card(draft):
    effect = draft.get("effect") if draft.get("effect") in _EFFECTS else "none"
    if effect == "none":
        # 특수 → 최소(효과 없으니 무의미), 나머지(100+8-10=98)를 공격/체력/속도에 재분배
        a, h, s = _axes_to_n([draft.attack, draft.health, draft.speed],
                             total=_TOTAL + _NONE_PREMIUM - _MIN_AXIS, n=3)
        sp = _MIN_AXIS
    else:
        a, h, s, sp = _axes_to_100([...4축...])   # 현행 100 예산
    ...
```
  (`_axes_to_n`은 현 `_axes_to_100`을 total·축수 파라미터화. 제약 반올림·클램프 로직 재사용.)
- **none special 바닥값 = `_MIN_AXIS`(10)** (리뷰 #3 확인): 축-최소 불변([10,70] 클램프)과 일관. `special=0`은 축-최소 규칙 위반이라 안 씀 — none은 special에 10을 "낭비"하고 나머지 98을 전투 3축에 분배(총 108).
- **CLAUDE.md "스탯 총량 100 고정" 규칙 완화**: "효과 카드=100, none=108". 권위자(유저) 승인된 의도적 변경 — CLAUDE.md 갱신 필요(§9).

## 4. 코스트 — 스탯 파생 결정적 룰북
### 4.1 공식 (1–9)
```
w_sp = 0.4 if effect != "none" else 0.2          # 효과카드: special=효과 위력 → 가중↑(위력만큼 비쌈)
CV   = attack + health + 0.5*speed + w_sp*special  # 전투 위협도 + 효과 위력
cost_raw = 1 + 8 * (CV - CV_MIN) / (CV_MAX - CV_MIN)  # 1~9 선형
cost = clamp(round(cost_raw + effect_bump[effect]), 1, 9)

CV_MIN = 39, CV_MAX = 95          # 고정 앵커(핫튠). 효과카드 special가중 0.4 기준 실현 CV 근사
effect_bump = {explode: 1, shield: 1, healAura: 0, none: 0}   # flat 즉발(on-death/on-deploy) 가산
```
- **공격+체력 가중↑, 속도 중간** + **효과카드 special 가중 0.4**(none은 0.2) → 큰 효과(고-special)가 위력만큼 비싸짐: 전엔 70-special healAura가 CV 39→**cost 1로 거의 공짜**였으나, 이제 CV 53→**cost 3**. flat 즉발 +1은 explode/shield. **상수 노출(핫튠).**
- 고정 앵커(39/95)라 실효 범위 ≈ **3–9**: 모든 카드가 100예산=최소한의 가치 → **cost 1–2 "싼 바닐라" 없음**(의도된 정체성, §4.2). beefy 전위 → clamp 9.
- **이중과금 제거(원래 목표)**: 효과 비용은 **cost 단일 경로**로만 — *레어도→덱코스트* 별도 페널티 삭제(레어도=코스메틱). special은 효과 위력을 나타내고 cost 공식이 그 위력을 직접 가격에 반영(별도 레어도 가산 없음). 단일 출처(스탯)에서 cost 결정.

### 4.2 worked examples (w_sp 조건부, CV_MIN=39·CV_MAX=95)
| 카드 | 스탯 a/h/s/sp | effect | w_sp | CV | cost |
|---|---|---|---|---|---|
| 힐 서포트 | 10/10/10/70 | healAura | 0.4 | 53 | **3** |
| 폭발 서포트 | 10/10/10/70 | explode | 0.4 | 53 | 4 (+1) |
| 실드 스피드 | 10/10/70/10 | shield | 0.4 | 59 | 5 (+1) |
| 밸런스 효과 | 25/25/25/25 | shield | 0.4 | 72.5 | 7 (+1) |
| 폭발 브루저 | 40/30/20/10 | explode | 0.4 | 84 | 8 (+1) |
| 탱커 | 10/70/10/10 | shield | 0.4 | 89 | 9 (+1, clamp) |
| none 스피드 | 18/10/70/10 | none | 0.2 | 65 | 5 |
| none 밸런스 | 33/33/32/10 | none | 0.2 | 84 | 7 |
| none 글래스 | 70/18/10/10 | none | 0.2 | 95 | 9 |

→ 가장 싼 건 고-special **효과 서포트(3–5)**, **none은 항상 ≥5**(special=10 고정·전투 재분배 → "싼 바닐라 없음"=의도된 정체성, 리뷰 #2), beefy/전위 → 9. 70-special 효과가 더 이상 공짜(1) 아님(→3). 실시간 페이싱 차별화 확보. (none 카드는 총 108 예산 — §3.)

### 4.3 어디 사는가 (단일 정의, 양쪽 미러)
- **Dart**(라이브 critical): `costFromStats(attack, health, speed, special, effect)` → `game_models.dart`, `deckCostForRarity` **대체**. `OwnedCard.deckCost => costFromStats(...)`. 덱예산(`deck_logic`) + 배틀(`unit_adapter`→`UnitSpec.cost`)이 자동으로 새 cost 사용(단일 출처 유지).
- **Backend**(권위/캐시): `conversion/rulebook.py` `compute_cost(...)` **동일 공식**(CLAUDE.md 미구현 룰북을 cost로 첫 구현). 결정적·순수. 캐시 카드 검증/후속 서버 권위용.
- **파리티**: 같은 상수·공식·**연산 순서** + round-half-up(`floor(x+0.5)`) → IEEE double 비트-동일. 검증은 **단일 JSON 벡터 픽스처**(샘플 카드 N개 → 기대 cost)를 Dart·Python 양쪽 테스트가 **읽어** 비교 — 하드코딩 2벌 복붙 금지(한쪽만 고쳐 drift 나는 것 방지).

### 4.4 경제 재튜닝(유저가 `battle_config`/`game_models`에서)
**관측(기기 테스트)**: 고정 100예산 + none-항상-비쌈 때문에 cost 분포가 **높게 뭉침**(8장 평균 ~7, cost 1–4 "싼" 카드 ~3%). 예산/에너지는 평균-7에 맞춰 재튜닝(드롭 X):
- `kDeckBudgetMax` 20 → **58**(8장 평균 cost ~6.9 ≈ **55** → 평균 덱은 **통과**, all-8=64·all-9=72만 차단하는 가벼운 레버). **50은 폐기**: 평균 덱(55) *아래*라 대부분 덱을 막고, cheap 카드 ~3%라 50 이하로 8장 빌드가 어려운 약한 빌드-불가(28의 약한 재현). 58은 평균 위에 앉아 의도("all-heavy만 차단·대부분 통과")와 일치. (브레인스토밍 2026-06-24: mock 12장 실측 평균 5.83이나 실카드 분포는 ~6.9 — 후자 기준.)
- `energyMax`/`regen`도 **평균-cost-7 페이싱**에 맞춰: 시작값 `energyMax`~14, `secondsPerEnergy`~2.0(7-cost 카드를 합리적 간격에 전개). 검산: 180s 매치 ≈ regen 90 + start 5 = ~95 에너지 → 7-cost **~13배치/3분**, 7-cost당 **~14s 간격**, cap 14=카드 2장 뱅킹(CR ~16배치보다 약간 느림). 기기 핫리로드 튜닝.
- (대안: 더 많은 싼 카드를 원하면 §4.1 CV 앵커[39/95]를 낮춰 분포를 펴기 — 이번은 예산/에너지 레버 선택.)

## 5. 레어도 — 효과에서 완전 분리 (코스메틱)
- `rarity = _EFFECT_RARITY[effect]` **제거**. 대신 **Claude가 물체 발견 희귀도 추정** → `normalize_card`가 그대로 채택.
- Claude 스키마에 `rarity` 추가:
```
"rarity": "estimate how common this object is in everyday life: common (everyday: spoon,
mug, pen), rare (somewhat uncommon: telescope, drill), epic (unusual: antique, instrument),
legendary (very rare/unique). 전투와 무관, 발견 희귀도만."
```
- `CardRarity` enum(common/rare/epic/legendary) **재사용**(모델 변경 0), 의미만 효과등급→발견희귀도. 전투/코스트 영향 0(코스메틱: 카드 테두리/이펙트). 첫 캡처 시 추정 → canonical 캐시 고정(같은 물체=같은 레어도).
- A2 후속: 임베딩 밀도/capture_count로 추정 정교화 가능(지금은 Claude).

## 6. 불변 (확인 — 무변경)
스탯 분배 메커니즘(`_axes_to_*` 제약 반올림) · concept dedup(key) · name/key 분리 · 동시성 upsert · 효과 시스템(`sim/effects.dart`) · sim 결정성/purity.

## 7. 마이그레이션 / 호환
- **옛 캐시 카드**(rarity=효과티어, cost=레어도파생): 새 모델로 **재계산** 필요 → `reset_db` 또는 `?force=true`로 갱신. canonical 캐시에 cost를 *저장 안 함*(스탯에서 파생) → rarity만 캐시값 바뀜.
- **모바일 mock 카드**(`mockCollection`): `deckCost`가 자동으로 `costFromStats`로 바뀜(스탯 기반). none mock의 프리미엄은 mock 스탯 작성값 그대로(정규화는 백엔드 경로) — mock 스탯이 100이면 그대로 동작, 필요 시 mock 일부 조정.
- **concept-gen 머지/리베이스 완료(2026-06-24)**: `feat/balance-model`은 main(concept-gen 전체) 위로 리베이스됨 — **충돌 0**(balance는 docs-only였음). 따라서 `claude_card._PROMPT` 병합은 **순수 추가**다: main의 `_PROMPT`엔 이미 name·element·stats·effect·**description**(범주)·**canonical_key**(범주)+효과/범주 가이드가 있고 **rarity만 없음** → rarity 필드 한 줄 + `FALLBACK_DRAFT`에 `"rarity":"common"` **추가**, 나머지 전부 **그대로 보존**(description+effect가이드+canonical_key+범주가이드). `card_normalize`도 main에 `_EFFECT_RARITY`/`_axes_to_100`/`_MIN_AXIS`/`_TOTAL` 그대로 → T4·T5 무수정 적용.

## 8. 테스트 (TDD)
**백엔드**
- `rulebook.compute_cost`: worked examples(§4.2) 정확 일치, clamp 경계(1·9), effect_bump, CV 단조성(공격·체력↑→cost↑).
- `card_normalize`: none 프리미엄(총=108, special=min, 재분배 합 정확), 효과 카드 100 유지, rarity=Claude값 채택(효과 무관), `_EFFECT_RARITY` 제거 확인.
- claude_card: rarity 필드 파싱(+fallback).
**모바일**
- `costFromStats`(Dart): worked examples 일치(백엔드 파리티 벡터), `deckCost`가 새 공식 사용.
- `deck_logic`: 새 cost로 예산 계산, `kDeckBudgetMax` 갱신값.
- 배틀: `unit_adapter` cost=costFromStats, `battle_sim` 배치 어포드 체크 새 cost로 동작(골든/배치 테스트 갱신).
**파리티**: Dart·Python이 **동일한 JSON 벡터 픽스처 하나**를 읽어 검증(2벌 복붙 금지) — 같은 입력→같은 cost.

## 9. CLAUDE.md "변경 금지" 규칙 갱신 (권위자 승인 변경)
이번 변경은 CLAUDE.md "절대 지켜야 할 게임 설계 규칙"을 *의도적으로* 수정한다 — 머지 시 CLAUDE.md 동시 갱신:
- "스탯 총량 100 고정" → **"효과 카드=100, none 카드=108(프리미엄)"**.
- "레어도 = 효과 등급(예산 불변), 강할수록 덱 코스트↑" → **"레어도 = 물체 발견 희귀도(코스메틱·전투0); 덱 코스트 = 스탯 파생(결정적 룰북) + 즉발 효과 가산"**.
- "출력은 타입·스탯분배·효과·레어도 4가지" → 유지하되 레어도 의미 변경 명시.

## 10. 범위 / 비범위
- **범위**: cost 룰북(Dart+Python), none 프리미엄, rarity 디커플(Claude 추정), `_EFFECT_RARITY` 제거, `kDeckBudgetMax` 재튜닝, 배틀/덱 cost 배선, 테스트, CLAUDE.md.
- **비범위(후속)**: 효과풀 확장(20개)·legendary 효과·강화 경제·매칭 버킷팅·레어도 코스메틱 비주얼(테두리/이펙트 렌더) — cost/rarity 분리만으로 충분, 비주얼은 별도.
- **에너지 소비는 이미 구현**되어 있으므로 cost는 *계산 정의 + 배선*만 하면 라이브(추가 소비 구현 불필요).

## 11. 리스크 / 노트
- Dart·Python cost 공식 **동기화**가 깨지면 클라/서버 cost 불일치 → 공유 벡터 테스트로 가드.
- 1–9 cost + 8장 덱에서 `kDeckBudgetMax`·regen 밸런스는 **플레이 튜닝** 필요(시작값 제공, 정답 아님).
- none 프리미엄이 "100 고정" 철학을 깨므로 CLAUDE.md·마케팅 카피("스탯 100 고정") 정합성 확인.
- rarity가 코스메틱化되면 기존 `deckCostForRarity`·rarity 기반 UI(RarityPill 등)는 표시 의미만 바뀜(코스트 표시는 cost로 교체).
