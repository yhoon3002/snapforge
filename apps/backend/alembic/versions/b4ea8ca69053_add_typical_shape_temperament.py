"""add typical_shape temperament

Revision ID: b4ea8ca69053
Revises: bf5c1322705a
Create Date: 2026-07-08 14:06:26.415785

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'b4ea8ca69053'
down_revision: Union[str, None] = 'bf5c1322705a'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("canonical_item", sa.Column("typical_shape", sa.String(), nullable=True))
    op.add_column("canonical_item", sa.Column("temperament", sa.String(), nullable=True))


def downgrade() -> None:
    op.drop_column("canonical_item", "temperament")
    op.drop_column("canonical_item", "typical_shape")
