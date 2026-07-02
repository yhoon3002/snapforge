"""멀티포즈 C(walk) 서버 파이프라인. decide_kick(순수 결정) + 생성/요청(T4)."""
from __future__ import annotations

import base64
import logging
from datetime import datetime, timedelta
from typing import Optional

from fastapi import BackgroundTasks

from app.core.db import async_session_maker
from app.integrations import fal_bg, fal_gen
from app.models.canonical_item import (WALK_FAILED, WALK_NONE, WALK_PENDING,
                                       WALK_READY)
from app.services import canonical_repo as repo
from app.services.object_isolate import keep_largest_in_sprite

logger = logging.getLogger(__name__)

# Kontext dev 최대 지연(~16분) + 여유. pending이 이보다 오래면 서버死 추정 → 재킥.
STALE_THRESHOLD = timedelta(minutes=20)


def decide_kick(status: Optional[str], requested_at: Optional[datetime],
                now: datetime) -> bool:
    """walk 생성을 (재)시작할지. idle 존재 가드는 호출측(request_walk).
    ready=진행 불필요, fresh pending=진행중, stale pending=서버死 추정 재킥,
    none/failed/미지=킥."""
    if status == WALK_READY:
        return False
    if status == WALK_PENDING:
        if requested_at is None:
            return True  # 비정상 pending → 재킥
        return (now - requested_at) >= STALE_THRESHOLD
    return True  # none | failed | None | 미지값


async def _do_walk_generation(session, item) -> None:
    """item.sprite_base64 → Kontext walk → rembg → item 캐시·커밋.
    (세션·item 주입 = 테스트 용이). idle 없으면 no-op."""
    if not item.sprite_base64:
        return
    try:
        idle = base64.standard_b64decode(item.sprite_base64)
        raw = await fal_gen.generate_walk(idle)
        clean = keep_largest_in_sprite(await fal_bg.remove_background(raw))
        await repo.set_walk_result(
            session, item, base64.standard_b64encode(clean).decode(), WALK_READY)
    except Exception:
        logger.exception("walk generation failed key=%s", item.canonical_key)
        await repo.set_walk_result(session, item, None, WALK_FAILED)


async def run_walk_generation(key: str) -> None:
    """BackgroundTask 진입점 — 자체 세션 획득 후 위임."""
    async with async_session_maker() as session:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await _do_walk_generation(session, item)


async def request_walk(session, item, background: BackgroundTasks, now) -> str:
    """item(존재 보장) → walk 상태 반환. idle 있으면 필요 시 킥(BackgroundTask)."""
    if now.tzinfo is not None:
        # walk_requested_at은 DB에 naive로 저장되므로(TIMESTAMP WITHOUT TIME ZONE),
        # decide_kick의 뺄셈이 aware/naive를 섞지 않도록 여기서 미리 strip.
        now = now.replace(tzinfo=None)
    status = item.walk_status or WALK_NONE
    if not item.sprite_base64:
        return status  # idle sprite 없음 → 킥 안 함
    if not decide_kick(item.walk_status, item.walk_requested_at, now):
        return status
    await repo.set_walk_pending(session, item, now)
    background.add_task(run_walk_generation, item.canonical_key)
    return WALK_PENDING
