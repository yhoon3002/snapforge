from __future__ import annotations

import logging
from typing import Optional, Union

from fastapi import (APIRouter, BackgroundTasks, Depends, File, Form,
                     HTTPException, Response, UploadFile)
from sqlalchemy.ext.asyncio import AsyncSession

from app.core.db import get_session
from app.models.canonical_item import DEFAULT_TEMPERAMENT, utcnow
from app.schemas.card import (AttackPosePayload, AttackStatusResponse,
                              CardPayload, GeneratePoseInput, PosePayload,
                              RecognitionInput, RecognizeResponse,
                              WalkStatusResponse)
from app.services import canonical_repo as repo
from app.services import pose_pipeline
from app.integrations import fal_gen
from app.services.card_pipeline import generate_art, recognize, regenerate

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
                             typicalShape=out.get("typicalShape", ""),
                             temperament=out.get("temperament", DEFAULT_TEMPERAMENT),
                             geometryStyle=out.get("geometryStyle", ""),
                             visualFeatures=out.get("visualFeatures", ""),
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
    tshape = recog.get("typicalShape") or ""
    response.headers["X-Gen-Config"] = (
        f"model={model};tmpl={tmpl};guidance={g_str};seed={out.get('seed', 0)};"
        f"temperament={recog.get('temperament','cool')};geometry={'y' if tshape else 'n'}"
        f";geometryStyle={recog.get('geometryStyle','') or 'n'}")
    return CardPayload(**out["card"])


@router.post("/generate-pose",
            response_model=Union[WalkStatusResponse, AttackStatusResponse])
async def generate_pose(body: GeneratePoseInput, background: BackgroundTasks,
                        session: AsyncSession = Depends(get_session)):
    item = await repo.get_by_key(session, body.canonicalKey)
    if item is None:
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    # kind="walk"(기본)는 walk 전용 위임 래퍼를 그대로 호출 — 기존 monkeypatch 지점
    # (pose_pipeline.request_walk) 무변경 유지, 응답도 WalkStatusResponse 그대로.
    # kind="attack"은 wire per-pose(attackStatus)로 응답 — kind별 필드명이 달라
    # response_model=Union[...]으로 OpenAPI에는 anyOf로 노출(코드젠 클라 대비).
    if body.kind == "walk":
        status = await pose_pipeline.request_walk(session, item, background, utcnow())
        return WalkStatusResponse(walkStatus=status)
    status = await pose_pipeline.request_pose(session, item, body.kind, background,
                                              utcnow())
    return AttackStatusResponse(attackStatus=status)


@router.get("/pose/{key}",
           response_model=Union[PosePayload, AttackPosePayload])
async def get_pose(key: str, kind: str = "walk",
                   session: AsyncSession = Depends(get_session)):
    item = await repo.get_by_key(session, key)
    if item is None:
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    if kind == "walk":
        status = item.walk_status or "none"
        sprite = item.walk_sprite_base64 if status == "ready" else None
        return PosePayload(walkStatus=status, walkSpriteBase64=sprite,
                           walkRetryCount=item.walk_retry_count or 0)
    # kind="attack": wire per-pose(attackStatus/attackSpriteBase64), walk_status 동형.
    status = item.attack_status or "none"
    sprite = item.attack_sprite_base64 if status == "ready" else None
    return AttackPosePayload(attackStatus=status, attackSpriteBase64=sprite,
                             attackRetryCount=item.attack_retry_count or 0)


@router.post("/pose/{key}/retry",
            response_model=Union[WalkStatusResponse, AttackStatusResponse])
async def retry_pose(key: str, background: BackgroundTasks, kind: str = "walk",
                     session: AsyncSession = Depends(get_session)):
    item = await repo.get_by_key(session, key)
    if item is None:
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    await repo.reset_pose(session, item, kind)                      # count=0·status=none
    status = await pose_pipeline.request_pose(session, item, kind, background, utcnow())
    if kind == "walk":
        return WalkStatusResponse(walkStatus=status)
    return AttackStatusResponse(attackStatus=status)


@router.delete("/canonical/{key}", status_code=204)
async def delete_canonical(key: str, session: AsyncSession = Depends(get_session)):
    await repo.delete_by_key(session, key)


@router.post("/canonical/{key}/regenerate", response_model=CardPayload)
async def regenerate_endpoint(key: str, response: Response,
                              model: str = fal_gen.DEFAULT_MODEL,
                              tmpl: str = fal_gen.DEFAULT_TMPL,
                              guidance: Optional[float] = fal_gen.DEFAULT_GUIDANCE,
                              session: AsyncSession = Depends(get_session)):
    if model not in fal_gen.MODELS:
        raise HTTPException(status_code=400, detail="bad model")
    if tmpl not in fal_gen.TEMPLATES:
        raise HTTPException(status_code=400, detail="bad tmpl")
    try:
        out = await regenerate(session, key, model=model, tmpl=tmpl, guidance=guidance)
    except Exception:
        logger.exception("regenerate failed")
        raise HTTPException(status_code=502, detail="art generation failed") from None
    if out["status"] == "not_found":
        raise HTTPException(status_code=404, detail="canonical_item 없음")
    if out["status"] == "no_source":
        raise HTTPException(status_code=409, detail="원본 사진 없음")
    if out["status"] == "gen_failed":
        raise HTTPException(status_code=502, detail="재생성 실패 — 원본 유지")
    response.headers["X-Gen-Config"] = f"regen;seed={out.get('seed', 0)}"
    return CardPayload(**out["card"])
