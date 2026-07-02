"""멀티포즈 C(walk) 서버 파이프라인. decide_kick(순수 결정) + 생성/요청(T4)."""
from __future__ import annotations

from datetime import datetime, timedelta
from typing import Optional

from app.models.canonical_item import WALK_PENDING, WALK_READY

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
