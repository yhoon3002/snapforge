"""canonical_item 캐시 repo. UNIQUE(canonical_key) + ON CONFLICT 동시성·force 덮어쓰기."""
from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import delete as sa_delete
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.canonical_item import (ATTACK_MELEE, CanonicalItem,
    DEFAULT_TEMPERAMENT, GEOMETRY_STYLES, TEMPERAMENTS)
from app.models.enums import ElementType, Rarity

_UPSERT_COLS = (
    "canonical_name", "element_type", "rarity",
    "base_attack", "base_health", "base_speed", "base_special",
    "canonical_key", "effect_key", "attack_type",
    "sprite_base64", "source_image_base64", "category", "degraded",
    "typical_shape", "temperament", "geometry_style", "visual_features",
)


def _coerce_temperament(t) -> str:
    """미상/None/비허용 → DEFAULT. enum 방어(평문 str 컬럼이라 값 검증은 여기)."""
    return t if t in TEMPERAMENTS else DEFAULT_TEMPERAMENT


def _coerce_geometry_style(v) -> Optional[str]:
    """화이트리스트 외/None → None(코스메틱·미상 신호)."""
    return v if v in GEOMETRY_STYLES else None


def card_to_values(card: dict, *, key: str, source_b64: Optional[str],
                   degraded: bool) -> dict:
    rarity = card.get("rarity", "common")
    return {
        "canonical_name": card["name"],
        "element_type": ElementType(card["element"]),
        "rarity": Rarity(rarity),
        "base_attack": card["attack"], "base_health": card["health"],
        "base_speed": card["speed"], "base_special": card["special"],
        "canonical_key": key, "effect_key": card.get("effect", "none"),
        "attack_type": card.get("attackType", ATTACK_MELEE),
        "sprite_base64": card.get("spriteBase64"),
        "source_image_base64": source_b64, "category": card.get("category"),
        "degraded": degraded, "capture_count": 1,
        # asyncpg requires naive UTC datetimes; pass explicitly to bypass model default_factory
        "created_at": datetime.now(timezone.utc).replace(tzinfo=None),
        "typical_shape": card.get("typicalShape") or None,
        "temperament": _coerce_temperament(card.get("temperament")),
        "geometry_style": _coerce_geometry_style(card.get("geometryStyle")),
        "visual_features": card.get("visualFeatures") or None,
    }


def item_to_card(item: CanonicalItem) -> dict:
    return {
        "name": item.canonical_name,
        "element": item.element_type.value,
        "attack": item.base_attack, "health": item.base_health,
        "speed": item.base_speed, "special": item.base_special,
        "effect": item.effect_key, "rarity": item.rarity.value,
        "attackType": item.attack_type or ATTACK_MELEE,  # NULL(구 캐시 행) → melee
        "spriteBase64": item.sprite_base64,
        "typicalShape": item.typical_shape or "",
        "temperament": item.temperament or DEFAULT_TEMPERAMENT,
        "geometryStyle": item.geometry_style or "",
        "visualFeatures": item.visual_features or "",
    }


async def get_by_key(session: AsyncSession, key: str) -> Optional[CanonicalItem]:
    res = await session.execute(
        select(CanonicalItem).where(CanonicalItem.canonical_key == key))
    return res.scalar_one_or_none()


async def upsert(session: AsyncSession, *, values: dict, force: bool) -> CanonicalItem:
    set_cols = {c: values[c] for c in _UPSERT_COLS if c in values}
    stmt = pg_insert(CanonicalItem).values(**values)
    if force:
        stmt = stmt.on_conflict_do_update(
            index_elements=["canonical_key"], set_=set_cols)
    else:
        stmt = stmt.on_conflict_do_nothing(index_elements=["canonical_key"])
    await session.execute(stmt)
    await session.commit()
    session.expire_all()  # raw INSERT/ON CONFLICT은 identity-map을 갱신하지 않으므로 강제 만료
    item = await get_by_key(session, values["canonical_key"])
    assert item is not None
    return item


