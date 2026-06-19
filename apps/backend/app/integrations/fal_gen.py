"""사진 → fal img2img(물체 자체를 판타지화) → PNG bytes. (fal_client는 호출 시 지연 임포트)"""
from __future__ import annotations

import base64

import httpx

# ── 판타지화 튜닝 상수(값만 바꿔 반복) ─────────────────────────────
# 모델: SDXL img2img — strength·prompt·negative_prompt 모두 지원.
# (직전엔 fal-ai/flux/dev/image-to-image였으나 FLUX dev는 negative_prompt 미지원이라 교체.
#  FLUX로 되돌리려면 아래 모델만 바꾸면 됨 — 단 그땐 NEGATIVE_PROMPT는 무시됨.)
IMG2IMG_MODEL = "fal-ai/fast-sdxl/image-to-image"
IMG2IMG_STRENGTH = 0.82  # 높을수록 원본에서 더 멀어짐(더 변형). 0~1. fal 파라미터명 = "strength".
# 의도: *물체 자체*를 판타지 아티팩트로 변형(별도 캐릭터/생물을 그리지 않게).
# {object} = 인식된 canonical_key(언더스코어→공백). "creature/character/portrait" 류 금지.
STYLE_TEMPLATE = (
    "epic fantasy magical {object}, ornate enchanted {object}, "
    "glowing arcane runes, mystical fantasy artifact, intricate ornamentation, "
    "dramatic cinematic lighting, vibrant, stylized fantasy game art, "
    "centered, plain background"
)
GENERIC_OBJECT = "object"  # canonical_key 없을 때 폴백
NEGATIVE_PROMPT = (
    "creature, character, person, humanoid, figure, face, separate subject, "
    "drawing on screen, screen content, "
    "photo, photograph, photorealistic, realistic, 3d render, dull, flat, "
    "blurry, text, watermark, multiple objects, cluttered background"
)
# ──────────────────────────────────────────────────────────────────


def build_prompt(canonical_key: str | None) -> str:
    """canonical_key를 prompt-friendly로(coffee_mug→'coffee mug') 템플릿에 주입."""
    obj = (canonical_key or "").replace("_", " ").strip() or GENERIC_OBJECT
    return STYLE_TEMPLATE.format(object=obj)


async def characterize(photo_bytes: bytes, media_type: str,
                       canonical_key: str | None = None) -> bytes:
    import fal_client  # 지연 임포트: FAL 미사용(①)일 땐 의존 불필요

    data_uri = f"data:{media_type};base64," + base64.standard_b64encode(photo_bytes).decode()
    handler = await fal_client.submit_async(
        IMG2IMG_MODEL,
        arguments={
            "image_url": data_uri,
            "prompt": build_prompt(canonical_key),
            "negative_prompt": NEGATIVE_PROMPT,
            "strength": IMG2IMG_STRENGTH,
        },
    )
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content
