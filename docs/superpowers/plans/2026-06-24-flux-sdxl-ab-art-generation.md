# Flux↔SDXL A/B 아트 생성 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `generate-art`에 `model`(sdxl|flux)·`tmpl`(body|themed)·`guidance` 쿼리 노브를 더해 기기에서 curl로 크리처 프롬프트 다조합 A/B를 돌릴 수 있게 한다.

**Architecture:** `fal_gen`에 모델/템플릿 variant registry를 두고(`build_creature_prompt`는 순수 유지), Flux처럼 negative를 무시하는 모델엔 `POSITIVE_GUARD`를 양 템플릿에 부착한다. `card_pipeline`이 세 값을 `generate()`로 전달하고, 엔드포인트가 쿼리 파라미터를 검증(400)·전달하며 `X-Gen-Config` 헤더로 설정을 응답에 echo한다. 기본값 `sdxl/body/guidance=None`은 현 출력과 비트단위 동일(무회귀).

**Tech Stack:** Python 3 / FastAPI / pytest (asyncio). fal_client(지연 임포트), httpx.

**Spec:** `docs/superpowers/specs/2026-06-24-flux-sdxl-ab-art-generation-design.md`

---

## File Structure

- Modify `apps/backend/app/integrations/fal_gen.py` — variant registry(`ModelSpec`/`MODELS`/`TEMPLATES`), `POSITIVE_GUARD`, `build_creature_prompt(model, tmpl)`, `_build_args`, `generate(model, tmpl, guidance)`.
- Modify `apps/backend/app/services/card_pipeline.py` — `_generate_sprite`/`generate_art`에 model/tmpl/guidance 전달 + seed 반환 + 로깅.
- Modify `apps/backend/app/routers/cards.py` — 쿼리 파라미터 + 수동 검증(400) + `X-Gen-Config` 헤더.
- Test `apps/backend/tests/test_fal_gen.py` — 4조합 프롬프트 + `_build_args`.
- Test `apps/backend/tests/test_card_pipeline_cache.py` — 파이프라인 전달.
- Test `apps/backend/tests/test_cards_endpoint.py` — 엔드포인트 전달·검증·헤더.

**모든 명령은 `apps/backend`에서 venv 활성화 후 실행. 테스트는 `DEBUG=false`(lifespan init_db 회피).**

---

## Task 1: fal_gen — variant registry + `build_creature_prompt(model, tmpl)`

**Files:**
- Modify: `apps/backend/app/integrations/fal_gen.py`
- Test: `apps/backend/tests/test_fal_gen.py`

이 Task는 registry/템플릿/POSITIVE_GUARD를 추가하고 `build_creature_prompt`만 리팩터한다. `generate()`·`T2I_MODEL`·`NUM_INFERENCE_STEPS`는 **Task 2까지 그대로 둔다**(중간 커밋도 green 유지 — `generate()`는 기본값으로 새 `build_creature_prompt`를 호출).

- [ ] **Step 1: Write the failing tests**

`apps/backend/tests/test_fal_gen.py` 상단 import를 교체하고 새 테스트를 추가:

```python
import pytest

from app.integrations.fal_gen import MODELS, TEMPLATES, _safe, build_creature_prompt


@pytest.mark.parametrize("model", ["sdxl", "flux"])
@pytest.mark.parametrize("tmpl", ["body", "themed"])
def test_creature_prompt_all_combos_inject_object_no_braces(model, tmpl):
    p = build_creature_prompt("coffee_mug", "white ceramic mug", model=model, tmpl=tmpl)
    assert "coffee mug" in p            # 언더스코어→공백
    assert "{" not in p and "}" not in p


def test_body_template_phrasing():
    p = build_creature_prompt("banana", "yellow banana", model="sdxl", tmpl="body")
    assert "its body is made of" in p


def test_themed_template_phrasing():
    p = build_creature_prompt("banana", "yellow banana", model="sdxl", tmpl="themed")
    assert "themed after" in p


def test_flux_appends_positive_guard_both_templates():
    for tmpl in ("body", "themed"):
        p = build_creature_prompt("banana", "yellow banana", model="flux", tmpl=tmpl)
        assert "not a lifeless plain inanimate object" in p   # POSITIVE_GUARD


def test_sdxl_has_no_positive_guard():
    p = build_creature_prompt("banana", "yellow banana", model="sdxl", tmpl="body")
    assert "not a lifeless plain inanimate object" not in p


def test_flux_no_desc_has_no_empty_parens():
    p = build_creature_prompt("banana", "", model="flux", tmpl="themed")
    assert "()" not in p


def test_registry_keys():
    assert set(MODELS) == {"sdxl", "flux"}
    assert set(TEMPLATES) == {"body", "themed"}
```

