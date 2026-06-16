import uuid
from datetime import datetime, timezone
from typing import TYPE_CHECKING, Optional

from sqlmodel import Field, Relationship, SQLModel

if TYPE_CHECKING:
    from .canonical_item import CanonicalItem
    from .deck import Deck
    from .user_card import UserCard


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class User(SQLModel, table=True):
    __tablename__ = "user"

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    username: str = Field(index=True, unique=True, max_length=32)
    email: Optional[str] = Field(default=None, index=True, unique=True)

    # 진행도 / 화폐
    trophies: int = Field(default=0, index=True)
    rank_tier: str = Field(default="bronze")
    gold: int = Field(default=0)
    crystals: int = Field(default=0)
    upgrade_material: int = Field(default=0)   # 범용 강화석 (와일드카드, 1:1 조각 대체)
    capture_energy: int = Field(default=5)     # 일일 촬영 에너지

    created_at: datetime = Field(default_factory=utcnow)
    last_login: Optional[datetime] = Field(default=None)

    # 관계
    cards: list["UserCard"] = Relationship(back_populates="user")
    decks: list["Deck"] = Relationship(back_populates="user")
    discovered_items: list["CanonicalItem"] = Relationship(back_populates="discoverer")
