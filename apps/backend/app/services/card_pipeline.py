"""촬영→인식/생성 2콜 + canonical 캐시. 생성은 라벨 기반 t2i(사진 비의존)."""
from __future__ import annotations

import base64
import logging

from app.integrations.claude_card import draft_card_from_photo
from app.integrations.fal_bg import remove_background
from app.integrations.fal_gen import (DEFAULT_GUIDANCE, DEFAULT_MODEL,
                                       DEFAULT_TMPL, generate)
from app.integrations.fal_gen import _safe as _safe_text  # 프롬프트 살균 재사용
from app.models.canonical_item import DEFAULT_TEMPERAMENT, TEMPERAMENTS
from app.services import canonical_repo as repo
from app.services.canonical_key import canonical_slug
from app.services.card_normalize import normalize_card
from app.services.image_normalize import normalize_to_jpeg
from app.services.object_isolate import keep_largest_in_sprite, main_object_cover
from app.services.sprite_validate import validate_sprite

logger = logging.getLogger(__name__)

_RECOG_KEYS = ("name", "element", "attack", "health", "speed", "special",
               "effect", "rarity", "attackType")
_RETAKE_MIN_COVER = 0.03
_RETAKE_EMPTY = "물체가 잘 안 보여요 — 조준 박스 안에 두고 다시 찍어주세요"
_RETAKE_UNIDENTIFIED = "물체를 특정하지 못했어요 — 또렷하게 다시 찍어주세요"
_T2I_RETRIES = 1  # 최초 + 재시도 → 최대 2회

_MAX_VISUAL_FEATURES = 4


def _recog_from_card(card: dict) -> dict:
    return {k: card[k] for k in _RECOG_KEYS}


def _coerce_temperament(t) -> str:
    return t if t in TEMPERAMENTS else DEFAULT_TEMPERAMENT


def _coerce_visual_features(v) -> str:
    """카테고리-전형 색/마킹 시각 시그니처. list|str 모두 허용 → 각 _safe·빈값 제거·≤4개
    콤마-join. 순수 코스메틱(아트 프롬프트 전용)·개체색 아님. 빈 값 → ''."""
    parts = v if isinstance(v, (list, tuple)) else str(v or "").split(",")
    cleaned = [s for s in (_safe_text(str(p)) for p in parts) if s][:_MAX_VISUAL_FEATURES]
    return ", ".join(cleaned)


def _retake(msg: str) -> dict:
    return {"status": "retake", "card": None, "canonicalKey": "",
            "description": "", "typicalShape": "", "temperament": DEFAULT_TEMPERAMENT,
            "geometryStyle": "", "visualFeatures": "", "message": msg}


async def recognize(session, photo_bytes: bytes, media_type: str, *,
                    force: bool = False) -> dict:
    jpeg = normalize_to_jpeg(photo_bytes)
    # 빈 프레임 게이트(Claude 전, fail-open)
    try:
        mask = await remove_background(jpeg)
        cover = main_object_cover(mask)
    except Exception:
        logger.warning("recognize: gate skipped (rembg error)", exc_info=True)
        cover = 1.0
    if cover < _RETAKE_MIN_COVER:
        logger.info("recognize: retake (no main object, cover=%.3f)", cover)
        return _retake(_RETAKE_EMPTY)

    draft = await draft_card_from_photo(jpeg, "image/jpeg")
    card = normalize_card(draft)
    key = canonical_slug(str(draft.get("canonical_key", "")))
    description = str(draft.get("description", ""))
    typical_shape = _safe_text(str(draft.get("typicalShape", "")))
    temperament = _coerce_temperament(draft.get("temperament"))
    from app.services.canonical_repo import _coerce_geometry_style
    geometry_style = _coerce_geometry_style(draft.get("geometryStyle")) or ""
    visual_features = _coerce_visual_features(draft.get("visualFeatures"))
    if not key:   # 라벨 없음 → 생성 앵커·캐시키 부재 → 사진 아니라 retake
        logger.info("recognize: retake (no canonical_key)")
        return _retake(_RETAKE_UNIDENTIFIED)
    if not force:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await repo.bump_capture(session, item)
            logger.info("recognize: HIT key=%s", key)
            return {"status": "hit", "card": repo.item_to_card(item),
                    "canonicalKey": key, "description": description,
                    "typicalShape": typical_shape, "temperament": temperament,
                    "geometryStyle": geometry_style,
                    "visualFeatures": visual_features}
    logger.info("recognize: MISS key=%s", key)
    return {"status": "miss", "card": _recog_from_card(card),
            "canonicalKey": key, "description": description,
            "typicalShape": typical_shape, "temperament": temperament,
            "geometryStyle": geometry_style,
            "visualFeatures": visual_features}


