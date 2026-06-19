"""촬영→인식/생성 2콜 + canonical 캐시. recognize(싸고 빠름)/generate_art(비싼 fal·검증)."""
from __future__ import annotations

import base64
import logging

from app.integrations.claude_card import draft_card_from_photo
from app.integrations.fal_bg import remove_background
from app.integrations.fal_gen import characterize
from app.services import canonical_repo as repo
from app.services.canonical_key import canonical_slug
from app.services.card_normalize import normalize_card
from app.services.image_normalize import normalize_to_jpeg
from app.services.object_isolate import (
    crop_to_main_object,
    keep_largest_in_sprite,
    main_object_cover,
)
from app.services.sprite_validate import validate_sprite

logger = logging.getLogger(__name__)

_RECOG_KEYS = ("name", "element", "attack", "health", "speed", "special",
               "effect", "rarity")

# 메인 물체가 이 비율 미만이면 retake(Claude 호출 안 함 → 비용 절감).
_RETAKE_MIN_COVER = 0.03
_RETAKE_MESSAGE = "물체가 잘 안 보여요 — 조준 박스 안에 두고 다시 찍어주세요"


def _recog_from_card(card: dict) -> dict:
    return {k: card[k] for k in _RECOG_KEYS}


async def recognize(session, photo_bytes: bytes, media_type: str, *,
                    force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    # 비용 게이트: Claude *전에* rembg로 메인 물체 유무 확인. rembg 에러 시 fail-open(진행).
    try:
        mask = await remove_background(jpeg)
        cover = main_object_cover(mask)
    except Exception:
        logger.warning("recognize: gate skipped (rembg error)", exc_info=True)
        cover = 1.0
    if cover < _RETAKE_MIN_COVER:
        logger.info("recognize: retake (no main object, cover=%.3f)", cover)
        return {"status": "retake", "card": None, "canonicalKey": "",
                "message": _RETAKE_MESSAGE}

    draft = await draft_card_from_photo(jpeg, "image/jpeg")
    card = normalize_card(draft)
    key = canonical_slug(str(draft.get("canonical_key", "")))
    if key and not force:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await repo.bump_capture(session, item)
            full = repo.item_to_card(item)
            logger.info("recognize: HIT key=%s", key)
            return {"status": "hit", "card": full, "canonicalKey": key}
    logger.info("recognize: MISS key=%s (cover=%.3f)", key or "-", cover)
    return {"status": "miss", "card": _recog_from_card(card), "canonicalKey": key}


async def _sprite_with_fallback(jpeg: bytes, canonical_key: str) -> tuple[str, bool, bool]:
    """메인 물체 격리 + fal+rembg → (sprite_base64, degraded, cacheable). 검증 사다리.

    격리: fal *전* rembg 마스크로 메인 물체 크롭 → fal *후* keep-largest로 잔여 떨굼.
    진단 로그: characterize 호출/성공/실패 + 어느 fallback 단을 썼는지(clean/pre_rembg/photo).
    """
    # 크롭은 격리(품질) 단계 — rembg 마스크가 실패해도 fal까지 막지 않게 fail-soft(uncropped).
    try:
        mask = await remove_background(jpeg)        # 메인 물체 마스크(원본)
        cropped = crop_to_main_object(jpeg, mask)   # fal 전 크롭(격리)
    except Exception:
        logger.warning("generate_art: crop-mask rembg failed → uncropped", exc_info=True)
        cropped = jpeg
    logger.info("generate_art: characterize start (key=%s, %d bytes)",
                canonical_key or "-", len(cropped))
    try:
        fal_img = await characterize(cropped, "image/jpeg", canonical_key=canonical_key)
    except Exception:
        # 주의: locals를 캡처하는 로그 핸들러(sentry/rich include_local_variables)는
        # 여기 켜지 말 것 — 프레임에 base64 data_uri/api_key가 살아있다.
        logger.exception("generate_art: characterize FAILED (fal error)")
        raise
    logger.info("generate_art: characterize ok (%d bytes)", len(fal_img))
    sprite = await remove_background(fal_img)
    sprite = keep_largest_in_sprite(sprite)         # 잔여 물체 떨굼(안전망)
    if validate_sprite(sprite, require_alpha=True):
        logger.info("generate_art: tier=clean (rembg sprite valid)")
        return base64.standard_b64encode(sprite).decode(), False, True
    if validate_sprite(fal_img, require_alpha=False):
        logger.info("generate_art: tier=pre_rembg (degraded; rembg sprite invalid, fal opaque ok)")
        return base64.standard_b64encode(fal_img).decode(), True, True
    logger.warning("generate_art: tier=photo (validation failed both → uncacheable raw crop)")
    return base64.standard_b64encode(cropped).decode(), True, False


async def generate_art(session, photo_bytes: bytes, recognition: dict, *,
                       force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    key = canonical_slug(str(recognition.get("canonicalKey", "")))
    sprite_b64, degraded, cacheable = await _sprite_with_fallback(jpeg, key)
    card = dict(recognition)
    card["spriteBase64"] = sprite_b64
    logger.info("generate_art: done key=%s degraded=%s cacheable=%s force=%s",
                key or "-", degraded, cacheable, force)
    if key and cacheable:
        vals = repo.card_to_values(
            card, key=key,
            source_b64=base64.standard_b64encode(jpeg).decode(), degraded=degraded)
        item = await repo.upsert(session, values=vals, force=force)
        return {"card": repo.item_to_card(item)}  # 동시성: 승자(persisted) 카드 반환
    return {"card": card}
