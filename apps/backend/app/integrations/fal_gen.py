"""인식 라벨(canonical_key+description) → fal text→image(물체가 살아난 크리처) → PNG bytes.
(fal_client는 호출 시 지연 임포트. 이미지 입력 없음 — 순수 t2i.)"""
from __future__ import annotations

import re

import httpx

# ── t2i 튜닝 상수(값만 바꿔 반복) ─────────────────────────────────
T2I_MODEL = "fal-ai/fast-sdxl"          # 기본: negative_prompt 작동
# T2I_MODEL = "fal-ai/flux/dev"          # 대안 A/B: Flux가 캐릭터를 더 잘 뽑을 수 있음.
#                                         단 negative 무시 → 회피문구를 positive에 녹여야.
NUM_INFERENCE_STEPS = 30
IMAGE_SIZE = "square_hd"
# {object}=canonical_key(슬러그→공백), {description}=Claude 영어 묘사.
# 의도: 물체를 *살아있는 크리처의 바디*로 — 얼굴·팔다리·마스코트로 끌어올리되 물체 정체성 유지
# (치약 크리처가 치약처럼은 보이게). 물체 명사 반복을 줄여 sdxl이 물체만 그리지 않게.
CREATURE_TEMPLATE = (
    "an original creature character with a cute face, big expressive eyes, "
    "little arms and legs, animated mascot, brought to life; "
    "its body is made of a {object} ({description}); "
    "anthropomorphic, ornate, glowing magical aura, stylized fantasy game art, "
    "centered full body, plain background"
)
CREATURE_TEMPLATE_NO_DESC = (  # description 없을 때 빈 괄호 방지
    "an original creature character with a cute face, big expressive eyes, "
    "little arms and legs, animated mascot, brought to life; "
    "its body is made of a {object}; "
    "anthropomorphic, ornate, glowing magical aura, stylized fantasy game art, "
    "centered full body, plain background"
)
# 2차 대안(1차로도 물체로만 나오면 위 두 상수를 이걸로 교체): 크리처=주어, 물체=테마.
# CREATURE_TEMPLATE = ("an original monster character, cute mascot with a face, big eyes, "
#     "arms and legs, themed after a {object} ({description}), stylized fantasy game art, "
#     "centered full body, plain background")
# CREATURE_TEMPLATE_NO_DESC = ("an original monster character, cute mascot with a face, big "
#     "eyes, arms and legs, themed after a {object}, stylized fantasy game art, "
#     "centered full body, plain background")
NEGATIVE_PROMPT = (
    "plain object, inanimate, no face, just an object, lifeless, still life, product photo, "
    "photo, photograph, photorealistic, realistic, 3d render, "
    "separate character beside the object, multiple subjects, "
    "text, watermark, cluttered background"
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
