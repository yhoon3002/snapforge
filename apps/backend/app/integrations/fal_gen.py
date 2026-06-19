"""사진 → fal img2img(2.5D 캐릭터화) → PNG bytes. (fal_client는 호출 시 지연 임포트)"""
import base64

import httpx

# ── 캐릭터화 튜닝 상수(값만 바꿔 반복) ─────────────────────────────
# 모델: SDXL img2img — strength·prompt·negative_prompt 모두 지원.
# (직전엔 fal-ai/flux/dev/image-to-image였으나 FLUX dev는 negative_prompt 미지원이라 교체.
#  FLUX로 되돌리려면 아래 모델만 바꾸면 됨 — 단 그땐 NEGATIVE_PROMPT는 무시됨.)
IMG2IMG_MODEL = "fal-ai/fast-sdxl/image-to-image"
IMG2IMG_STRENGTH = 0.82  # 높을수록 원본에서 더 멀어짐(더 변형). 0~1. fal 파라미터명 = "strength".
STYLE_PROMPT = (
    "epic fantasy RPG creature, anthropomorphic fantasy character, "
    "highly detailed painterly fantasy concept art, glowing magical aura, "
    "ornate mystical runes and details, dramatic cinematic lighting, "
    "vibrant saturated colors, fantasy trading card game art, "
    "centered full body, plain background"
)
NEGATIVE_PROMPT = (
    "photo, photograph, photorealistic, realistic, 3d render, dull, flat, "
    "blurry, text, watermark, multiple objects, cluttered background"
)
# ──────────────────────────────────────────────────────────────────


async def characterize(photo_bytes: bytes, media_type: str) -> bytes:
    import fal_client  # 지연 임포트: FAL 미사용(①)일 땐 의존 불필요

    data_uri = f"data:{media_type};base64," + base64.standard_b64encode(photo_bytes).decode()
    handler = await fal_client.submit_async(
        IMG2IMG_MODEL,
        arguments={
            "image_url": data_uri,
            "prompt": STYLE_PROMPT,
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
