# 컨셉 생성 (label 기반 text→image) — 설계

> 브랜치: `feat/concept-generation` (main에서). 큰 변경이라 설계 우선.

## 1. 목표 / 동기
아트 생성을 **사진 img2img → 인식 라벨 기반 text→image**로 전환한다.

img2img는 출력이 사진 픽셀에 매여 (a) raw 출력(물체 사진티), (b) 격리 필요(다물체/배경), (c) "화면에 캐릭터 얹기" 버그를 낳는다. 라벨에서 t2i로 생성하면 셋 다 *구조적으로* 사라지고, concept-level dedup(모든 keyboard = 한 카드)과도 일치한다 — 사진은 이제 **인식 + A2 임베딩 소스**일 뿐 아트 소스가 아니다.

## 2. 결정된 선택(브레인스토밍)
- **t2i 모델**: 양쪽 상수화. 기본 `fal-ai/fast-sdxl`(negative_prompt 작동 — 네거티브가 설계 핵심). 대안 `fal-ai/flux/dev`는 주석 상수(Flux는 negative 무시 → 회피 문구를 positive에 녹여야).
- **placeholder 단**: `spriteBase64=null` → 기존 아이콘 빌보드 폴백. 새 에셋 0, uncacheable이라 다음 촬영에 재생성(자가치유).
- **#7 effect/rarity 다양성**: 같은 브랜치 작은 커밋(Claude 프롬프트 가이드).

## 3. 데이터 흐름
```
[사진] ─ /recognize ─▶ Claude(name·canonical_key·stats·effect·description)
                         │  ├─ 빈 프레임(rembg cover<0.03) → retake (Claude 전)
                         │  └─ canonical_key 없음 → retake (Claude 후)
                         ├─ HIT(캐시) → 캐시 카드+스프라이트 즉시
                         └─ MISS → 인식 결과(+description) 핸드오프
[인식 핸드오프] ─ /generate-art ─▶ fal **t2i**(creature 템플릿: {object}+{description})
                         └─▶ rembg → 검증 사다리(clean→degraded→재시도→placeholder)
                         └─▶ canonical 캐시 upsert(clean·degraded만), 사진=A2 source 저장
```
사진은 `/generate-art`에 **A2 임베딩 소스 저장용으로만** 전달(생성 입력 아님).

## 4. /recognize 변경
### 4.1 Claude 스키마에 `description` 추가
`claude_card._PROMPT`에 필드 추가:
```
"description": "short ENGLISH visual description for art generation: color, shape,
distinctive features — e.g. 'black mechanical keyboard with RGB backlight'. No fantasy."
```
- 생성 프롬프트에 물체 개성 주입용. **영어**(t2i 모델 친화). name(판타지 한국어)·canonical_key(직역 슬러그)와 **별개 필드**.

### 4.2 빈 프레임 게이트 — 유지
현행대로 Claude 호출 *전* rembg `main_object_cover(mask) < _RETAKE_MIN_COVER(0.03)` → retake. (fail-open 유지.)

