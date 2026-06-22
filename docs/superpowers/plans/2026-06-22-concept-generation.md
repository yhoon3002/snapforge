# Concept Generation (label 기반 text→image) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** 아트 생성을 사진 img2img → 인식 라벨(canonical_key+description) 기반 text→image로 전환하고, fallback 사다리에서 원본-사진 rung을 제거한다.

**Architecture:** `/recognize`가 `description`(영어 시각 묘사)도 받고 빈-key는 retake. `/generate-art`는 사진 대신 라벨로 fal **t2i**(creature 템플릿) 생성 → rembg → 검증 사다리(clean→degraded→재시도→null placeholder). 사진 크롭/격리 제거(생성에 사진 불필요), 사진은 A2 source 저장용으로만.

**Tech Stack:** FastAPI(Python 3.9, 패키지 `app`) · fal_client(t2i) · Pillow/numpy/scipy · pytest. Flutter `card_gen_service`.

설계: `docs/superpowers/specs/2026-06-19-concept-generation-design.md`. 백엔드 테스트는 `cd apps/backend && DEBUG=false .venv/bin/python -m pytest`. 모바일은 `cd apps/mobile && flutter test`.

**불변(건드리지 말 것):** STAT=100(`card_normalize`), `rarity=_EFFECT_RARITY[effect]`(이 브랜치 그대로 — cost/rarity 재정비는 별도 `feat/balance-model`), dedup/캐시 키, name/key 분리, 동시성 upsert, force 양콜.

---

