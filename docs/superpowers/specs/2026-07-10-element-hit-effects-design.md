# 원소별 형태 히트이펙트 × 크리처 색 — 설계 (타격 순간 VFX)

## 개요
전투 타격 순간에 **공격자 원소별 형태**(금속=스파크 등 5종)의 임팩트 이펙트를 피격 지점에 띄우되, 색은 **공격자 크리처의 대표색**(스프라이트에서 추출)으로 칠한다. 이전 VFX 트랙에서 "1번 후속"으로 미뤄둔 마지막 조각(숫자 팝·파편 사망은 완료). **전부 렌더 전용** — sim/state/골든 무접촉, `battle_game.dart` 국소.

**규모:** `apps/mobile/lib/features/battle/render/battle_game.dart` 한 파일에 신규 렌더 상태(`_HitEffect` 리스트 + `_creatureColor` 캐시) 추가 + 기존 임팩트 스파크 스폰 사이트 2곳 교체. sim(`sim/`)·`battle_controller.dart`·`EntitySnapshot`·`AttackEvent` **무변경**.

---

## 확정 결정 (코드 검증 완료)
| 축 | 결정 | 코드 근거 |
|----|------|-----------|
| **A 형태** | 공격자 원소 5종 Canvas 프리미티브(금속 선스파크·액체 방울·전자 지그재그·광물 각파편·유기물 잎), 피격자 pos에·유닛 몸체 무접촉 | 기존 `_Spark`가 붙는 그 지점 |
| **B 색** | 스프라이트 dominant color, onLoad 추출→인세션 캐시. **결정적**(§핵심원칙). 재생성=새 sprite→다음 전투 자동 갱신 | `_artCache`가 onLoad에서 ui.Image 디코드([battle_game.dart:50,63]); `OwnedCard.artBytes` 존재·`visual_features`는 클라 부재(∴텍스트 파싱 불가) |
| **C 정보** | `AttackEvent(attackerId,targetId)`→엔티티 lookup. 상성=`elementMultiplier` **직접 호출**(단일 소스) | `EntitySnapshot.element` 노출·사용중([battle_state.dart:30], [battle_game.dart:317]); `AttackEvent` 양 id 보유([battle_controller.dart:42-45]); `elementMultiplier` 순수([card_element.dart:6]) |
| **D 난전** | 수명 0.25s(범위 0.2~0.3) + 틱당1스폰게이트(기존 `_lastVfxTick`) + **신규 전역 cap** + 시드=`hash(attackerId,targetId,tick)` | `_lastVfxTick`([battle_game.dart:49,133]) |
| **E 골든** | 렌더전용 → 전투 골든 byte-identical | 숫자팝·파편 선례 |

---

## 핵심 원칙 (회귀 방지)
- **sim 무접촉.** `EntitySnapshot`·`AttackEvent`·`sim/` 전부 무변경. 렌더가 `attacksThisStep()`(기존)로 (공격자,타깃) 짝을 받아 엔티티 lookup + 순수함수 호출만. `flutter test` 전투 골든 **byte-identical**(파편 사망·데미지 팝 선례와 동형 증명).
- **상성 단일 소스 = `elementMultiplier`.** 렌더는 `elementMultiplier(atk.element, tgt.element)`를 **그대로 호출**(1.3/0.8 하드코딩 금지). sim이 데미지에 쓰는 바로 그 함수 재호출 → 정의상 드리프트 불가. (데미지 팝은 상성 미반영 = 알려진 비대칭, §비목표.)
- **⭐ B 추출은 결정적.** **같은 스프라이트 bytes → 항상 같은 색.** 알고리즘에 `Random`·시간·해시맵 순회순서·병렬성·부동소수 비결정 누적 **일절 없음**: (1) 픽셀을 **고정 행-우선(row-major) 순서**로, (2) **고정 stride**로 샘플, (3) **정수 버킷** 카운트, (4) 동점은 **최소 버킷 인덱스**로 결정. 근거 = 리플레이 연출 재현성(D 시드와 같은 원칙) + 테스트 가능성(고정 이미지 → 고정 색 단언).
- **VFX·색은 전부 렌더 전용 상태.** sim·결정성(sim seed)과 무관. 스폰은 sim 틱당 1회 게이트(기존 패턴).

---

## 데이터 흐름

