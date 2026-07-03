"""canonical_item 캐시 repo. UNIQUE(canonical_key) + ON CONFLICT 동시성·force 덮어쓰기."""
from __future__ import annotations

from datetime import datetime, timezone
from typing import Optional

from sqlalchemy import delete as sa_delete
from sqlalchemy import select
from sqlalchemy.dialects.postgresql import insert as pg_insert
from sqlalchemy.ext.asyncio import AsyncSession

from app.models.canonical_item import ATTACK_MELEE, CanonicalItem
from app.models.enums import ElementType, Rarity

_UPSERT_COLS = (
    "canonical_name", "element_type", "rarity",
    "base_attack", "base_health", "base_speed", "base_special",
    "canonical_key", "effect_key", "attack_type",
    "sprite_base64", "source_image_base64", "category", "degraded",
)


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


async def set_walk_pending(session: AsyncSession, item: CanonicalItem, now) -> None:
    item.walk_status = "pending"
    # walk_requested_at은 TIMESTAMP WITHOUT TIME ZONE(naive) — asyncpg는 tz-aware를
    # 거부하므로 created_at(card_to_values)과 같은 관례로 strip.
    item.walk_requested_at = now.replace(tzinfo=None) if now.tzinfo else now
    session.add(item)
    await session.commit()


async def set_walk_result(session: AsyncSession, item: CanonicalItem,
                          sprite_b64, status: str) -> None:
    item.walk_sprite_base64 = sprite_b64
    item.walk_status = status
    session.add(item)
    await session.commit()