## File Structure
- Modify: `apps/backend/app/integrations/fal_gen.py` (img2img→t2i 재작성)
- Modify: `apps/backend/app/integrations/claude_card.py` (`description` 필드 + #7 효과 가이드)
- Modify: `apps/backend/app/services/object_isolate.py` (`crop_to_main_object` 삭제)
- Modify: `apps/backend/app/services/card_pipeline.py` (`_generate_sprite` 사다리, recognize description+빈key retake, generate_art 라벨 기반)
- Modify: `apps/backend/app/schemas/card.py` (`description`)
- Modify: `apps/backend/app/routers/cards.py` (`description` 전달)
- Modify: `apps/mobile/lib/data/card_gen_service.dart` (`description` 왕복)
- Modify/replace tests: `test_fal_gen.py`, `test_object_isolate.py`, `test_card_pipeline_cache.py`, `test_cards_endpoint.py`, `card_gen_service_test.dart`
- Modify: `CLAUDE.md`

---

## Task 1: fal_gen — img2img → text→image

**Files:** Modify `apps/backend/app/integrations/fal_gen.py`, `apps/backend/tests/test_fal_gen.py`

- [ ] **Step 1: Replace test file** `tests/test_fal_gen.py`

```python
from app.integrations.fal_gen import build_creature_prompt, _safe


def test_creature_prompt_injects_object_and_description():
    p = build_creature_prompt("coffee_mug", "white ceramic mug")
    assert "coffee mug" in p          # 언더스코어→공백
    assert "white ceramic mug" in p   # description 주입
    assert "creature" in p            # creature-ness 앵커


def test_creature_prompt_no_description_has_no_empty_parens():
    p = build_creature_prompt("banana", "")
    assert "banana" in p
    assert "()" not in p              # 빈 괄호 금지(NO_DESC 템플릿)


def test_creature_prompt_generic_when_no_key():
    assert "object" in build_creature_prompt("", "shiny thing")


def test_safe_strips_braces_control_and_caps_length():
    assert "{" not in _safe("a{x}b") and "}" not in _safe("a{x}b")
    assert "\n" not in _safe("line1\nline2")
    assert len(_safe("x" * 500)) <= 200
```

- [ ] **Step 2: Run → fail** `DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py -q` → ImportError(`build_creature_prompt`).

- [ ] **Step 3: Rewrite** `app/integrations/fal_gen.py`

```python
"""인식 라벨(canonical_key+description) → fal text→image(물체가 살아난 크리처) → PNG bytes.
(fal_client는 호출 시 지연 임포트. 이미지 입력 없음 — 순수 t2i.)"""
from __future__ import annotations

import re

import httpx

# ── t2i 튜닝 상수(값만 바꿔 반복) ─────────────────────────────────
T2I_MODEL = "fal-ai/fast-sdxl"          # 기본: negative_prompt 작동
# T2I_MODEL = "fal-ai/flux/dev"          # 대안: 고품질이나 negative 무시 → 회피문구 positive로
NUM_INFERENCE_STEPS = 30
IMAGE_SIZE = "square_hd"
# {object}=canonical_key(슬러그→공백), {description}=Claude 영어 묘사.
# creature-ness를 {object}에 앵커 → 별도 크리처 ✗, 생명 없는 물체 ✗.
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
# ──────────────────────────────────────────────────────────────────

_UNSAFE = re.compile(r"[{}\x00-\x1f]")
_WS = re.compile(r"\s+")


def _safe(s: str | None) -> str:
    """프롬프트 주입/포맷 깨짐 방어: {}·제어문자 제거, 공백 collapse, 200자 캡."""
    t = _UNSAFE.sub(" ", s or "")
    return _WS.sub(" ", t).strip()[:200]


def build_creature_prompt(canonical_key: str | None, description: str | None) -> str:
    obj = _safe(canonical_key).replace("_", " ").strip() or GENERIC_OBJECT
    desc = _safe(description)
    tmpl = CREATURE_TEMPLATE if desc else CREATURE_TEMPLATE_NO_DESC
    return tmpl.format(object=obj, description=desc)


async def generate(canonical_key: str | None, description: str | None, *,
                   seed: int = 0) -> bytes:
    import fal_client  # 지연 임포트

    handler = await fal_client.submit_async(
        T2I_MODEL,
        arguments={
            "prompt": build_creature_prompt(canonical_key, description),
            "negative_prompt": NEGATIVE_PROMPT,  # Flux 모델이면 무시됨(무해)
            "image_size": IMAGE_SIZE,
            "num_inference_steps": NUM_INFERENCE_STEPS,
            "seed": seed,
        },
    )
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content
```

- [ ] **Step 4: Run → pass** `DEBUG=false .venv/bin/python -m pytest tests/test_fal_gen.py -q` → 4 passed.

- [ ] **Step 5: Commit** `git add -A && git commit -m "feat(fal): img2img → text→image creature 생성(라벨 기반)"`

---

## Task 2: object_isolate — crop_to_main_object 삭제

**Files:** Modify `apps/backend/app/services/object_isolate.py`, `apps/backend/tests/test_object_isolate.py`

- [ ] **Step 1: Remove crop tests** — `tests/test_object_isolate.py`에서 `crop_to_main_object` import와 `test_crop_to_main_object_tightens_to_mask_bbox`·`test_crop_passthrough_on_garbage` 삭제. 남길 것: `keep_largest_in_sprite`(2개)·`main_object_cover`(3개) 테스트. import는:
```python
from app.services.object_isolate import keep_largest_in_sprite, main_object_cover
```

- [ ] **Step 2: Delete function** — `app/services/object_isolate.py`에서 `crop_to_main_object` 함수 전체 삭제. `_largest_label`·`keep_largest_in_sprite`·`main_object_cover` 유지. 모듈 docstring의 crop 언급 줄 제거.

- [ ] **Step 3: Run → pass** `DEBUG=false .venv/bin/python -m pytest tests/test_object_isolate.py -q` → 5 passed.

- [ ] **Step 4: Commit** `git add -A && git commit -m "refactor(isolate): crop_to_main_object 제거(t2i라 사진 크롭 불필요)"`

---

## Task 3: card_pipeline — _generate_sprite 사다리 + recognize description/빈key retake

**Files:** Modify `apps/backend/app/services/card_pipeline.py`, `apps/backend/tests/test_card_pipeline_cache.py`

- [ ] **Step 1: Update tests** `tests/test_card_pipeline_cache.py`

`_patch`의 fal mock 키워드를 `gen`으로 바꾸고(과거 `fal_img`→t2i `gen`), `characterize`→`generate`, crop 무관:
```python
def _patch(monkeypatch, *, hit_key=None, claude=None, gen=b"", rembg=b""):
    repo = _FakeRepo(existing=hit_key)
    monkeypatch.setattr(cp, "repo", _RepoFacade(repo))
    monkeypatch.setattr(cp, "draft_card_from_photo",
                        _afn(claude or {**_RECOG, "canonical_key": "banana",
                                        "description": "yellow banana"}))
    monkeypatch.setattr(cp, "normalize_to_jpeg", lambda b: b"jpeg")
    monkeypatch.setattr(cp, "generate", _afn(gen))
    monkeypatch.setattr(cp, "remove_background", _afn(rembg))
    return repo
```
기존 valid/degraded 테스트의 `fal_img=` → `gen=`로 rename. 추가:
```python
async def test_recognize_empty_key_retakes(monkeypatch):
    # Claude가 canonical_key 못 줌 → retake (생성 안 감)
    repo = _patch(monkeypatch, claude={**_RECOG, "canonical_key": "", "description": "x"})
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "retake"
    assert out["card"] is None and out["canonicalKey"] == ""

async def test_recognize_miss_carries_description(monkeypatch):
    _patch(monkeypatch)
    out = await cp.recognize(None, b"p", "image/jpeg")
    assert out["status"] == "miss"
    assert out["description"] == "yellow banana"

async def test_generate_placeholder_when_all_attempts_fail(monkeypatch):
    # generate가 매번 raise → placeholder(null, uncacheable)
    repo = _patch(monkeypatch)
    async def boom(*a, **k): raise RuntimeError("fal down")
    monkeypatch.setattr(cp, "generate", boom)
    out = await cp.generate_art(None, b"p", {**_RECOG, "canonicalKey": "banana",
                                             "description": "x"})
    assert out["card"]["spriteBase64"] is None
    assert repo.upserted == []   # uncacheable → 캐시 안 함
```
기존 retake-gate 테스트(`test_recognize_retake_when_no_main_object`)는 유지(게이트 그대로).

- [ ] **Step 2: Run → fail** `DEBUG=false .venv/bin/python -m pytest tests/test_card_pipeline_cache.py -q` → fail(시그니처/`generate` 미존재).

- [ ] **Step 3: Rewrite** `app/services/card_pipeline.py` (import + recognize + _generate_sprite + generate_art)

```python
"""촬영→인식/생성 2콜 + canonical 캐시. 생성은 라벨 기반 t2i(사진 비의존)."""
from __future__ import annotations

import base64
import logging

from app.integrations.claude_card import draft_card_from_photo
from app.integrations.fal_bg import remove_background
from app.integrations.fal_gen import generate
from app.services import canonical_repo as repo
from app.services.canonical_key import canonical_slug
from app.services.card_normalize import normalize_card
from app.services.image_normalize import normalize_to_jpeg
from app.services.object_isolate import keep_largest_in_sprite, main_object_cover
from app.services.sprite_validate import validate_sprite

logger = logging.getLogger(__name__)

_RECOG_KEYS = ("name", "element", "attack", "health", "speed", "special",
               "effect", "rarity")
_RETAKE_MIN_COVER = 0.03
_RETAKE_EMPTY = "물체가 잘 안 보여요 — 조준 박스 안에 두고 다시 찍어주세요"
_RETAKE_UNIDENTIFIED = "물체를 특정하지 못했어요 — 또렷하게 다시 찍어주세요"
_T2I_RETRIES = 1  # 최초 + 재시도 → 최대 2회


def _recog_from_card(card: dict) -> dict:
    return {k: card[k] for k in _RECOG_KEYS}


def _retake(msg: str) -> dict:
    return {"status": "retake", "card": None, "canonicalKey": "",
            "description": "", "message": msg}


async def recognize(session, photo_bytes: bytes, media_type: str, *,
                    force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    # 빈 프레임 게이트(Claude 전, fail-open)
    try:
        mask = await remove_background(jpeg)
        cover = main_object_cover(mask)
    except Exception:
        logger.warning("recognize: gate skipped (rembg error)", exc_info=True)
        cover = 1.0
    if cover < _RETAKE_MIN_COVER:
        logger.info("recognize: retake (no main object, cover=%.3f)", cover)
        return _retake(_RETAKE_EMPTY)

    draft = await draft_card_from_photo(jpeg, "image/jpeg")
    card = normalize_card(draft)
    key = canonical_slug(str(draft.get("canonical_key", "")))
    description = str(draft.get("description", ""))
    if not key:   # 라벨 없음 → 생성 앵커·캐시키 부재 → 사진 아니라 retake
        logger.info("recognize: retake (no canonical_key)")
        return _retake(_RETAKE_UNIDENTIFIED)
    if not force:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await repo.bump_capture(session, item)
            logger.info("recognize: HIT key=%s", key)
            return {"status": "hit", "card": repo.item_to_card(item),
                    "canonicalKey": key, "description": description}
    logger.info("recognize: MISS key=%s", key)
    return {"status": "miss", "card": _recog_from_card(card),
            "canonicalKey": key, "description": description}


async def _generate_sprite(canonical_key: str, description: str) -> tuple:
    """라벨 t2i → (sprite_base64|None, degraded, cacheable). 사진 rung 없음."""
    for attempt in range(_T2I_RETRIES + 1):
        try:
            gen = await generate(canonical_key, description, seed=attempt)
        except Exception:
            logger.exception("generate_art: t2i attempt %d FAILED (fal error)", attempt)
            continue
        sprite = keep_largest_in_sprite(await remove_background(gen))
        if validate_sprite(sprite, require_alpha=True):
            logger.info("generate_art: tier=clean (attempt %d)", attempt)
            return base64.standard_b64encode(sprite).decode(), False, True
        if validate_sprite(gen, require_alpha=False):
            logger.info("generate_art: tier=pre_rembg degraded (attempt %d)", attempt)
            return base64.standard_b64encode(gen).decode(), True, True
        logger.warning("generate_art: attempt %d invalid (clean·degraded 둘 다 실패)", attempt)
    logger.warning("generate_art: tier=placeholder (모든 시도 실패 → null, uncacheable)")
    return None, True, False


async def generate_art(session, photo_bytes: bytes, recognition: dict, *,
                       force: bool = False) -> dict:
    key = canonical_slug(str(recognition.get("canonicalKey", "")))
    description = str(recognition.get("description", ""))
    sprite_b64, degraded, cacheable = await _generate_sprite(key, description)
    card = dict(recognition)
    card["spriteBase64"] = sprite_b64
    logger.info("generate_art: done key=%s degraded=%s cacheable=%s force=%s",
                key or "-", degraded, cacheable, force)
    if key and cacheable:
        jpeg = normalize_to_jpeg(photo_bytes)         # A2 source only
        vals = repo.card_to_values(
            card, key=key,
            source_b64=base64.standard_b64encode(jpeg).decode(), degraded=degraded)
        item = await repo.upsert(session, values=vals, force=force)
        return {"card": repo.item_to_card(item)}
    return {"card": card}
```

- [ ] **Step 4: Run → pass** `DEBUG=false .venv/bin/python -m pytest tests/test_card_pipeline_cache.py -q` → all pass.

- [ ] **Step 5: Commit** `git add -A && git commit -m "feat(pipeline): 라벨 기반 t2i 생성 + 사다리 재설계(사진 rung 제거) + 빈key retake + description"`

---

## Task 4: schemas + router — description 왕복

**Files:** Modify `apps/backend/app/schemas/card.py`, `apps/backend/app/routers/cards.py`, `apps/backend/tests/test_cards_endpoint.py`

- [ ] **Step 1: Update tests** `tests/test_cards_endpoint.py` — fake_recognize에 `description` 추가 + miss 응답에 description 확인 + placeholder(spriteBase64 null) generate 테스트:
```python
async def fake_recognize(session, data, mt, *, force=False):
    return {"status": "miss", "canonicalKey": "banana", "description": "yellow banana",
            "card": {"name": "테스트", "element": "metal", "attack": 25, "health": 25,
                     "speed": 25, "special": 25, "effect": "none", "rarity": "common"}}
async def fake_art(session, data, recog, *, force=False):
    return {"card": {**recog, "spriteBase64": None}}   # placeholder 경로
```
```python
def test_recognize_miss(client):
    r = client.post("/api/v1/cards/recognize",
                    files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")})
    assert r.status_code == 200
    b = r.json()
    assert b["status"] == "miss" and b["canonicalKey"] == "banana"
    assert b["description"] == "yellow banana"

def test_generate_art_placeholder_null_sprite(client):
    recog = {"name": "테스트", "element": "metal", "attack": 25, "health": 25,
             "speed": 25, "special": 25, "effect": "none", "rarity": "common",
             "canonicalKey": "banana", "description": "x"}
    r = client.post("/api/v1/cards/generate-art",
                    files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                    data={"recognition": json.dumps(recog)})
    assert r.status_code == 200 and r.json()["spriteBase64"] is None
```
(기존 `test_recognize_retake` 유지.)

- [ ] **Step 2: Run → fail** `DEBUG=false .venv/bin/python -m pytest tests/test_cards_endpoint.py -q`.

- [ ] **Step 3: schemas** `app/schemas/card.py` — `RecognizeResponse`·`RecognitionInput`에 `description` 추가:
```python
class RecognizeResponse(BaseModel):
    status: str
    card: Optional[CardPayload] = None
    canonicalKey: str = ""
    description: str = ""
    message: Optional[str] = None

class RecognitionInput(BaseModel):
    name: str
    element: str
    attack: int
    health: int
    speed: int
    special: int
    effect: str
    rarity: str
    canonicalKey: str = ""
    description: str = ""
```

- [ ] **Step 4: router** `app/routers/cards.py` `recognize_endpoint` 반환에 `description` 추가:
```python
    card = out.get("card")
    return RecognizeResponse(status=out["status"],
                             card=CardPayload(**card) if card else None,
                             canonicalKey=out.get("canonicalKey", ""),
                             description=out.get("description", ""),
                             message=out.get("message"))
```
(generate-art는 `RecognitionInput`이 description을 받아 `model_dump()`로 `generate_art`에 전달 — 코드 변경 불필요.)

- [ ] **Step 5: Run → pass** `DEBUG=false .venv/bin/python -m pytest tests/test_cards_endpoint.py -q`.

- [ ] **Step 6: Commit** `git add -A && git commit -m "feat(api): description 필드 왕복(recognize→generate-art)"`

---

## Task 5: claude_card — description 필드 + #7 효과 가이드

**Files:** Modify `apps/backend/app/integrations/claude_card.py`

- [ ] **Step 1: 프롬프트 수정** `_PROMPT`에 `description` 필드 추가(스키마) + 효과 선택 가이드(none 강제 X). name/canonical_key 기존 유지. effect 줄 뒤 스키마에:
```python
    '"effect": "explode|healAura|shield|none", '
    '"description": "short ENGLISH visual description for art generation: color, '
    'shape, distinctive features (e.g. black mechanical keyboard with RGB). 사실 묘사, 판타지 금지", '
```
trailing 지시에 효과 가이드 추가:
```python
    "effect는 물체 의미로 정확히 분류: explode=날카롭/위험/터질 것, shield=단단/보호/감싸는 것, "
    "healAura=음식·식물·치유, none=의미가 안 맞을 때. none도 흔하고 정상적인 결과다. "
    "어떤 한 값으로도 몰지 말 것(healAura로도 none으로도 쏠리지 말고 물체대로)."
```
`FALLBACK_DRAFT`에 `"description": ""` 추가(파싱 실패 시).

- [ ] **Step 2: 임포트 확인** `DEBUG=false .venv/bin/python -c "import app.integrations.claude_card"` → 에러 없음.

- [ ] **Step 3: Commit** `git add -A && git commit -m "feat(claude): description 묘사 필드 + effect 분류 가이드(none 강제X)"`

---

## Task 6: 모바일 card_gen_service — description 왕복

**Files:** Modify `apps/mobile/lib/data/card_gen_service.dart`, `apps/mobile/test/data/card_gen_service_test.dart`

- [ ] **Step 1: Update test** `test/data/card_gen_service_test.dart`에 description 왕복 추가:
```dart
  test('recognize 파싱: description이 raw에 실려 왕복', () {
    final r = parseRecognize(jsonDecode('''
      {"status":"miss","canonicalKey":"banana","description":"yellow banana",
       "card":{"name":"바나나","element":"organic","attack":40,"health":30,
       "speed":20,"special":10,"effect":"explode","rarity":"epic"}}''')
        as Map<String, dynamic>);
    expect(r.description, 'yellow banana');
    expect(r.raw['description'], 'yellow banana'); // generate-art 핸드오프
  });
```

- [ ] **Step 2: Run → fail** `cd apps/mobile && flutter test test/data/card_gen_service_test.dart`.

- [ ] **Step 3: Implement** `lib/data/card_gen_service.dart` — `RecognitionResult`에 `description` 추가 + `parseRecognize`가 description 읽어 raw에 포함:
```dart
class RecognitionResult {
  final String status;
  final OwnedCard? card;
  final String canonicalKey;
  final Map<String, dynamic> raw;
  final String description;
  final String? message;
  RecognitionResult(this.status, this.card, this.canonicalKey, this.raw,
      {this.description = '', this.message});
}

RecognitionResult parseRecognize(Map<String, dynamic> j) {
  final status = j['status'] as String? ?? 'retake';
  final card = j['card'] as Map<String, dynamic>?;
  final desc = j['description'] as String? ?? '';
  if (status == 'retake' || card == null) {
    return RecognitionResult('retake', null, '', const {},
        message: j['message'] as String? ?? '물체가 안 잡혔어요 — 다시 찍어주세요');
  }
  final id = 'gen-${DateTime.now().microsecondsSinceEpoch}';
  final key = j['canonicalKey'] as String? ?? '';
  return RecognitionResult(
    status,
    ownedCardFromResponse(card, id: id),
    key,
    {...card, 'canonicalKey': key, 'description': desc},
    description: desc,
  );
}
```
(`generateArt`는 `r.raw`를 그대로 보내므로 description 자동 포함 — 변경 불필요.)

- [ ] **Step 4: Run → pass** `cd apps/mobile && flutter test test/data/card_gen_service_test.dart`.

- [ ] **Step 5: Commit** `git add -A && git commit -m "feat(mobile): description 인식→생성 핸드오프 왕복"`

---

## Task 7: 전체 검증 + CLAUDE.md

**Files:** Modify `CLAUDE.md`

- [ ] **Step 1: 백엔드 전체** `cd apps/backend && DEBUG=false .venv/bin/python -m pytest -q` → all pass.
- [ ] **Step 2: 모바일 전체 + analyze** `cd apps/mobile && flutter test && flutter analyze` → all pass, 에러 0.
- [ ] **Step 3: CLAUDE.md 갱신** — 백엔드 파이프라인 설명을 "img2img+크롭" → "라벨 기반 t2i(creature 템플릿, description 주입)·사다리 재설계(사진 rung 제거→null placeholder)·crop 제거" 로. 모바일에 description 왕복 추가. #7 effect 가이드(none 정상) 언급. 옛 캐시(img2img)는 `reset_db`/`force`로 갱신 노트.
- [ ] **Step 4: Commit** `git add -A && git commit -m "docs: CLAUDE.md concept-generation 반영"`

---

## Self-Review 메모
- **Spec coverage**: §4(description+빈key retake)=T3·T5, §5(t2i)=T1, §6(사다리)=T3, §7(crop 제거)=T2, §8(스키마 왕복)=T4·T6, §10(#7 가이드)=T5. ✓
- **Type 일관성**: `generate(key, description, seed=)` (fal_gen) ↔ `cp.generate` mock ↔ `_generate_sprite` 호출 일치. `_generate_sprite` 반환 `(str|None, bool, bool)`. recognize 반환에 `description` 항상 포함(retake=""). ✓
- **불변**: card_normalize·_EFFECT_RARITY·STAT=100 무변경(T5는 프롬프트만). ✓
- **placeholder**: spriteBase64=None → CardPayload.spriteBase64 Optional → 클라 artBytes null → 아이콘 폴백. uncacheable(upsert 스킵). ✓