기존 테스트 `test_creature_prompt_injects_object_and_description`, `test_creature_prompt_no_description_has_no_empty_parens`, `test_creature_prompt_generic_when_no_key`, `test_safe_strips_braces_control_and_caps_length`는 **그대로 둔다**(기본값 경로로 통과해야 함).

- [ ] **Step 2: Run tests to verify they fail**

Run: `DEBUG=false pytest tests/test_fal_gen.py -v`
Expected: 새 테스트가 FAIL — `ImportError: cannot import name 'MODELS'` 또는 `build_creature_prompt() got an unexpected keyword argument 'model'`.

- [ ] **Step 3: Implement registry + templates + refactor `build_creature_prompt`**

`apps/backend/app/integrations/fal_gen.py`의 import 블록에 `dataclass` 추가:

```python
from __future__ import annotations

import re
from dataclasses import dataclass

import httpx
```

상단 튜닝 상수 블록(현 `T2I_MODEL`…`CREATURE_TEMPLATE_NO_DESC`…`NEGATIVE_PROMPT`…`GENERIC_OBJECT`)을 아래로 교체. **`T2I_MODEL`/`NUM_INFERENCE_STEPS`는 Task 2에서 제거하므로 지금은 남겨둔다**(현 `generate()`가 아직 사용):

```python
# ── t2i 튜닝 상수(값만 바꿔 반복) ─────────────────────────────────
T2I_MODEL = "fal-ai/fast-sdxl"          # (Task 2에서 registry로 대체 후 제거)
NUM_INFERENCE_STEPS = 30                 # (Task 2에서 제거)
IMAGE_SIZE = "square_hd"


@dataclass(frozen=True)
class ModelSpec:
    model_id: str           # fal 모델 id
    supports_negative: bool  # negative_prompt 지원 여부(Flux=False)
    steps: int              # num_inference_steps(모델별 최적 상수)


# A/B 노브: 키만 화이트리스트(엔드포인트가 검증).
MODELS = {
    "sdxl": ModelSpec("fal-ai/fast-sdxl", supports_negative=True, steps=30),
    "flux": ModelSpec("fal-ai/flux/dev", supports_negative=False, steps=28),
}

# {object}=canonical_key(슬러그→공백), {description}=Claude 영어 묘사.
# body(1차): 물체를 *살아있는 크리처의 바디*로. themed(2차): 크리처=주어, 물체=테마.
_BODY = (
    "an original creature character with a cute face, big expressive eyes, "
    "little arms and legs, animated mascot, brought to life; "
    "its body is made of a {object} ({description}); "
    "anthropomorphic, ornate, glowing magical aura, stylized fantasy game art, "
    "centered full body, plain background"
)
_BODY_NO_DESC = (
    "an original creature character with a cute face, big expressive eyes, "
    "little arms and legs, animated mascot, brought to life; "
    "its body is made of a {object}; "
    "anthropomorphic, ornate, glowing magical aura, stylized fantasy game art, "
    "centered full body, plain background"
)
_THEMED = (
    "an original monster character, cute mascot with a face, big eyes, "
    "arms and legs, themed after a {object} ({description}), stylized fantasy game art, "
    "centered full body, plain background"
)
_THEMED_NO_DESC = (
    "an original monster character, cute mascot with a face, big "
    "eyes, arms and legs, themed after a {object}, stylized fantasy game art, "
    "centered full body, plain background"
)
TEMPLATES = {
    "body": (_BODY, _BODY_NO_DESC),
    "themed": (_THEMED, _THEMED_NO_DESC),
}

# fast-sdxl는 negative로 회피. Flux는 negative 무시 → 회피를 positive로 부착.
NEGATIVE_PROMPT = (
    "plain object, inanimate, no face, just an object, lifeless, still life, product photo, "
    "photo, photograph, photorealistic, realistic, 3d render, "
    "separate character beside the object, multiple subjects, "
    "text, watermark, cluttered background"
)
POSITIVE_GUARD = (
    "a living creature character with a face, eyes, and limbs — not a lifeless plain "
    "inanimate object; a single subject only; clean plain background; no text or watermark"
)
GENERIC_OBJECT = "object"
# ──────────────────────────────────────────────────────────────────
```

