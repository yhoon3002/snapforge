import uuid
from typing import TYPE_CHECKING, Any

from sqlalchemy import Column
from sqlalchemy.dialects.postgresql import JSONB
from sqlmodel import Field, Relationship, SQLModel

if TYPE_CHECKING:
    from .canonical_item import CanonicalItem


class Effect(SQLModel, table=True):
    """큐레이션된 효과 풀의 한 항목 (가속, 봉인, 복사 ...). 아이템과는 N:1."""

    __tablename__ = "effect"

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    name: str = Field(index=True, unique=True)   # 예: "가속"
    description: str = Field(default="")
    params: dict[str, Any] = Field(default_factory=dict, sa_column=Column(JSONB))

    items: list["CanonicalItem"] = Relationship(back_populates="effect")
