"""촬영→인식/생성 2콜 + canonical 캐시. recognize(싸고 빠름)/generate_art(비싼 fal·검증)."""
from __future__ import annotations

import base64

from app.integrations.claude_card import draft_card_from_photo
from app.integrations.fal_bg import remove_background
from app.integrations.fal_gen import characterize
from app.services import canonical_repo as repo
from app.services.canonical_key import canonical_slug
from app.services.card_normalize import normalize_card
from app.services.image_normalize import normalize_to_jpeg
from app.services.object_isolate import crop_to_main_object, keep_largest_in_sprite
from app.services.sprite_validate import validate_sprite

_RECOG_KEYS = ("name", "element", "attack", "health", "speed", "special",
               "effect", "rarity")


def _recog_from_card(card: dict) -> dict:
    return {k: card[k] for k in _RECOG_KEYS}


async def recognize(session, photo_bytes: bytes, media_type: str, *,
                    force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    draft = await draft_card_from_photo(jpeg, "image/jpeg")
    card = normalize_card(draft)
    key = canonical_slug(str(draft.get("canonical_key", "")))
    if key and not force:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await repo.bump_capture(session, item)
            full = repo.item_to_card(item)
            return {"status": "hit", "card": full, "canonicalKey": key}
    return {"status": "miss", "card": _recog_from_card(card), "canonicalKey": key}


async def _sprite_with_fallback(jpeg: bytes) -> tuple[str, bool, bool]:
    """메인 물체 격리 + fal+rembg → (sprite_base64, degraded, cacheable). 검증 사다리.

    격리: fal *전* rembg 마스크로 메인 물체 크롭 → fal *후* keep-largest로 잔여 떨굼.
    """
    mask = await remove_background(jpeg)            # 메인 물체 마스크(원본)
    cropped = crop_to_main_object(jpeg, mask)       # fal 전 크롭(격리)
    fal_img = await characterize(cropped, "image/jpeg")
    sprite = await remove_background(fal_img)
    sprite = keep_largest_in_sprite(sprite)         # 잔여 물체 떨굼(안전망)
    if validate_sprite(sprite, require_alpha=True):
        return base64.standard_b64encode(sprite).decode(), False, True
    if validate_sprite(fal_img, require_alpha=False):
        return base64.standard_b64encode(fal_img).decode(), True, True
    return base64.standard_b64encode(cropped).decode(), True, False


async def generate_art(session, photo_bytes: bytes, recognition: dict, *,
                       force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    sprite_b64, degraded, cacheable = await _sprite_with_fallback(jpeg)
    card = dict(recognition)
    card["spriteBase64"] = sprite_b64
    key = canonical_slug(str(recognition.get("canonicalKey", "")))
    if key and cacheable:
        vals = repo.card_to_values(
            card, key=key,
            source_b64=base64.standard_b64encode(jpeg).decode(), degraded=degraded)
        item = await repo.upsert(session, values=vals, force=force)
        return {"card": repo.item_to_card(item)}  # 동시성: 승자(persisted) 카드 반환
    return {"card": card}
