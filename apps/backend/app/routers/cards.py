import logging

from fastapi import APIRouter, Depends, File, Form, HTTPException, UploadFile
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.db import get_session
from app.schemas.card import CardPayload, RecognitionInput, RecognizeResponse
from app.services import canonical_repo as repo
from app.services.card_pipeline import generate_art, recognize

router = APIRouter()
logger = logging.getLogger(__name__)


@router.post("/recognize", response_model=RecognizeResponse)
async def recognize_endpoint(photo: UploadFile = File(...), force: bool = False,
                             session: AsyncSession = Depends(get_session)):
    data = await photo.read()
    if not data:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        out = await recognize(session, data, photo.content_type or "image/jpeg",
                              force=force)
    except Exception:
        logger.exception("recognize failed")
        raise HTTPException(status_code=502, detail="recognition failed") from None
    card = out.get("card")
    return RecognizeResponse(status=out["status"],
                             card=CardPayload(**card) if card else None,
                             canonicalKey=out.get("canonicalKey", ""),
                             description=out.get("description", ""),
                             message=out.get("message"))


@router.post("/generate-art", response_model=CardPayload)
async def generate_art_endpoint(photo: UploadFile = File(...),
                                recognition: str = Form(...), force: bool = False,
                                session: AsyncSession = Depends(get_session)):
    data = await photo.read()
    if not data:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        recog = RecognitionInput.model_validate_json(recognition).model_dump()
    except Exception:
        raise HTTPException(status_code=400, detail="잘못된 인식 데이터") from None
    try:
        out = await generate_art(session, data, recog, force=force)
    except Exception:
        logger.exception("generate-art failed")
        raise HTTPException(status_code=502, detail="art generation failed") from None
    return CardPayload(**out["card"])


@router.delete("/canonical/{key}", status_code=204)
async def delete_canonical(key: str, session: AsyncSession = Depends(get_session)):
    await repo.delete_by_key(session, key)
