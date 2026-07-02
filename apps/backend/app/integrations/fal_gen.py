"""인식 라벨(canonical_key+description) → fal text→image(물체가 살아난 크리처) → PNG bytes.
(fal_client는 호출 시 지연 임포트. 이미지 입력 없음 — 순수 t2i.)"""
from __future__ import annotations

import base64
import re
from dataclasses import dataclass

import httpx

# ── t2i 튜닝 상수(값만 바꿔 반복) ─────────────────────────────────
IMAGE_SIZE = "square_hd"


@dataclass(frozen=True)
class ModelSpec:
    model_id: str           # fal 모델 id
    supports_negative: bool  # False=negative_prompt 무시(Flux 계열 등)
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

# 기기 A/B 승자(2026-06-24): flux × themed × guidance 3.5 = 가장 크리처다움 → 새 기본값.
# 노브(model·tmpl·guidance 쿼리 파라미터)는 유지 — 다른 물체 재튜닝용. 재튜닝 시 여기만 갱신.
DEFAULT_MODEL = "flux"
DEFAULT_TMPL = "themed"
DEFAULT_GUIDANCE = 3.5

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

_UNSAFE = re.compile(r"[{}\x00-\x1f]")
_WS = re.compile(r"\s+")


def _safe(s: str | None) -> str:
    """프롬프트 주입/포맷 깨짐 방어: {}·제어문자 제거, 공백 collapse, 200자 캡."""
    t = _UNSAFE.sub(" ", s or "")
    return _WS.sub(" ", t).strip()[:200]


def build_creature_prompt(canonical_key: str | None, description: str | None,
                          *, model: str = "sdxl", tmpl: str = "body") -> str:
    """model/tmpl은 MODELS/TEMPLATES의 키여야 함(엔드포인트가 400으로 검증;
    아니면 KeyError)."""
    obj = _safe(canonical_key).replace("_", " ").strip() or GENERIC_OBJECT
    desc = _safe(description)
    with_desc, no_desc = TEMPLATES[tmpl]
    prompt = (with_desc if desc else no_desc).format(object=obj, description=desc)
    if not MODELS[model].supports_negative:   # Flux 등: 회피를 positive로
        prompt = f"{prompt}; {POSITIVE_GUARD}"
    return prompt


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


KONTEXT_MODEL = "fal-ai/flux-kontext/dev"
# spike 검증(2026-07-02): 3형태×3seed 정체성 보존 + 걷기 성공.
WALK_INSTR = (
    "Keep this creature identical — same body shape, colors, face, and style. "
    "Change only the pose to a clear walking pose, mid-stride, legs apart. "
    "Plain background."
)


def _walk_args(image_url: str, *, seed: int) -> dict:
    """Kontext walk arg 빌더(순수·테스트 대상)."""
    return {
        "image_url": image_url,
        "prompt": WALK_INSTR,
        "num_inference_steps": 28,
        "guidance_scale": 2.5,
        "seed": seed,
    }


async def _upload_png(png: bytes) -> str:
    """로컬 PNG → fal image_url. upload_async 우선, 실패 시 data_uri 폴백."""
    import fal_client
    try:
        return await fal_client.upload_async(png, "image/png")
    except Exception:  # noqa: BLE001
        return "data:image/png;base64," + base64.standard_b64encode(png).decode()


async def generate_walk(idle_png: bytes, *, seed: int = 1) -> bytes:
    """idle 스프라이트(PNG) → Kontext walk 포즈 raw PNG. rembg는 호출측."""
    import fal_client
    image_url = await _upload_png(idle_png)
    handler = await fal_client.submit_async(
        KONTEXT_MODEL, arguments=_walk_args(image_url, seed=seed))
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content