`_UNSAFE`/`_WS`/`_safe`는 그대로 둔다. `build_creature_prompt`를 교체:

```python
def build_creature_prompt(canonical_key: str | None, description: str | None,
                          *, model: str = "sdxl", tmpl: str = "body") -> str:
    obj = _safe(canonical_key).replace("_", " ").strip() or GENERIC_OBJECT
    desc = _safe(description)
    with_desc, no_desc = TEMPLATES[tmpl]
    prompt = (with_desc if desc else no_desc).format(object=obj, description=desc)
    if not MODELS[model].supports_negative:   # Flux 등: 회피를 positive로
        prompt = f"{prompt}; {POSITIVE_GUARD}"
    return prompt
```

`generate()`는 이 Task에서 손대지 않는다(여전히 `build_creature_prompt(canonical_key, description)` 기본값 호출 → 동작 동일).

- [ ] **Step 4: Run tests to verify they pass**

Run: `DEBUG=false pytest tests/test_fal_gen.py -v`
Expected: PASS (신규 + 기존 4개 모두).

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_fal_gen.py
git commit -m "feat(fal_gen): model·tmpl variant registry + Flux POSITIVE_GUARD"
```

---

## Task 2: fal_gen — `_build_args` + `generate(model, tmpl, guidance)`

**Files:**
- Modify: `apps/backend/app/integrations/fal_gen.py`
- Test: `apps/backend/tests/test_fal_gen.py`

- [ ] **Step 1: Write the failing tests**

`apps/backend/tests/test_fal_gen.py`에 추가(import 줄에 `_build_args` 추가):

```python
from app.integrations.fal_gen import _build_args  # 기존 import 줄에 합쳐도 됨


def test_build_args_sdxl_has_negative_no_guidance_when_none():
    a = _build_args("banana", "yellow banana", seed=0, model="sdxl", tmpl="body",
                    guidance=None)
    assert a["negative_prompt"]                  # sdxl은 negative 사용
    assert a["num_inference_steps"] == 30
    assert "guidance_scale" not in a             # None → 미전달(무회귀)
    assert a["seed"] == 0 and a["prompt"]


def test_build_args_flux_no_negative_steps28():
    a = _build_args("banana", "yellow banana", seed=1, model="flux", tmpl="body",
                    guidance=None)
    assert "negative_prompt" not in a            # Flux는 negative 미전달
    assert a["num_inference_steps"] == 28
    assert "guidance_scale" not in a


def test_build_args_guidance_passed_through():
    a = _build_args("banana", "yellow banana", seed=0, model="flux", tmpl="themed",
                    guidance=5.0)
    assert a["guidance_scale"] == 5.0
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `DEBUG=false pytest tests/test_fal_gen.py -k build_args -v`
Expected: FAIL — `cannot import name '_build_args'`.

- [ ] **Step 3: Implement `_build_args` and refactor `generate()`**

`build_creature_prompt` 아래에 `_build_args` 추가:

