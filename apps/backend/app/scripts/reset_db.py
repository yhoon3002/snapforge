"""dev 전용: 테이블 drop 후 재생성(A1 컬럼 반영). DEBUG에서만.

⚠️  Task 4에서 Alembic drop+upgrade head로 교체 예정.
    현재는 create_all 인라인 유지(init_db 은퇴 후 임시).
"""
import asyncio

from sqlalchemy import text
from sqlmodel import SQLModel

from app.core.config import settings
from app.core.db import engine
from app import models  # noqa: F401  메타데이터 등록


async def _reset() -> None:
    if not settings.debug:
        raise SystemExit("reset_db는 DEBUG=true에서만 (운영 데이터 보호)")
    async with engine.begin() as conn:
        await conn.run_sync(SQLModel.metadata.drop_all)
    # 임시 create_all (Task 4에서 alembic upgrade head로 교체)
    async with engine.begin() as conn:
        await conn.execute(text("CREATE EXTENSION IF NOT EXISTS vector"))
        await conn.run_sync(SQLModel.metadata.create_all)
    print("DB reset: drop_all + create_all 완료")


if __name__ == "__main__":
    asyncio.run(_reset())