### 4.3 신규 retake: canonical_key 없음
Claude 후 `key = canonical_slug(draft.canonical_key)`가 빈 문자열이면 → **retake**(메시지: "물체를 특정하지 못했어요 — 또렷하게 다시 찍어주세요"). 빈 key는 생성 앵커도 캐시 키도 없어 사진으로 떨어질 이유가 없다(#4의 "key=- → 사진 아님"을 상류에서 차단, 생성 콜 낭비 방지).

### 4.4 recognize 반환 형태
```python
# retake
{"status":"retake","card":None,"canonicalKey":"","description":"","message":...}
# hit
{"status":"hit","card":<full>,"canonicalKey":key,"description":desc}
# miss
{"status":"miss","card":<recog>,"canonicalKey":key,"description":desc}
```
`description`은 top-level(카드 필드 아님). HIT에도 실어 보내되 클라는 무시 가능(캐시 스프라이트 사용).

## 5. fal text→image (`fal_gen.py` 재작성)
img2img 상수/함수를 t2i로 교체. **상수 노출 유지(핫튠).**
```python
T2I_MODEL = "fal-ai/fast-sdxl"          # 기본(negative_prompt 작동)
# T2I_MODEL = "fal-ai/flux/dev"          # 대안: 고품질, negative 무시 → 회피문구 positive로
NUM_INFERENCE_STEPS = 30
IMAGE_SIZE = "square_hd"
CREATURE_TEMPLATE = (
    "living fantasy creature in the form of a {object} ({description}), "
    "animate {object} monster, anthropomorphic, with eyes, brought to life, "
    "ornate, glowing magical aura, stylized fantasy game art, "
    "centered full body, plain background"
)
CREATURE_TEMPLATE_NO_DESC = (  # description 없을 때 빈 괄호 방지
    "living fantasy creature in the form of a {object}, animate {object} monster, "
    "anthropomorphic, with eyes, brought to life, ornate, glowing magical aura, "
    "stylized fantasy game art, centered full body, plain background"
)
NEGATIVE_PROMPT = (
    "photo, photograph, photorealistic, realistic, 3d render, "
    "separate character, separate person, humanoid bystander, "
    "lifeless plain object, inanimate, dull, flat, "
    "text, watermark, multiple subjects, cluttered background"
)
GENERIC_OBJECT = "object"
```
### 5.1 프롬프트 빌더(순수, TDD)
```python
def _safe(s: str | None) -> str:
    """프롬프트 주입/포맷 깨짐 방어: {}·제어문자·개행 제거, 공백 collapse, 200자 캡."""
    t = re.sub(r"[{}\x00-\x1f]", " ", (s or ""))
    t = re.sub(r"\s+", " ", t).strip()
    return t[:200]

def build_creature_prompt(canonical_key: str | None, description: str | None) -> str:
    obj = _safe(canonical_key).replace("_", " ").strip() or GENERIC_OBJECT
    desc = _safe(description)
    tmpl = CREATURE_TEMPLATE if desc else CREATURE_TEMPLATE_NO_DESC
    return tmpl.format(object=obj, description=desc)
```
`canonical_key`·`description`은 클라 payload 경유 → **변조 시 fal 프롬프트 주입 표면**. `_safe`로 살균. (기존 "멀티유저 전 최소-Redis 하드닝" 표면에 포함 — 노트 유지.)

### 5.2 생성 함수(이미지 입력 없음)
```python
async def generate(canonical_key, description, *, seed: int = 0) -> bytes:
    import fal_client
    handler = await fal_client.submit_async(T2I_MODEL, arguments={
        "prompt": build_creature_prompt(canonical_key, description),
        "negative_prompt": NEGATIVE_PROMPT,   # Flux 모델이면 무시됨(무해)
        "image_size": IMAGE_SIZE,
        "num_inference_steps": NUM_INFERENCE_STEPS,
        "seed": seed,
    })
    result = await handler.get()
    # url 다운로드 → bytes (현행 동일)
```

## 6. ⭐ Fallback 사다리 재설계 (원본-사진 rung 제거)
**사진으로 절대 떨어지지 않는다.** `card_pipeline._generate_sprite(key, description)` (구 `_sprite_with_fallback(jpeg)` 대체):
```python
_T2I_RETRIES = 1   # 최초 + 재시도 → 최대 2회 (상수 노출)

async def _generate_sprite(key, description) -> tuple[str | None, bool, bool]:
    """→ (sprite_base64|None, degraded, cacheable). 사진 rung 없음."""
    for attempt in range(_T2I_RETRIES + 1):
        try:
            gen = await generate(key, description, seed=attempt)
        except Exception:
            logger.exception("generate_art: t2i attempt %d FAILED (fal error)", attempt)
            continue                                  # fal 에러 → 재시도
        sprite = keep_largest_in_sprite(await remove_background(gen))   # 안전망(선택)
        if validate_sprite(sprite, require_alpha=True):
            logger.info("generate_art: tier=clean (attempt %d)", attempt)
            return b64(sprite), False, True           # 정상 캐시
        if validate_sprite(gen, require_alpha=False):
            logger.info("generate_art: tier=pre_rembg degraded (attempt %d)", attempt)
            return b64(gen), True, True               # degraded 캐시(즉시 채택)
        logger.warning("generate_art: attempt %d invalid (clean·degraded 둘 다 실패)", attempt)
    logger.warning("generate_art: tier=placeholder (모든 시도 실패 → null, uncacheable)")
    return None, True, False                          # placeholder: 스프라이트 없음, 미캐시
```
| 단 | 조건 | 캐시 | degraded |
|---|---|---|---|
| **clean** | 생성 rembg 스프라이트 검증 통과 | ✅ | False |
| **degraded** | rembg 실패하지만 생성 이미지 자체 유효(불투명) | ✅ | True |
| **재시도** | fal 에러 OR clean·degraded 둘 다 실패(garbage) | — | seed 변화로 1회 |
| **placeholder** | 재시도까지 실패 | ❌(uncacheable) | — (sprite=null) |

- **degraded 즉시 채택**: 재시도는 *clean·degraded 둘 다 실패*일 때만 → 비용 절약(보통 1회 생성).
- **placeholder = `spriteBase64=null`** → 클라 아이콘 폴백. uncacheable → 다음 촬영=MISS=재생성(자가치유). 원본 사진 rung **제거**.

## 7. 정리 (#5: 사진 크롭/격리 제거)
- `card_pipeline`에서 `crop_to_main_object` **사용 제거**, 함수도 `object_isolate`에서 삭제(불필요).
- **유지**: `main_object_cover`(recognize 게이트), `keep_largest_in_sprite`(생성 스프라이트 안전망).
- `generate_art`는 사진을 **생성에 안 쓰고** A2 `source_image_base64` 저장에만 사용:
```python
async def generate_art(session, photo_bytes, recognition, *, force=False):
    key = canonical_slug(recognition.get("canonicalKey", ""))
    description = recognition.get("description", "")
    sprite_b64, degraded, cacheable = await _generate_sprite(key, description)
    card = dict(recognition); card["spriteBase64"] = sprite_b64
    if key and cacheable:
        jpeg = normalize_to_jpeg(photo_bytes)         # A2 source only
        vals = card_to_values(card, key=key, source_b64=b64(jpeg), degraded=degraded)
        item = await repo.upsert(session, values=vals, force=force)
        return {"card": repo.item_to_card(item)}
    return {"card": card}                              # placeholder: spriteBase64=None
```
- MISS 흐름 rembg 호출 3→**2회**(크롭 마스크 rembg 제거).

## 8. 핸드오프 / 스키마
- `RecognizeResponse`: top-level `description: str = ""` 추가.
- `RecognitionInput`(generate-art form): `description: str = ""` 추가(검증·살균은 5.1).
- `CardPayload`: **무변경**(description은 카드 필드 아님 — 생성 입력, 유저 비노출).
- 캐시 컬럼: description **미저장**(첫 MISS 생성에만 쓰이고 dedup은 key 기준).
- 모바일 `card_gen_service`: `RecognitionResult.description` 추가, `raw`에 description 포함해 왕복, `recognizePhoto`/`parseRecognize`/`generateArt` 갱신.

## 9. 불변 (확인 — 무변경)
캐시/concept dedup(key) · STAT=100(`card_normalize`) · name(판타지)/key(직역) 분리 · rarity=효과티어 · 동시성 upsert(ON CONFLICT) · force 양콜.

## 10. 별개 이슈 #7 — effect/rarity 다양성 (같은 브랜치 작은 커밋)
**근원**: `rarity = _EFFECT_RARITY[effect]`(파생)이고 Claude가 매번 `effect=healAura`로 수렴(프롬프트에 효과 선택 시맨틱 앵커 없음). 스탯은 `_axes_to_100`이라 무관.
**수정**: `claude_card._PROMPT`(#4.1 description과 함께 손대는 김에)에 효과 선택 가이드. **효과를 강제하지 않는다**(none도 정상):
```
effect는 물체 의미로 정확히 분류: explode=날카롭/위험/터질 것, shield=단단/보호/감싸는 것,
healAura=음식·식물·치유, none=의미가 안 맞을 때. none도 흔하고 정상적인 결과다.
어떤 한 값으로도 몰지 말 것(healAura로도 none으로도 쏠리지 말고 물체대로).
```
효과풀 3개라 다양성 상한 있음(풀 확장=별도 fast-follow). **이 브랜치는 효과 분류 프롬프트만 건드림** — `rarity = _EFFECT_RARITY[effect]`(파생) 구조·cost·stat은 그대로 둔다(레어도/코스트/스탯 재정비는 별도 `feat/balance-model`). rarity는 effect 다양화로 자동 다양화. legendary는 여전히 도달 불가(효과풀 확장 시 해소) — 이번 범위 아님.

## 11. 테스트 (TDD)
**순수/유닛**
- `build_creature_prompt`: {object} 주입(언더스코어→공백), {description} 주입, **description 없을 때 빈 괄호 안 생김**(NO_DESC 템플릿), `_safe`가 `{}`·개행·과길이 제거.
- `_generate_sprite` 사다리(mock `generate`/`remove_background`): clean / degraded / 재시도(첫 시도 garbage→둘째 clean) / placeholder(둘 다 실패→null·uncacheable). **사진 rung 부재 확인**.
- recognize: 빈 canonical_key → retake(Claude는 호출됨, 생성 안 감) / 정상 → miss+description.
- 엔드포인트: generate-art가 placeholder 시 `spriteBase64=null` 200 반환.
**모바일**
- `parseRecognize`: description 왕복(raw에 포함), retake/null-card 안전(기존 가드 유지).
**제거/교체**: 기존 img2img·crop 테스트(`crop_to_main_object`, 사진-fallback rung) 삭제/교체. `test_object_isolate`에서 crop 테스트 제거, cover·keep_largest 유지.

## 12. 리스크 / 노트
- t2i 비용은 img2img와 유사. generate_art 내 rembg는 2→1회(크롭 마스크 제거), MISS 전체(게이트+생성 스프라이트)는 3→2회.
- 모델 스왑(fast-sdxl↔Flux) 시 negative 동작 차이 — 상수 주석에 명시.
- description/key 살균은 멀티유저 전 하드닝 표면(클라 payload 신뢰 못 함) — A2에서 Redis 토큰화와 함께.
- 컨셉 생성이라 같은 key=같은(첫) 생성물 고정 — 의도(dedup). 옛 캐시(img2img 결과)는 `reset_db`/`force`로 갱신.
