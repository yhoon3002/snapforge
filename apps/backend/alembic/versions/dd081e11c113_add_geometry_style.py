"""add geometry_style

Revision ID: dd081e11c113
Revises: b4ea8ca69053
Create Date: 2026-07-09 11:40:08.826075

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa


revision: str = 'dd081e11c113'
down_revision: Union[str, None] = 'b4ea8ca69053'
branch_labels: Union[str, Sequence[str], None] = None
depends_on: Union[str, Sequence[str], None] = None


def upgrade() -> None:
    op.add_column("canonical_item", sa.Column("geometry_style", sa.String(), nullable=True))


def downgrade() -> None:
    op.drop_column("canonical_item", "geometry_style")