```python
def _build_args(canonical_key: str | None, description: str | None, *, seed: int,
                model: str, tmpl: str, guidance: float | None) -> dict:
    spec = MODELS[model]
    args: dict = {
        "prompt": build_creature_prompt(canonical_key, description, model=model, tmpl=tmpl),
        "image_size": IMAGE_SIZE,
        "num_inference_steps": spec.steps,
        "seed": seed,
    }
    if spec.supports_negative:
        args["negative_prompt"] = NEGATIVE_PROMPT   # Flux엔 미포함(무시되므로)
    if guidance is not None:
        args["guidance_scale"] = guidance           # 없으면 fal 기본값
    return args
```

`generate()`를 교체:

```python
async def generate(canonical_key: str | None, description: str | None, *,
                   seed: int = 0, model: str = "sdxl", tmpl: str = "body",
                   guidance: float | None = None) -> bytes:
    import fal_client  # 지연 임포트

    handler = await fal_client.submit_async(
        MODELS[model].model_id,
        arguments=_build_args(canonical_key, description, seed=seed, model=model,
                              tmpl=tmpl, guidance=guidance),
    )
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content
```

이제 `T2I_MODEL`·`NUM_INFERENCE_STEPS` 상수는 미사용 → **삭제**(Task 1에서 임시로 남겼던 두 줄 제거).

- [ ] **Step 4: Run tests to verify they pass**

Run: `DEBUG=false pytest tests/test_fal_gen.py -v`
Expected: PASS (전체).

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/integrations/fal_gen.py apps/backend/tests/test_fal_gen.py
git commit -m "feat(fal_gen): generate(model·tmpl·guidance) via _build_args; drop T2I_MODEL const"
```

---

## Task 3: card_pipeline — model/tmpl/guidance 전달 + seed 반환 + 로깅

**Files:**
- Modify: `apps/backend/app/services/card_pipeline.py`
- Test: `apps/backend/tests/test_card_pipeline_cache.py`

- [ ] **Step 1: Write the failing tests**

`apps/backend/tests/test_card_pipeline_cache.py` 끝에 추가:

```python
async def test_generate_art_forwards_model_tmpl_guidance(monkeypatch):
    _patch(monkeypatch)
    captured = {}

    async def fake_generate(key, desc, *, seed=0, model="sdxl", tmpl="body",
                            guidance=None):
        captured.update(model=model, tmpl=tmpl, guidance=guidance)
        return b"x"  # 무효 바이트(재시도해도 kwargs는 캡처됨)

    monkeypatch.setattr(cp, "generate", fake_generate)
    await cp.generate_art(None, b"p",
                          {**_RECOG, "canonicalKey": "banana", "description": "x"},
                          model="flux", tmpl="themed", guidance=5.0)
    assert captured == {"model": "flux", "tmpl": "themed", "guidance": 5.0}


async def test_generate_art_defaults_sdxl_body(monkeypatch):
    _patch(monkeypatch)
    captured = {}

    async def fake_generate(key, desc, *, seed=0, model="sdxl", tmpl="body",
                            guidance=None):
        captured.update(model=model, tmpl=tmpl, guidance=guidance)
        return b"x"

    monkeypatch.setattr(cp, "generate", fake_generate)
    out = await cp.generate_art(None, b"p",
                                {**_RECOG, "canonicalKey": "banana", "description": "x"})
    assert captured == {"model": "sdxl", "tmpl": "body", "guidance": None}
    assert "seed" in out   # 헤더용 seed 반환
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `DEBUG=false pytest tests/test_card_pipeline_cache.py -k "forwards or defaults_sdxl" -v`
Expected: FAIL — `generate_art() got an unexpected keyword argument 'model'`.

- [ ] **Step 3: Implement plumbing**

`apps/backend/app/services/card_pipeline.py`의 `_generate_sprite`를 교체(model/tmpl/guidance 인자 + seed 반환 + 로깅):

