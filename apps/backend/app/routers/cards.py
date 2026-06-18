from fastapi import APIRouter, File, HTTPException, UploadFile

from app.schemas.card import GeneratedCardResponse
from app.services.card_pipeline import generate_card

router = APIRouter()


@router.post("/generate-from-photo", response_model=GeneratedCardResponse)
async def generate_from_photo(photo: UploadFile = File(...)) -> GeneratedCardResponse:
    photo_bytes = await photo.read()
    if not photo_bytes:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        card = await generate_card(photo_bytes, photo.content_type or "image/jpeg")
    except Exception as e:  # Claude/fal/파싱 실패
        raise HTTPException(status_code=502, detail=f"카드 생성 실패: {e}") from e
    return GeneratedCardResponse(**card)
