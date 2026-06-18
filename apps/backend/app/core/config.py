from pydantic_settings import BaseSettings, SettingsConfigDict


class Settings(BaseSettings):
    model_config = SettingsConfigDict(env_file=".env", extra="ignore")

    app_name: str = "Snapforge API"
    debug: bool = True

    # postgresql+asyncpg://user:password@host:5432/dbname
    database_url: str = "postgresql+asyncpg://postgres:postgres@localhost:5432/snapforge"

    # CLIP 임베딩 차원. 모델 교체 시 모델 차원과 맞추고,
    # canonical_item.EMBED_DIM 도 함께 수정해야 한다 (테이블 정의 시점에 고정되므로).
    embed_dim: int = 512

    # 카드 생성 파이프라인(촬영→캐릭터 카드). 키는 .env(미커밋).
    claude_api_key: str = ""
    claude_model: str = "claude-sonnet-4-6"
    fal_key: str = ""


settings = Settings()

# fal_client는 FAL_KEY 환경변수를 읽음 → .env 값을 프로세스 환경에 노출.
if settings.fal_key:
    import os

    os.environ.setdefault("FAL_KEY", settings.fal_key)