```python
async def _generate_sprite(canonical_key: str, description: str, *,
                           model: str = "sdxl", tmpl: str = "body",
                           guidance: float | None = None) -> tuple:
    """라벨 t2i → (sprite_base64|None, degraded, cacheable, seed). 사진 rung 없음."""
    g = guidance if guidance is not None else "default"
    for attempt in range(_T2I_RETRIES + 1):
        try:
            gen = await generate(canonical_key, description, seed=attempt,
                                 model=model, tmpl=tmpl, guidance=guidance)
        except Exception:
            logger.exception("generate_art: t2i attempt %d FAILED (fal error)", attempt)
            continue
        try:
            sprite = keep_largest_in_sprite(await remove_background(gen))
        except Exception:
            logger.warning("generate_art: rembg failed (attempt %d) → degraded 폴백",
                           attempt, exc_info=True)
            sprite = None
        if sprite is not None and validate_sprite(sprite, require_alpha=True):
            logger.info("generate_art: tier=clean model=%s tmpl=%s guidance=%s seed=%d",
                        model, tmpl, g, attempt)
            return base64.standard_b64encode(sprite).decode(), False, True, attempt
        if validate_sprite(gen, require_alpha=False):
            logger.info("generate_art: tier=pre_rembg degraded model=%s tmpl=%s guidance=%s seed=%d",
                        model, tmpl, g, attempt)
            return base64.standard_b64encode(gen).decode(), True, True, attempt
        logger.warning("generate_art: attempt %d invalid (clean·degraded 둘 다 실패)", attempt)
    logger.warning("generate_art: tier=placeholder model=%s tmpl=%s guidance=%s → null, uncacheable",
                   model, tmpl, g)
    return None, True, False, _T2I_RETRIES
```

`generate_art`를 교체:

```python
async def generate_art(session, photo_bytes: bytes, recognition: dict, *,
                       force: bool = False, model: str = "sdxl", tmpl: str = "body",
                       guidance: float | None = None) -> dict:
    key = canonical_slug(str(recognition.get("canonicalKey", "")))
    description = str(recognition.get("description", ""))
    sprite_b64, degraded, cacheable, seed = await _generate_sprite(
        key, description, model=model, tmpl=tmpl, guidance=guidance)
    card = dict(recognition)
    card["spriteBase64"] = sprite_b64
    logger.info("generate_art: done key=%s model=%s tmpl=%s guidance=%s seed=%s "
                "degraded=%s cacheable=%s force=%s", key or "-", model, tmpl,
                guidance if guidance is not None else "default", seed, degraded,
                cacheable, force)
    if key and cacheable:
        jpeg = normalize_to_jpeg(photo_bytes)         # A2 source only
        vals = repo.card_to_values(
            card, key=key,
            source_b64=base64.standard_b64encode(jpeg).decode(), degraded=degraded)
        item = await repo.upsert(session, values=vals, force=force)
        return {"card": repo.item_to_card(item), "seed": seed}
    return {"card": card, "seed": seed}
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `DEBUG=false pytest tests/test_card_pipeline_cache.py -v`
Expected: PASS (신규 2 + 기존 전부 — `out["seed"]` 추가는 기존 단언과 무관).

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/services/card_pipeline.py apps/backend/tests/test_card_pipeline_cache.py
git commit -m "feat(pipeline): thread model·tmpl·guidance to generate; return seed; log config"
```

---

## Task 4: cards endpoint — 쿼리 파라미터 + 검증(400) + `X-Gen-Config` 헤더

**Files:**
- Modify: `apps/backend/app/routers/cards.py`
- Test: `apps/backend/tests/test_cards_endpoint.py`

- [ ] **Step 1: Write the failing tests + 기존 fixture 갱신**

`apps/backend/tests/test_cards_endpoint.py`의 기존 `client` fixture 안 `fake_art` 시그니처를 새 kwargs 수용으로 교체(안 하면 기존 `test_generate_art_placeholder_null_sprite`가 깨짐):

```python
    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}
```

파일 끝에 새 테스트 추가:

