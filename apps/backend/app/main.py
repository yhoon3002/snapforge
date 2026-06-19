import logging
from contextlib import asynccontextmanager

from fastapi import FastAPI

from app.api import api_router
from app.core.config import settings
from app.core.db import init_db

# 진단 로그(파이프라인 fal 호출/검증/fallback 단)를 콘솔에 보이게 한다.
# basicConfig는 멱등(root에 핸들러 없을 때만 추가) — uvicorn 로깅과 공존.
logging.basicConfig(level=logging.INFO)


@asynccontextmanager
async def lifespan(app: FastAPI):
    # 개발 편의: 시작 시 pgvector 확장 + 테이블 생성.
    # 운영에선 이 블록을 제거하고 Alembic 마이그레이션으로 대체한다.
    if settings.debug:
        await init_db()
    yield


app = FastAPI(title=settings.app_name, lifespan=lifespan)
app.include_router(api_router, prefix="/api/v1")


@app.get("/")
async def root() -> dict[str, str]:
    return {"app": settings.app_name, "docs": "/docs"}
