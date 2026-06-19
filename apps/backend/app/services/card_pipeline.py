"""촬영→카드 오케스트레이션. ①: 스프라이트=입력 사진 다운스케일 echo. ②: fal로 swap."""
import base64
import io

from PIL import Image

from app.core.config import settings
from app.integrations.claude_card import draft_card_from_photo
from app.integrations.fal_bg import remove_background
from app.integrations.fal_gen import characterize
from app.services.card_normalize import normalize_card
from app.services.image_normalize import normalize_to_jpeg


def _stub_sprite_base64(photo_bytes: bytes) -> str:
    """① 단계: 입력 사진을 512px PNG로 다운스케일해 base64. (②에서 fal 생성물로 교체)"""
    img = Image.open(io.BytesIO(photo_bytes)).convert("RGBA")
    img.thumbnail((512, 512))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return base64.standard_b64encode(buf.getvalue()).decode()


async def generate_card(photo_bytes: bytes, media_type: str) -> dict:
    # 업로드를 항상 RGB JPEG로 정규화 → Claude/fal은 media_type=image/jpeg 고정.
    # (content_type=media_type 불신: 폰이 octet-stream/HEIC/이상한 라벨을 보내도 처리.)
    jpeg = normalize_to_jpeg(photo_bytes)
    draft = await draft_card_from_photo(jpeg, "image/jpeg")
    card = normalize_card(draft)
    if settings.fal_key:
        # ② FAL 키 있으면 캐릭터화 + 배경제거
        sprite = await characterize(jpeg, "image/jpeg")
        sprite = await remove_background(sprite)
        card["spriteBase64"] = base64.standard_b64encode(sprite).decode()
    else:
        # ① 키 없으면 정규화 사진 echo(데이터 흐름 검증)
        card["spriteBase64"] = _stub_sprite_base64(jpeg)
    return card
