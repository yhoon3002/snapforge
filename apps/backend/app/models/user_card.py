import uuid
from datetime import datetime, timezone
from typing import TYPE_CHECKING, Optional

from sqlmodel import Field, Relationship, SQLModel

if TYPE_CHECKING:
    from .canonical_item import CanonicalItem
    from .deck import DeckCard
    from .user import User


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class UserCard(SQLModel, table=True):
    """유저별 소유 + 개인 레이어. 무거운 아트/스탯 복사본이 아니라 정규 아이템 참조 하나 +
    그 유저만의 데이터(원본 사진, 직접 지은 이름, 강화 레벨)."""

    __tablename__ = "user_card"

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    user_id: uuid.UUID = Field(foreign_key="user.id", index=True)
    canonical_item_id: uuid.UUID = Field(foreign_key="canonical_item.id", index=True)

    level: int = Field(default=1)
    shard_count: int = Field(default=0)                     # 다음 레벨용 조각
    personal_name: Optional[str] = Field(default=None)      # 유저가 지은 이름
    original_photo_url: Optional[str] = Field(default=None) # 원본 사진 (기념용)
    is_favorite: bool = Field(default=False)

    captured_at: datetime = Field(default_factory=utcnow)

    # 관계
    user: "User" = Relationship(back_populates="cards")
    canonical_item: "CanonicalItem" = Relationship(back_populates="instances")
    deck_links: list["DeckCard"] = Relationship(back_populates="user_card")
