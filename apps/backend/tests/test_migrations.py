"""Alembic 인프라 검증: baseline이 현 모델을 정확히 캡처(드리프트 가드) +
add_column이 기존 데이터를 보존(=deck_cost 재발 불가) 실증."""
import sqlalchemy as sa
import pytest
from alembic.autogenerate import compare_metadata
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy import text
from sqlmodel import SQLModel

from app.models.enums import ElementType, Rarity

pytestmark = pytest.mark.asyncio


async def test_baseline_builds_all_tables(session):
    """upgrade head 후 6테이블 존재(conftest가 이미 upgrade). ⓐ 확장 순서 성공의 결과."""
    rows = await session.execute(text(
        "SELECT tablename FROM pg_tables WHERE schemaname='public'"))
    names = {r[0] for r in rows}
    assert {"user", "effect", "canonical_item", "user_card", "deck", "deck_card"} <= names


async def test_no_drift_baseline_matches_models(session):
    """드리프트 가드: 마이그레이션된 DB ≡ SQLModel.metadata → autogenerate 빈 diff.
    ⓑ Vector·ⓒ enum 형상 정확 증명 + 미래 모델 변경 시 마이그레이션 누락 감지."""
    conn = await session.connection()
    diffs = await conn.run_sync(
        lambda c: compare_metadata(MigrationContext.configure(c), SQLModel.metadata))
    assert diffs == [], f"모델↔마이그레이션 드리프트: {diffs}"


async def test_enum_labels_match_models(session):
    """Enum 라벨 블라인드 스팟 보완: compare_metadata는 enum 타입 이름만 확인하고
    라벨 값(예: 'METAL' vs 'metal')을 검사하지 않는다. 이 테스트가 그 빈틈을 닫는다.
    pg_enum을 직접 조회해 실제 DB 라벨이 모델 enum 멤버명(SQLModel 기본 직렬화)과
    정확히 일치하는지 확인.

    참고: SQLModel은 values_callable 없을 때 Python enum .name(대문자)을 DB에 저장한다.
    따라서 정답 라벨은 [v.name for v in EnumClass]이고, Alembic baseline도 그 값을 사용해야
    한다. compare_metadata의 enum 블라인드 스팟 = 이 케이스 감지 대상."""
    conn = await session.connection()

    query = text(
        "SELECT e.enumlabel FROM pg_enum e "
        "JOIN pg_type t ON e.enumtypid = t.oid "
        "WHERE t.typname = :name ORDER BY e.enumsortorder"
    )

    # ElementType 라벨 검증: SQLModel은 .name(METAL, ORGANIC …)을 저장
    rows = await conn.execute(query, {"name": "elementtype"})
    db_element_labels = [r[0] for r in rows]
    expected_element_labels = [v.name for v in ElementType]
    assert db_element_labels == expected_element_labels, (
        f"elementtype 라벨 불일치: DB={db_element_labels}, 모델 .name={expected_element_labels}"
    )

    # Rarity 라벨 검증
    rows = await conn.execute(query, {"name": "rarity"})
    db_rarity_labels = [r[0] for r in rows]
    expected_rarity_labels = [v.name for v in Rarity]
    assert db_rarity_labels == expected_rarity_labels, (
        f"rarity 라벨 불일치: DB={db_rarity_labels}, 모델 .name={expected_rarity_labels}"
    )


async def test_walk_columns_present(session):
    """C 마이그레이션: canonical_item에 walk 3컬럼이 생성됐는지(전부 nullable)."""
    conn = await session.connection()
    rows = await conn.execute(text(
        "SELECT column_name, is_nullable FROM information_schema.columns "
        "WHERE table_name='canonical_item' AND column_name IN "
        "('walk_sprite_base64', 'walk_status', 'walk_requested_at')"))
    cols = {r[0]: r[1] for r in rows}
    assert cols == {
        "walk_sprite_base64": "YES",
        "walk_status": "YES",
        "walk_requested_at": "YES",
    }


async def test_retry_count_columns_present(session):
    """5번째 마이그레이션: canonical_item에 walk/attack_retry_count 2컬럼이 생성됐는지(전부 nullable)."""
    conn = await session.connection()
    rows = await conn.execute(text(
        "SELECT column_name, is_nullable FROM information_schema.columns "
        "WHERE table_name='canonical_item' AND column_name LIKE '%_retry_count'"))
    cols = {r[0]: r[1] for r in rows}
    assert cols == {
        "walk_retry_count": "YES",
        "attack_retry_count": "YES",
    }


async def test_typical_shape_temperament_columns_present(session):
    """6번째 마이그레이션: canonical_item에 typical_shape/temperament 2컬럼이 생성됐는지(전부 nullable)."""
    conn = await session.connection()
    rows = await conn.execute(text(
        "SELECT column_name, is_nullable FROM information_schema.columns "
        "WHERE table_name='canonical_item' AND column_name IN "
        "('typical_shape', 'temperament')"))
    cols = {r[0]: r[1] for r in rows}
    assert cols == {
        "typical_shape": "YES",
        "temperament": "YES",
    }


async def test_visual_features_column_present(session):
    """8번째 마이그레이션: canonical_item에 visual_features 컬럼(nullable)."""
    conn = await session.connection()
    rows = await conn.execute(text(
        "SELECT column_name, is_nullable FROM information_schema.columns "
        "WHERE table_name='canonical_item' AND column_name='visual_features'"))
    cols = {r[0]: r[1] for r in rows}
    assert cols == {"visual_features": "YES"}


async def test_add_column_preserves_existing_data(session):
    """데이터 보존 실증: 기존 행이 있는 테이블에 add_column(마이그레이션 연산)해도
    행이 보존된다(drop+create가 아니라 ALTER). deck_cost 사건 재발 불가의 증명."""
    await session.execute(text(
        "INSERT INTO effect (id, name, description) VALUES "
        "(gen_random_uuid(), 'demo_effect', 'demo description')"))  # 기존 데이터 1행
    await session.commit()
    conn = await session.connection()

    def _add(sync_conn):
        op = Operations(MigrationContext.configure(sync_conn))
        op.add_column("effect", sa.Column("demo_note", sa.String(), nullable=True))
    await conn.run_sync(_add)  # 마이그레이션의 add_column과 동일 연산

    try:
        rows = list(await session.execute(text("SELECT name, demo_note FROM effect")))
        assert len(rows) == 1                       # 기존 행 보존됨(소실 X)
        assert rows[0][0] == "demo_effect"
        assert rows[0][1] is None                   # 새 컬럼 = null
    finally:
        def _drop(sync_conn):                        # 격리: 스키마 원복
            op = Operations(MigrationContext.configure(sync_conn))
            op.drop_column("effect", "demo_note")
        await conn.run_sync(_drop)
