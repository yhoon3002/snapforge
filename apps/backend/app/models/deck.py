import uuid
from datetime import datetime, timezone
from typing import TYPE_CHECKING

from sqlmodel import Field, Relationship, SQLModel

if TYPE_CHECKING:
    from .user import User
    from .user_card import UserCard

# 한 덱에 담을 수 있는 최대 카드 수. 컬렉션 크기와 무관하게 전투 덱은 작게 고정.
MAX_DECK_SIZE = 8


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class Deck(SQLModel, table=True):
    __tablename__ = "deck"

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    user_id: uuid.UUID = Field(foreign_key="user.id", index=True)
    name: str = Field(default="새 덱")
    is_active: bool = Field(default=False)
    total_cost: int = Field(default=0)   # 캐시된 덱 예산 사용량

    created_at: datetime = Field(default_factory=utcnow)

    user: "User" = Relationship(back_populates="decks")
    cards: list["DeckCard"] = Relationship(
        back_populates="deck",
        sa_relationship_kwargs={"cascade": "all, delete-orphan"},
    )


class DeckCard(SQLModel, table=True):
    """덱 ↔ user_card 조인. 한 덱당 최대 MAX_DECK_SIZE 장."""

    __tablename__ = "deck_card"

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    deck_id: uuid.UUID = Field(foreign_key="deck.id", index=True)
    user_card_id: uuid.UUID = Field(foreign_key="user_card.id", index=True)
    slot_position: int = Field(default=0)

    deck: "Deck" = Relationship(back_populates="cards")
    user_card: "UserCard" = Relationship(back_populates="deck_links")
