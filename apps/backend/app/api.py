from fastapi import APIRouter

from app.routers.cards import router as cards_router

api_router = APIRouter()


@api_router.get("/health", tags=["health"])
async def health() -> dict[str, str]:
    return {"status": "ok"}


api_router.include_router(cards_router, prefix="/cards", tags=["cards"])
