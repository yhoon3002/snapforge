import logging

from fastapi import APIRouter, File, HTTPException, UploadFile

from app.schemas.card import GeneratedCardResponse
from app.services.card_pipeline import generate_card

router = APIRouter()
logger = logging.getLogger(__name__)


@router.post("/generate-from-photo", response_model=GeneratedCardResponse)
async def generate_from_photo(photo: UploadFile = File(...)) -> GeneratedCardResponse:
    photo_bytes = await photo.read()
    if not photo_bytes:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        card = await generate_card(photo_bytes, photo.content_type or "image/jpeg")
    except Exception:  # Claude/fal/파싱 실패
        logger.exception("card generation failed")  # 원인은 서버 로그(트레이스백)에만
        raise HTTPException(
            status_code=502, detail="card generation failed"
        ) from None
    return GeneratedCardResponse(**card)
