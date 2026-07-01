import asyncio
import os

import pytest
import pytest_asyncio
from alembic import command
from alembic.config import Config
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlmodel import SQLModel

from app import models  # noqa: F401

TEST_DB = os.environ.get(
    "TEST_DATABASE_URL",
    "postgresql+asyncpg://postgres:postgres@localhost:5432/snapforge_test",
)


def _alembic_cfg() -> Config:
    cfg = Config("alembic.ini")
    cfg.set_main_option("sqlalchemy.url", TEST_DB)  # env.py는 settings를 보므로 override
    return cfg


@pytest_asyncio.fixture(scope="session")
async def _schema():
    """세션 1회: 마이그레이션으로 테스트 스키마 구축(빌드경로 단일화). 없으면 skip."""
    engine = create_async_engine(TEST_DB)
    try:
        async with engine.begin() as conn:
            await conn.run_sync(SQLModel.metadata.drop_all)
            await conn.exec_driver_sql("DROP TABLE IF EXISTS alembic_version")
            await conn.exec_driver_sql("DROP TYPE IF EXISTS rarity")
            await conn.exec_driver_sql("DROP TYPE IF EXISTS elementtype")
    except Exception:
        pytest.skip("통합 DB 없음(TEST_DATABASE_URL/postgres) — repo 통합 테스트 skip")
    # env.py가 settings.database_url을 보므로, 테스트 DB로 강제 override 실행
    await asyncio.to_thread(command.upgrade, _alembic_cfg(), "head")
    yield engine
    await engine.dispose()


@pytest_asyncio.fixture
async def session(_schema):
    engine = _schema
    maker = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)
    async with maker() as s:
        yield s
    # per-test 격리: 전 테이블 truncate(스키마 유지, 데이터만).
    async with engine.begin() as conn:
        names = ", ".join(f'"{t.name}"' for t in reversed(SQLModel.metadata.sorted_tables))
        await conn.execute(text(f"TRUNCATE {names} RESTART IDENTITY CASCADE"))
