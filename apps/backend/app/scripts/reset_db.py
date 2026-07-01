"""dev 전용: 테이블 drop 후 Alembic 마이그레이션으로 재구축. DEBUG에서만.

주의: downgrade/전체 drop은 dev 편의이며 prod 롤백 수단이 아니다(데이터 파괴적).
"""
import asyncio

from alembic import command
from alembic.config import Config
from sqlmodel import SQLModel

from app.core.config import settings
from app.core.db import engine
from app import models  # noqa: F401  메타데이터 등록


async def _reset() -> None:
    if not settings.debug:
        raise SystemExit("reset_db는 DEBUG=true에서만 (운영 데이터 보호)")
    # 1) 전체 drop(테이블 + enum 타입)
    async with engine.begin() as conn:
        await conn.run_sync(SQLModel.metadata.drop_all)
        await conn.exec_driver_sql("DROP TABLE IF EXISTS alembic_version")
        await conn.exec_driver_sql("DROP TYPE IF EXISTS rarity")
        await conn.exec_driver_sql("DROP TYPE IF EXISTS elementtype")
    # 2) 마이그레이션으로 재구축 — async env.py가 내부 asyncio.run을 쓰므로
    #    반드시 별도 스레드에서 실행(중첩 이벤트루프 방지).
    await asyncio.to_thread(command.upgrade, Config("alembic.ini"), "head")
    print("DB reset: drop_all + alembic upgrade head 완료")


if __name__ == "__main__":
    asyncio.run(_reset())
