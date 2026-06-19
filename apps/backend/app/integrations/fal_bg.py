"""PNG bytes → fal rembg → 투명 PNG bytes. (fal_client 지연 임포트)"""
import base64

import httpx


async def remove_background(png_bytes: bytes) -> bytes:
    import fal_client

    data_uri = "data:image/png;base64," + base64.standard_b64encode(png_bytes).decode()
    handler = await fal_client.submit_async(
        "fal-ai/imageutils/rembg", arguments={"image_url": data_uri})
    result = await handler.get()
    async with httpx.AsyncClient() as c:
        r = await c.get(result["image"]["url"])
        r.raise_for_status()
        return r.content