async def _generate_sprite(canonical_key: str, description: str, *,
                           model: str = DEFAULT_MODEL, tmpl: str = DEFAULT_TMPL,
                           guidance: float | None = DEFAULT_GUIDANCE,
                           geometry: str | None = None,
                           temperament: str | None = None,
                           features: str | None = None) -> tuple:
    """라벨 t2i → (sprite_base64|None, degraded, cacheable, seed). 사진 rung 없음."""
    g = guidance if guidance is not None else "default"
    for attempt in range(_T2I_RETRIES + 1):
        try:
            gen = await generate(canonical_key, description, seed=attempt,
                                 model=model, tmpl=tmpl, guidance=guidance,
                                 geometry=geometry, temperament=temperament,
                                 features=features)
        except Exception:
            logger.exception("generate_art: t2i attempt %d FAILED (fal error)", attempt)
            continue
        try:
            sprite = keep_largest_in_sprite(await remove_background(gen))
        except Exception:
            logger.warning("generate_art: rembg failed (attempt %d) → degraded 폴백",
                           attempt, exc_info=True)
            sprite = None
        if sprite is not None and validate_sprite(sprite, require_alpha=True):
            logger.info("generate_art: tier=clean model=%s tmpl=%s guidance=%s seed=%d",
                        model, tmpl, g, attempt)
            return base64.standard_b64encode(sprite).decode(), False, True, attempt
        if validate_sprite(gen, require_alpha=False):
            logger.info("generate_art: tier=pre_rembg degraded model=%s tmpl=%s guidance=%s seed=%d",
                        model, tmpl, g, attempt)
            return base64.standard_b64encode(gen).decode(), True, True, attempt
        logger.warning("generate_art: attempt %d invalid (clean·degraded 둘 다 실패)", attempt)
    logger.warning("generate_art: tier=placeholder model=%s tmpl=%s guidance=%s → null, uncacheable",
                   model, tmpl, g)
    # placeholder: 마지막 시도 인덱스를 명목 seed로 반환(이미지 생성 안 됨).
    return None, True, False, _T2I_RETRIES


async def generate_art(session, photo_bytes: bytes, recognition: dict, *,
                       force: bool = False, model: str = DEFAULT_MODEL,
                       tmpl: str = DEFAULT_TMPL,
                       guidance: float | None = DEFAULT_GUIDANCE) -> dict:
    key = canonical_slug(str(recognition.get("canonicalKey", "")))
    description = str(recognition.get("description", ""))
    typical_shape = str(recognition.get("typicalShape", "")) or None
    temperament = recognition.get("temperament")
    features = recognition.get("visualFeatures")
    sprite_b64, degraded, cacheable, seed = await _generate_sprite(
        key, description, model=model, tmpl=tmpl, guidance=guidance,
        geometry=typical_shape, temperament=temperament, features=features)
    card = dict(recognition)
    card["spriteBase64"] = sprite_b64
    # card_to_values가 card["typicalShape"]/card["temperament"]를 저장(dict(recognition)에 이미 포함)
    logger.info("generate_art: done key=%s model=%s tmpl=%s guidance=%s seed=%s "
                "degraded=%s cacheable=%s force=%s", key or "-", model, tmpl,
                guidance if guidance is not None else "default", seed, degraded,
                cacheable, force)
    if key and cacheable:
        jpeg = normalize_to_jpeg(photo_bytes)         # A2 source only
        vals = repo.card_to_values(
            card, key=key,
            source_b64=base64.standard_b64encode(jpeg).decode(), degraded=degraded)
        item = await repo.upsert(session, values=vals, force=force)
        return {"card": repo.item_to_card(item), "seed": seed}
    return {"card": card, "seed": seed}


async def regenerate(session, key: str, *, model: str = DEFAULT_MODEL,
                     tmpl: str = DEFAULT_TMPL,
                     guidance: float | None = DEFAULT_GUIDANCE) -> dict:
    """저장 원본 사진 재인식 → 코스메틱만 취함 → generate-then-swap. 정체성 불변."""
    from app.services.canonical_repo import _coerce_geometry_style
    item = await repo.get_by_key(session, key)
    if item is None:
        return {"status": "not_found"}
    if not item.source_image_base64:
        return {"status": "no_source"}
    photo = base64.standard_b64decode(item.source_image_base64)
    draft = await draft_card_from_photo(normalize_to_jpeg(photo), "image/jpeg")
    description = str(draft.get("description", ""))
    typical_shape = _safe_text(str(draft.get("typicalShape", ""))) or None
    geometry_style = _coerce_geometry_style(draft.get("geometryStyle"))
    temperament = _coerce_temperament(draft.get("temperament"))
    visual_features = _coerce_visual_features(draft.get("visualFeatures")) or None
    sprite_b64, degraded, cacheable, seed = await _generate_sprite(
        key, description, model=model, tmpl=tmpl, guidance=guidance,
        geometry=typical_shape, temperament=temperament, features=visual_features)
    if sprite_b64 is None or not cacheable:   # placeholder → 커밋 안 함
        logger.warning("regenerate: gen failed key=%s → 원본 유지", key)
        return {"status": "gen_failed"}
    await repo.apply_regeneration(session, item, sprite_b64=sprite_b64,
        typical_shape=typical_shape, geometry_style=geometry_style,
        temperament=temperament, visual_features=visual_features)
    item = await repo.get_by_key(session, key)
    return {"status": "ok", "card": repo.item_to_card(item), "seed": seed}
