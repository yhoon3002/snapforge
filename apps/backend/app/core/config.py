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


settings = Settings()
