"""add visual_features

Revision ID: ca110128e85d
Revises: dd081e11c113
Create Date: 2026-07-10 10:38:23.404394

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'ca110128e85d'
down_revision: Union[str, None] = 'dd081e11c113'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("canonical_item", sa.Column("visual_features", sa.String(), nullable=True))


def downgrade() -> None:
    op.drop_column("canonical_item", "visual_features")
