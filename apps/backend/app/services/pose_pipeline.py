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

# 실패 자동재킥 상한. 초과하면 auto-kick 중단 → 유저 [다시 시도] 대기.
POSE_MAX_RETRIES = 3


def decide_kick(status: Optional[str], requested_at: Optional[datetime],
                now: datetime, retry_count: Optional[int]) -> bool:
    """포즈 생성을 (재)시작할지. idle 존재 가드는 호출측(request_pose).
    ready=불필요, fresh pending=진행중, stale pending=재킥,
    failed=재시도 상한 미만이면 재킥·이상이면 중단, none/None=킥."""
    if status == WALK_READY:
        return False
    if status == WALK_FAILED:
        return (retry_count or 0) < POSE_MAX_RETRIES
    if status == WALK_PENDING:
        if requested_at is None:
            return True
        return (now - requested_at) >= STALE_THRESHOLD
    return True  # none | None | 미지값


async def _do_pose_generation(session, item, kind: str) -> None:
    """item.sprite_base64 → Kontext kind 포즈 → rembg → item 캐시·커밋.
    (세션·item 주입 = 테스트 용이). idle 없으면 no-op."""
    if not item.sprite_base64:
        return
    try:
        idle = base64.standard_b64decode(item.sprite_base64)
        raw = await fal_gen.generate_pose(kind, idle, item.attack_type)
        clean = keep_largest_in_sprite(await fal_bg.remove_background(raw))
        await repo.set_pose_result(
            session, item, kind, base64.standard_b64encode(clean).decode(), WALK_READY)
    except Exception:
        logger.exception("%s generation failed key=%s", kind, item.canonical_key)
        await repo.set_pose_result(session, item, kind, None, WALK_FAILED)


async def _do_walk_generation(session, item) -> None:
    """walk 전용 위임 래퍼(기존 시그니처 유지 — walk 테스트가 직접 호출)."""
    await _do_pose_generation(session, item, "walk")


async def run_pose_generation(key: str, kind: str) -> None:
    """BackgroundTask 진입점 — 자체 세션 획득 후 위임."""
    async with async_session_maker() as session:
        item = await repo.get_by_key(session, key)
        if item is not None:
            await _do_pose_generation(session, item, kind)


async def run_walk_generation(key: str) -> None:
    """walk 전용 위임 래퍼(기존 시그니처 유지 — walk 테스트가 직접 호출)."""
    await run_pose_generation(key, "walk")


async def request_pose(session, item, kind: str, background: BackgroundTasks, now) -> str:
    """item(존재 보장) → kind 포즈 상태 반환. idle 있으면 필요 시 킥(BackgroundTask)."""
    if now.tzinfo is not None:
        # *_requested_at은 DB에 naive로 저장되므로(TIMESTAMP WITHOUT TIME ZONE),
        # decide_kick의 뺄셈이 aware/naive를 섞지 않도록 여기서 미리 strip.
        now = now.replace(tzinfo=None)
    status_c, _, req_c, retry_c = repo._POSE_COLUMNS[kind]
    status = getattr(item, status_c) or WALK_NONE
    if not item.sprite_base64:
        return status  # idle sprite 없음 → 킥 안 함
    if not decide_kick(getattr(item, status_c), getattr(item, req_c), now,
                       getattr(item, retry_c)):
        return status
    await repo.set_pose_pending(session, item, kind, now)
    background.add_task(run_pose_generation, item.canonical_key, kind)
    return WALK_PENDING


async def request_walk(session, item, background: BackgroundTasks, now) -> str:
    """walk 전용 위임 래퍼(기존 시그니처 유지 — walk 테스트가 직접 호출)."""
    return await request_pose(session, item, "walk", background, now)