```
[onLoad, 전투 시작 前]
  각 cardId 스프라이트 → ui.Image 디코드(_artCache, 기존)
    → toByteData(RGBA) → dominantColor(bytes) [결정적]  → _creatureColor[cardId]

[update(), sim 틱 진행 프레임에만 (_lastVfxTick 게이트, 기존)]
  for ev in attacksThisStep():                       // 기존 루프 재사용
    atk = lookup(ev.attackerId); tgt = lookup(ev.targetId)
    color = _creatureColor[atk.cardId] ?? colorForElement(atk.element)   // B, 폴백
    mult  = elementMultiplier(atk.element, tgt.element)                  // C, 단일 소스
    hit   = _HitEffect(shape=atk.element, color, pos=tgt.pos, mult,
                       seed=_hitSeed(ev.attackerId, ev.targetId, tick))  // D 시드
    if firesProjectile(atk):   _Projectile(... , hit)   // 원거리: 도착까지 캐리
    else:                      _pushHit(hit)            // 근접: 즉시(사이트 152)

  // 원거리 도착(기존 p.done 사이트 191):
  for p in _projectiles: if p.done: _pushHit(p.hit)

  _pushHit(h): _hitEffects.add(h); if len>_kHitCap: removeAt(0)   // D cap

[render()] _drawHitEffects: 원소별 draw(canvas, h, progress=age/life)
```

- **스폰 사이트 = 기존 임팩트 스파크 2곳 교체**: 근접 즉시([battle_game.dart:152]), 원거리 **투사체 도착**([:191], `_Projectile.travel=0.16s`). → 원거리 "비행 중 피격지 먼저 터짐" 어색함은 기존 패턴이 이미 회피(도착 타이밍). 기존 흰 `_Spark`는 **제거**(이중 이펙트 방지).
- **`_Projectile` 확장**: 지금 `color` 하나 나르는 것에 `_HitEffect hit` 필드 추가(도착 시점에 attacker 정보가 없으므로 스폰 때 만들어 캐리). 투사체 자체 연출(글로우 원)은 무변경.

---

## 컴포넌트 (신규, 전부 battle_game.dart)

### 1. `_creatureColor` 추출 + 캐시
```
final Map<String, ui.Image> _artCache; // 기존
final Map<String, Color> _creatureColor = {}; // cardId→대표색, onLoad 1회
```
- onLoad에서 `_artCache[cardId] = image` 직후:
  `_creatureColor[cardId] = await _dominantColor(image)`.
- **인세션 캐시**(전투마다 재구축) — 영속 X. **재생성=새 artBytes→다음 전투 onLoad 재추출→색 자동 갱신**(이게 텍스트 파싱 대비 결정타).
- 준비 전(레이스) 폴백 = `colorForElement(atk.element)`.

**`_dominantColor(ui.Image img) → Color` (결정적):**
```
bytes = await img.toByteData(format: rawRgba)          // RGBA8888
W,H = img.width, img.height
stride = max(1, (W*H) ~/ _kColorSampleBudget)          // 고정 stride(≈8000샘플)
buckets = Map<int,_Accum>()                            // 정수 키(quantized)
for i in 0, stride, 2*stride, ...  (row-major 고정 순서):
    r,g,b,a = bytes[i*4 .. +3]
    if a < 128: continue                               // 배경/투명 제외
    key = (r>>4)<<8 | (g>>4)<<4 | (b>>4)               // 12-bit quantize(4096 버킷)
    w   = 1 + saturation4bit(r,g,b)                    // 채도 가중(무채색보다 유채색 우대)
    buckets[key].count += w; buckets[key].rSum += r*w; ... (정수 누적)
best = argmax(count) ties→최소 key                     // 결정적 tie-break
return Color.fromARGB(255, best.rSum~/best.count, ...)  // 버킷 내 가중 평균(정수 나눗셈)
if buckets empty: return null → 폴백
```
- 결정성: 고정 순서·고정 stride·정수 연산·인덱스 tie-break. **부동소수/RNG/순회순서 의존 없음.**
- 채도 가중으로 은색틴=은색(전체 무채색이면 무채색 버킷 승리=정상), 바나나=노랑, 포도=보라.
- `_kColorSampleBudget`(≈8000)은 성능/정확 튜닝 상수.

