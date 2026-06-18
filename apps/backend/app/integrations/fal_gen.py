"""사진 → fal img2img(2.5D 캐릭터화) → PNG bytes. (fal_client는 호출 시 지연 임포트)"""
import base64

import httpx

_MODEL = "fal-ai/flux/dev/image-to-image"
_PROMPT = (
    "2.5D stylized mobile-game character, the photographed object turned into "
    "a cute battle creature/mascot, full body, centered, clean studio lighting, "
    "vibrant, game asset, plain background"
)


async def characterize(photo_bytes: bytes, media_type: str) -> bytes:
    import fal_client  # 지연 임포트: FAL 미사용(①)일 땐 의존 불필요

    data_uri = f"data:{media_type};base64," + base64.standard_b64encode(photo_bytes).decode()
    handler = await fal_client.submit_async(
        _MODEL,
        arguments={"image_url": data_uri, "prompt": _PROMPT, "strength": 0.65},
    )
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content
