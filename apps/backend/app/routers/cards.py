from __future__ import annotations

import logging
from typing import Optional

from fastapi import APIRouter, Depends, File, Form, HTTPException, Response, UploadFile
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.db import get_session
from app.schemas.card import CardPayload, RecognitionInput, RecognizeResponse
from app.services import canonical_repo as repo
from app.integrations import fal_gen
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
async def generate_art_endpoint(response: Response, photo: UploadFile = File(...),
                                recognition: str = Form(...), force: bool = False,
                                model: str = fal_gen.DEFAULT_MODEL,
                                tmpl: str = fal_gen.DEFAULT_TMPL,
                                guidance: Optional[float] = fal_gen.DEFAULT_GUIDANCE,
                                session: AsyncSession = Depends(get_session)):
    # 값 검증(수동 → 422 아닌 400 일관). 사진 읽기 전 fail-fast.
    if model not in fal_gen.MODELS:
        raise HTTPException(status_code=400, detail=f"model은 {sorted(fal_gen.MODELS)} 중 하나")
    if tmpl not in fal_gen.TEMPLATES:
        raise HTTPException(status_code=400, detail=f"tmpl은 {sorted(fal_gen.TEMPLATES)} 중 하나")
    if guidance is not None and not (1.0 <= guidance <= 20.0):
        raise HTTPException(status_code=400, detail="guidance는 1.0~20.0")
    data = await photo.read()
    if not data:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        recog = RecognitionInput.model_validate_json(recognition).model_dump()
    except Exception:
        raise HTTPException(status_code=400, detail="잘못된 인식 데이터") from None
    try:
        out = await generate_art(session, data, recog, force=force, model=model,
                                 tmpl=tmpl, guidance=guidance)
    except Exception:
        logger.exception("generate-art failed")
        raise HTTPException(status_code=502, detail="art generation failed") from None
    g_str = "default" if guidance is None else str(guidance)
    response.headers["X-Gen-Config"] = (
        f"model={model};tmpl={tmpl};guidance={g_str};seed={out.get('seed', 0)}")
    return CardPayload(**out["card"])


@router.delete("/canonical/{key}", status_code=204)
async def delete_canonical(key: str, session: AsyncSession = Depends(get_session)):
    await repo.delete_by_key(session, key)