async def delete_by_key(session: AsyncSession, key: str) -> bool:
    res = await session.execute(
        sa_delete(CanonicalItem).where(CanonicalItem.canonical_key == key))
    await session.commit()
    return res.rowcount > 0


async def bump_capture(session: AsyncSession, item: CanonicalItem) -> None:
    item.capture_count += 1
    session.add(item)
    await session.commit()


# 포즈 종류(walk/attack) → (status·sprite·requested_at·retry_count) 컬럼명 매핑.
# 멀티포즈 fast-follow 공유 — set_pose_*/pose_pipeline.request_pose가 kind로 컬럼을 선택하는 데 사용.
_POSE_COLUMNS = {
    "walk":   ("walk_status", "walk_sprite_base64", "walk_requested_at", "walk_retry_count"),
    "attack": ("attack_status", "attack_sprite_base64", "attack_requested_at", "attack_retry_count"),
}


async def set_pose_pending(session: AsyncSession, item: CanonicalItem, kind: str, now) -> None:
    status_c, _, req_c, _ = _POSE_COLUMNS[kind]
    setattr(item, status_c, "pending")
    # *_requested_at은 TIMESTAMP WITHOUT TIME ZONE(naive) — asyncpg는 tz-aware를
    # 거부하므로 created_at(card_to_values)과 같은 관례로 strip.
    setattr(item, req_c, now.replace(tzinfo=None) if now.tzinfo else now)
    session.add(item)
    await session.commit()


async def set_pose_result(session: AsyncSession, item: CanonicalItem, kind: str,
                          sprite_b64, status: str) -> None:
    status_c, sprite_c, _, retry_c = _POSE_COLUMNS[kind]
    setattr(item, sprite_c, sprite_b64)
    setattr(item, status_c, status)
    if status == "ready":
        setattr(item, retry_c, 0)                              # 성공 → 카운트 리셋
    elif status == "failed":
        setattr(item, retry_c, (getattr(item, retry_c) or 0) + 1)  # 실패 → +1
    session.add(item)
    await session.commit()


async def set_walk_pending(session: AsyncSession, item: CanonicalItem, now) -> None:
    """walk 전용 위임 래퍼(기존 시그니처 유지 — walk 테스트가 직접 호출)."""
    await set_pose_pending(session, item, "walk", now)


async def set_walk_result(session: AsyncSession, item: CanonicalItem,
                          sprite_b64, status: str) -> None:
    """walk 전용 위임 래퍼(기존 시그니처 유지 — walk 테스트가 직접 호출)."""
    await set_pose_result(session, item, "walk", sprite_b64, status)


async def reset_pose(session: AsyncSession, item: CanonicalItem, kind: str) -> None:
    """유저 [다시 시도]: status=none·retry_count=0으로 되돌려 자동재킥 재개 준비."""
    status_c, _, _, retry_c = _POSE_COLUMNS[kind]
    setattr(item, status_c, "none")
    setattr(item, retry_c, 0)
    session.add(item)
    await session.commit()


async def apply_regeneration(session: AsyncSession, item: CanonicalItem, *,
                             sprite_b64: str, typical_shape, geometry_style,
                             temperament: str, visual_features=None) -> None:
    """재생성 원자 교체: 스프라이트 + 코스메틱 세트 + 포즈 리셋(idle 파생 무효화). 단일 커밋."""
    item.sprite_base64 = sprite_b64
    item.typical_shape = typical_shape
    item.geometry_style = geometry_style
    item.temperament = temperament
    item.visual_features = visual_features
    for status_c, sprite_c, req_c, retry_c in _POSE_COLUMNS.values():   # walk/attack 리셋
        setattr(item, status_c, "none")
        setattr(item, sprite_c, None)
        setattr(item, req_c, None)
        setattr(item, retry_c, 0)
    session.add(item)
    await session.commit()