### 2. `_HitEffect` 디스크립터 + 원소별 draw
```
class _HitEffect {
  static const double life = 0.25;        // D 수명(0.2~0.3)
  final CardElement shape; final Color color;
  final double x, y; final double mult;   // 상성배수(위계 스케일)
  final int seed;                         // hash(attackerId,targetId,tick)
  double age = 0;
}
```
- **위계(D)**: `sizeScale = mult` (0.8/1.0/1.3), `extra = mult>=1.3 ? +N입자 : 0`. 평타=작게, 상성만 눈에 띄게 크게.
- **원소별 draw(pseudocode, progress p=age/life, base radius R×sizeScale×viewportScale):**
  - **metal(선 스파크)**: `k`개 직선, 각도 = `seed`로 결정적 지터, 길이 `R*(0.4+p)`, alpha `1-p`. `drawLine`.
  - **liquid(방울)**: `k`개 작은 채움 원, 중심에서 외곽 arc로 튀며 반경 `2..1`축소, `drawCircle`(fill).
  - **electronic(지그재그)**: 중심→외곽 꺾인 polyline(번개), 세그 3~4, 수직 오프셋 교대(±), `drawPath`(stroke).
  - **mineral(각파편)**: `k`개 작은 삼각형, `seed`로 각도·회전, 외곽으로 이동 `R*p`, `drawPath`(fill).
  - **organic(잎/포자)**: `k`개 작은 호/타원(잎) 또는 점(포자), 외곽 드리프트+살짝 회전, `drawArc`.
  - 공통: 확장+페이드(`_Spark` 곡선 재사용 가능), 색 = `color.withValues(alpha: 1-p)`.
  - `k`(입자수)·`R`(기본 반경)은 렌더 튜닝 상수(핫리로드). **픽셀 디테일 실물 판정은 기기 튜닝**(spec은 형태·파라미터 계약만).

### 3. 시드 (D)
```
int _hitSeed(int atk, int tgt, int tick) => Object.hash(atk, tgt, tick);
```
- 파편/스파크 각도 지터의 결정적 소스(같은 이벤트=같은 형태). 렌더전용이라 골든 무관이나 리플레이 재현성 위해 채택(파편 사망 시드 원칙 계승).

### 4. 전역 cap (D)
```
static const int _kHitCap = 24;   // 튜닝
_pushHit(h): _hitEffects.add(h); if (_hitEffects.length > _kHitCap) _hitEffects.removeAt(0);
```
- 난전 시 무한 누적 방지(기존엔 age 제거만·상한 없음). oldest drop.

---

## 후방호환 / 무영향
- **`_Spark`/`_sparks`/`_drawSparks` 완전 제거**: 유일 소비처가 임팩트 스폰 2곳(멜리 152·투사체도착 191)뿐이고 둘 다 `_HitEffect`로 이동 → dead code 안 남김(히트이펙트가 온전히 대체). golden은 sim만 테스트하므로 렌더 클래스 제거는 무영향.
- **무변경**: `colorForElement`·`_Projectile` 글로우 원·데미지 팝·`_Burst`·`_Ghost`·`_Strike`·`_AttackPose`.
- `_creatureColor` 추출 실패/레이스 → `colorForElement` 폴백(구 동작).
- sim/AttackEvent/EntitySnapshot 무변경 → 전투 골든·리플레이·순수성 가드 불변.

## 테스트 전략
- **골든 byte-identical(E)**: `test/battle/*` 전투 시뮬 골든·리플레이·순수성 가드 **무수정 그린** = 렌더전용 증명(파편·데미지팝 선례 동형).
- **⭐ 결정적 색(B)**: `_dominantColor`에 **고정 합성 이미지**(예: 8×8 대부분 노랑 + 일부 투명) 넣어 **고정 Color 단언** + **2회 호출 동일** 단언(결정성). 채도 가중 케이스(무채색 다수 + 유채색 소수) 1개.
- **상성 스케일(C)**: `elementMultiplier` 직접 호출 확인(단일 소스) — `_HitEffect.mult`가 super/neutral/weak에 1.3/1.0/0.8 매핑 단언(순수).
- **시드(D)**: `_hitSeed(a,t,k)` 동일 입력 동일 출력·다른 입력 다른 출력(결정성).
- **cap(D)**: `_kHitCap` 초과 push 시 length==cap·oldest drop 단언.
- **회귀**: `flutter test` 전체 + `flutter analyze`.

## 비목표 (백로그)
- **데미지 팝 상성 비대칭(알려진 상태)**: 팝은 상성 미반영("단일 근사", [battle_game.dart:459] 주석). 히트이펙트가 상성 확대를 하게 되면 **팝만 상성 무반응인 비대칭**이 생김. 눈에 거슬리면 후속으로 팝에도 **같은 `elementMultiplier` 호출**을 얹어 크기/강조(예: 색·굵기). **지금은 안 함** — 히트이펙트 범위 밖.
- 근접 잽 **타격 피크 정합**(현 t0 스폰 vs 잽 피크 ~t0.1s): 필요 시 렌더-로컬 소지연(결정성 무관) — 기기 튜닝 판단.
- A 5형태 **픽셀 디테일**: spec은 Canvas 형태·파라미터 계약만. 실물 미감 = 기기 핫리로드 튜닝(`k`·`R`·수명·cap).
- 투사체 **트레일 색을 크리처색으로**(현 `colorForElement`): 별도 판단(이번은 임팩트 순간만).