```python
def test_generate_art_forwards_query_params(monkeypatch):
    captured = {}

    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        captured.update(force=force, model=model, tmpl=tmpl, guidance=guidance)
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}

    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    recog = {"name": "t", "element": "metal", "attack": 25, "health": 25, "speed": 25,
             "special": 25, "effect": "none", "rarity": "common",
             "canonicalKey": "banana", "description": "x"}
    try:
        c = TestClient(app)
        r = c.post("/api/v1/cards/generate-art?model=flux&tmpl=themed&guidance=5&force=true",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                   data={"recognition": json.dumps(recog)})
        assert r.status_code == 200
        assert captured == {"force": True, "model": "flux", "tmpl": "themed",
                            "guidance": 5.0}
        assert r.headers["X-Gen-Config"] == "model=flux;tmpl=themed;guidance=5.0;seed=0"
    finally:
        app.dependency_overrides.clear()


def test_generate_art_default_header(monkeypatch):
    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}

    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    recog = {"name": "t", "element": "metal", "attack": 25, "health": 25, "speed": 25,
             "special": 25, "effect": "none", "rarity": "common",
             "canonicalKey": "banana", "description": "x"}
    try:
        c = TestClient(app)
        r = c.post("/api/v1/cards/generate-art",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                   data={"recognition": json.dumps(recog)})
        assert r.status_code == 200
        assert r.headers["X-Gen-Config"] == "model=sdxl;tmpl=body;guidance=default;seed=0"
    finally:
        app.dependency_overrides.clear()


@pytest.mark.parametrize("qs", ["model=foo", "tmpl=bar", "guidance=99", "guidance=0.5"])
def test_generate_art_invalid_params_400(monkeypatch, qs):
    async def fake_art(session, data, recog, *, force=False, model="sdxl",
                       tmpl="body", guidance=None):
        return {"card": {**recog, "spriteBase64": None}, "seed": 0}

    monkeypatch.setattr(cards_mod, "generate_art", fake_art)
    app.dependency_overrides[get_session] = lambda: None
    recog = {"name": "t", "element": "metal", "attack": 25, "health": 25, "speed": 25,
             "special": 25, "effect": "none", "rarity": "common",
             "canonicalKey": "banana", "description": "x"}
    try:
        c = TestClient(app)
        r = c.post(f"/api/v1/cards/generate-art?{qs}",
                   files={"photo": ("p.jpg", b"\xff\xd8x", "image/jpeg")},
                   data={"recognition": json.dumps(recog)})
        assert r.status_code == 400
    finally:
        app.dependency_overrides.clear()
```

- [ ] **Step 2: Run tests to verify they fail**

Run: `DEBUG=false pytest tests/test_cards_endpoint.py -v`
Expected: 새 테스트 FAIL — 헤더 없음(`KeyError: 'X-Gen-Config'`) / 잘못된 값이 400 아님.

- [ ] **Step 3: Implement endpoint params + 검증 + 헤더**

`apps/backend/app/routers/cards.py`의 import에 `Response` + `fal_gen` 추가:

```python
from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile
```
```python
from app.integrations import fal_gen
```

`generate_art_endpoint`를 교체:

```python
@router.post("/generate-art", response_model=CardPayload)
async def generate_art_endpoint(response: Response, photo: UploadFile = File(...),
                                recognition: str = Form(...), force: bool = False,
                                model: str = "sdxl", tmpl: str = "body",
                                guidance: float | None = None,
                                session: AsyncSession = Depends(get_session)):
    # 값 검증(수동 → 422 아닌 400 일관). 사진 읽기 전 fail-fast.
    if model not in fal_gen.MODELS:
        raise HTTPException(status_code=400, detail=f"model은 {sorted(fal_gen.MODELS)} 중 하나")
    if tmpl not in fal_gen.TEMPLATES:
        raise HTTPException(status_code=400, detail=f"tmpl은 {sorted(fal_gen.TEMPLATES)} 중 하나")
    if guidance is not None and not (1.0 <= guidance <= 20.0):
        raise HTTPException(status_code=400, detail="guidance는 1.0~20.0")
    data = await photo.read()
    if not data:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        recog = RecognitionInput.model_validate_json(recognition).model_dump()
    except Exception:
        raise HTTPException(status_code=400, detail="잘못된 인식 데이터") from None
    try:
        out = await generate_art(session, data, recog, force=force, model=model,
                                 tmpl=tmpl, guidance=guidance)
    except Exception:
        logger.exception("generate-art failed")
        raise HTTPException(status_code=502, detail="art generation failed") from None
    g_str = "default" if guidance is None else str(guidance)
    response.headers["X-Gen-Config"] = (
        f"model={model};tmpl={tmpl};guidance={g_str};seed={out.get('seed', 0)}")
    return CardPayload(**out["card"])
```

- [ ] **Step 4: Run tests to verify they pass**

Run: `DEBUG=false pytest tests/test_cards_endpoint.py -v`
Expected: PASS (신규 + 기존 전부).

- [ ] **Step 5: Commit**

```bash
git add apps/backend/app/routers/cards.py apps/backend/tests/test_cards_endpoint.py
git commit -m "feat(api): generate-art model·tmpl·guidance query params (400 검증) + X-Gen-Config 헤더"
```

---

## Task 5: 전체 테스트 + 정리

**Files:** 없음(검증만).

- [ ] **Step 1: 전체 백엔드 테스트**

Run: `DEBUG=false pytest -q`
Expected: 전부 PASS(repo 통합 테스트는 `snapforge_test` DB/pgvector 필요 — 안 띄웠으면 해당만 skip/에러는 무관 표시. 신규 변경은 전부 순수/mock이라 통과).

- [ ] **Step 2: 회귀 sanity(수동 확인)**

`fal_gen.py`에 `T2I_MODEL`/`NUM_INFERENCE_STEPS` 잔존 참조 없음 확인:
Run: `grep -rn "T2I_MODEL\|NUM_INFERENCE_STEPS" apps/backend/app`
Expected: 출력 없음.

- [ ] **Step 3: 기기 A/B(사용자, 코드 외)**

cloudflared 터널 켜고 실기기 `flutter run --release`로 recognize → 같은 사진을 curl로
`generate-art?model=…&tmpl=…&guidance=…&force=true` 다조합 → `X-Gen-Config` 헤더로
PNG 파일명 매핑해 눈으로 비교. 승자 조합을 후속 PR에서 코드 기본값으로 승격.

---

## Self-Review

**1. Spec coverage**
- §1 파라미터 표면(model/tmpl/guidance, 400) → Task 4. ✓
- §2 fal_gen registry(ModelSpec/MODELS/TEMPLATES/POSITIVE_GUARD/steps) → Task 1. ✓
- §3 build_creature_prompt(guard 양 템플릿) → Task 1. ✓
- §4 generate/_build_args(negative 조건부·guidance omit-or-pass·steps) → Task 2. ✓
- §5 배선 → Task 3. ✓
- §6 로깅 + X-Gen-Config 헤더(seed 반환) → Task 3(로깅·seed) + Task 4(헤더). ✓
- §7 수동 검증 400 → Task 4. ✓
- 테스트(4조합·_build_args·전달·검증·헤더) → Task 1–4. ✓
- 무회귀(sdxl/body/None=현 동작) → Task 2 무전달 보장 + 기존 테스트 유지. ✓

**2. Placeholder scan:** 모든 step에 실제 코드/명령. placeholder 없음. ✓

**3. Type consistency:** `build_creature_prompt(model, tmpl)`·`_build_args(seed, model, tmpl, guidance)`·`generate(seed, model, tmpl, guidance)`·`_generate_sprite(model, tmpl, guidance)→(b64,degraded,cacheable,seed)`·`generate_art(force, model, tmpl, guidance)→{card,seed}`·엔드포인트 쿼리명(model/tmpl/guidance) 전 Task 일관. ✓
