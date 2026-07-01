# Alembic 마이그레이션 도입 Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Alembic 인프라를 깔고 현 스키마를 baseline 마이그레이션으로 캡처해, 이후 컬럼 추가/제거를 데이터 보존하며 할 수 있게 한다(create_all 전면 drop 대체).

**Architecture:** 의존성 순서대로 — Alembic 셋업(async env.py, settings.database_url·SQLModel.metadata 참조) → baseline 리비전(autogenerate + 손보정 3곳, 정답판정=upgrade성공+빈diff) → 빌드경로 단일화(create_all 은퇴) → reset_db(drop+upgrade)+워크플로 문서 → 드리프트 가드 테스트+conftest+데이터보존 실증. 모델은 무변경(현 상태 캡처).

**Tech Stack:** Alembic(신규), SQLAlchemy 2.0 async(asyncpg), SQLModel, pgvector, Postgres, pytest-asyncio.

## Global Constraints

- **이번 범위 = 인프라 + baseline(현 상태 캡처)만.** 실제 스키마 변경 없음 → `app/models/*`는 **무변경**(T5 실증에서 임시로 컬럼 추가했다가 되돌림).
- **async env.py**: 앱과 같은 asyncpg 재사용(새 sync 드라이버 금지). `sqlalchemy.url`은 `app.core.config.settings.database_url`에서(하드코딩 금지), `target_metadata = SQLModel.metadata`(`import app.models`), pgvector 렌더 위해 `import pgvector.sqlalchemy`.
- **⚠️ async 중첩 주의**: async env.py는 내부에서 `asyncio.run()`을 호출한다. `alembic.command.*`를 **async 컨텍스트(reset_db·테스트)에서 직접 호출하면 "cannot be called from a running event loop"** → 반드시 `await asyncio.to_thread(command.upgrade, cfg, "head")`로 감싼다. CLI(`alembic upgrade head`)·서브프로세스는 문제없음.
- **baseline 정답 판정** = ① fresh 빈 DB `upgrade head` **성공**(ⓐ CREATE EXTENSION 순서) + ② `upgrade` 후 autogenerate **빈 diff**(ⓑ Vector·ⓒ enum 형상). 둘 다 통과해야 baseline 정확.
- **create_all 은퇴**: 앱 기동 lifespan auto-create 제거. 스키마는 마이그레이션에서만.
- `reset_db` = `drop_all` + `alembic upgrade head`. **downgrade는 dev 편의 전용(prod 롤백 아님)**.
- Postgres 필요(docker compose up). 마이그레이션/DB 테스트는 `snapforge_test`(없으면 skip, 기존 repo 테스트 패턴). 백엔드 테스트는 `DEBUG=false pytest`.
- 커밋은 **명시적 파일 staging**(`git add <경로>`, `add -A` 금지). dev 파일(mobile card_gen_service.dart 터널·coverage·battle-phase1-spec.md)은 미커밋 유지 — 이번 작업은 `apps/backend/`만 건드림.

## File Structure

- 신규: `apps/backend/alembic.ini`, `apps/backend/alembic/env.py`, `apps/backend/alembic/script.py.mako`, `apps/backend/alembic/versions/<rev>_baseline_current_schema.py`, `apps/backend/tests/test_migrations.py`.
- 수정: `apps/backend/requirements.txt`(alembic), `apps/backend/app/main.py`(lifespan auto-create 제거), `apps/backend/app/core/db.py`(init_db 스키마 소스 은퇴), `apps/backend/app/scripts/reset_db.py`(upgrade head), `apps/backend/tests/conftest.py`(upgrade head 세션스코프+truncate), `CLAUDE.md`.
- 무변경: `apps/backend/app/models/*`.

---

### Task 1: Alembic 셋업 (async env.py, 리비전 아직)

Alembic 의존성 + 설정 파일 3개. env.py가 앱 설정·메타데이터를 참조. 아직 리비전 없음.

**Files:**
- Modify: `apps/backend/requirements.txt`
- Create: `apps/backend/alembic.ini`, `apps/backend/alembic/env.py`, `apps/backend/alembic/script.py.mako`

**Interfaces:**
- Produces: `alembic` CLI가 `apps/backend/`에서 동작(env.py가 `settings.database_url` 연결, `target_metadata=SQLModel.metadata`).

- [ ] **Step 1: alembic 의존성 추가**

`apps/backend/requirements.txt`의 `sqlalchemy[asyncio]>=2.0` 줄 아래에 추가:
```
alembic>=1.13
```
설치: `cd apps/backend && pip install -r requirements.txt`

- [ ] **Step 2: alembic.ini 작성**

`apps/backend/alembic.ini`:
```ini
[alembic]
script_location = alembic
prepend_sys_path = .
# sqlalchemy.url은 env.py가 settings.database_url에서 설정(하드코딩 금지)
sqlalchemy.url =

[loggers]
keys = root,sqlalchemy,alembic

[handlers]
keys = console

[formatters]
keys = generic

[logger_root]
level = WARN
handlers = console
qualname =

[logger_sqlalchemy]
level = WARN
handlers =
qualname = sqlalchemy.engine

[logger_alembic]
level = INFO
handlers =
qualname = alembic

[handler_console]
class = StreamHandler
args = (sys.stderr,)
level = NOTSET
formatter = generic

[formatter_generic]
format = %(levelname)-5.5s [%(name)s] %(message)s
datefmt = %H:%M:%S
```

- [ ] **Step 3: script.py.mako 작성**

`apps/backend/alembic/script.py.mako`:
```mako
"""${message}

Revision ID: ${up_revision}
Revises: ${down_revision | comma,n}
Create Date: ${create_date}

"""
from typing import Sequence, Union

from alembic import op
import sqlalchemy as sa
${imports if imports else ""}

revision: str = ${repr(up_revision)}
down_revision: Union[str, None] = ${repr(down_revision)}
branch_labels: Union[str, Sequence[str], None] = ${repr(branch_labels)}
depends_on: Union[str, Sequence[str], None] = ${repr(depends_on)}


def upgrade() -> None:
    ${upgrades if upgrades else "pass"}


def downgrade() -> None:
    ${downgrades if downgrades else "pass"}
```

- [ ] **Step 4: async env.py 작성**

`apps/backend/alembic/env.py`:
```python
import asyncio
from logging.config import fileConfig

from alembic import context
from sqlalchemy import pool
from sqlalchemy.engine import Connection
from sqlalchemy.ext.asyncio import async_engine_from_config
from sqlmodel import SQLModel

import pgvector.sqlalchemy  # noqa: F401  pgvector Vector 타입 렌더 등록
from app.core.config import settings
import app.models  # noqa: F401  전 테이블이 SQLModel.metadata에 등록되도록

config = context.config
# CLI(alembic.ini의 url이 빈값)면 settings에서 세팅. 이미 세팅됐으면(예: 테스트가
# cfg.set_main_option으로 테스트 DB를 지정) 그 값을 존중 → override가 안 덮인다.
if not config.get_main_option("sqlalchemy.url"):
    config.set_main_option("sqlalchemy.url", settings.database_url)

if config.config_file_name is not None:
    fileConfig(config.config_file_name)

target_metadata = SQLModel.metadata


def do_run_migrations(connection: Connection) -> None:
    context.configure(connection=connection, target_metadata=target_metadata)
    with context.begin_transaction():
        context.run_migrations()


async def run_migrations_online() -> None:
    connectable = async_engine_from_config(
        config.get_section(config.config_ini_section, {}),
        prefix="sqlalchemy.",
        poolclass=pool.NullPool,
    )
    async with connectable.connect() as connection:
        await connection.run_sync(do_run_migrations)
    await connectable.dispose()


def run_migrations_offline() -> None:
    context.configure(
        url=settings.database_url,
        target_metadata=target_metadata,
        literal_binds=True,
        dialect_opts={"paramstyle": "named"},
    )
    with context.begin_transaction():
        context.run_migrations()


if context.is_offline_mode():
    run_migrations_offline()
else:
    asyncio.run(run_migrations_online())
```

- [ ] **Step 5: 셋업 스모크 (Postgres 필요)**

Run (docker compose up 상태에서):
```bash
cd apps/backend && DEBUG=false alembic current
```
Expected: 에러 없이 실행(env.py import·DB 연결 성공). 리비전 없으니 출력은 빈 current(헤드 없음). env.py의 `app.core.config`/`app.models`/`pgvector` import가 다 성공한다는 증거.

- [ ] **Step 6: 커밋**

```bash
git add apps/backend/requirements.txt apps/backend/alembic.ini apps/backend/alembic/env.py apps/backend/alembic/script.py.mako
git commit -m "feat(alembic): 셋업 — async env.py(settings.database_url·SQLModel.metadata) + alembic.ini + script.py.mako"
```

---

### Task 2: baseline 리비전 (현 스키마 캡처 + 손보정 3곳) ⭐

autogenerate로 현 스키마를 캡처하고 손보정 3곳을 적용. **정답 판정 = fresh DB upgrade head 성공 + autogenerate 빈 diff를 실제로 돌려 확인.**

**Files:**
- Create: `apps/backend/alembic/versions/<rev>_baseline_current_schema.py`

**Interfaces:**
- Consumes: Task 1의 alembic 셋업.
- Produces: head 리비전 하나. `alembic upgrade head`가 6테이블(user/effect/canonical_item/user_card/deck/deck_card)+확장(vector)+enum(elementtype/rarity) 생성.

- [ ] **Step 1: 빈 DB 확보 후 autogenerate**

autogenerate는 **DB vs 메타데이터 diff**라, baseline(전체 create)을 얻으려면 **빈 DB**여야 한다(테이블 있는 DB면 diff가 비어 baseline이 안 생김). 먼저 개발 DB를 비우고(테이블+enum 타입 drop) autogenerate:
```bash
cd apps/backend
python - <<'PY'
import asyncio
from sqlmodel import SQLModel
from app.core.db import engine  # db.py가 app.models를 import → metadata 채워짐

async def main():
    async with engine.begin() as conn:
        await conn.run_sync(SQLModel.metadata.drop_all)
        await conn.exec_driver_sql("DROP TYPE IF EXISTS rarity")
        await conn.exec_driver_sql("DROP TYPE IF EXISTS elementtype")
    await engine.dispose()

asyncio.run(main())
PY
DEBUG=false alembic revision --autogenerate -m "baseline current schema"
```
결과: `alembic/versions/<rev>_baseline_current_schema.py`에 6개 `op.create_table(...)` + enum + (Vector 컬럼) 생성.

- [ ] **Step 2: 손보정 3곳 적용**

생성된 리비전 파일을 열어:
- **ⓐ** `upgrade()` **최상단**에 확장 생성(테이블 create보다 먼저):
```python
def upgrade() -> None:
    op.execute("CREATE EXTENSION IF NOT EXISTS vector")
    # ... autogenerate가 만든 create_table들 ...
```
  `downgrade()`에서는 확장을 드롭하지 않는다(다른 것이 쓸 수 있음).
- **ⓑ** canonical_item의 embedding 컬럼이 `pgvector.sqlalchemy.Vector(dim=512)`로 렌더됐는지 확인. 파일 상단에 `import pgvector.sqlalchemy` 있어야 함(없으면 추가). 컬럼이 잘못 렌더(예: `sa.NullType`)면 손으로 `sa.Column('embedding', pgvector.sqlalchemy.Vector(dim=512), nullable=True)`로 교정.
- **ⓒ** enum: `sa.Enum('metal','organic','liquid','electronic','mineral', name='elementtype')`·`sa.Enum('common','rare','epic','legendary', name='rarity')`가 컬럼 정의에 있는지 확인. `downgrade()`에 orphan enum 타입 정리 추가:
```python
def downgrade() -> None:
    # ... autogenerate drop_table들 ...
    op.execute("DROP TYPE IF EXISTS rarity")
    op.execute("DROP TYPE IF EXISTS elementtype")
```

- [ ] **Step 3: 정답 판정 ① — fresh 빈 DB에 upgrade head 성공 (ⓐ 증명)**

```bash
cd apps/backend
# 빈 DB로 만든 뒤(위 heredoc과 동일):
python - <<'PY'
import asyncio
from sqlmodel import SQLModel
from app.core.db import engine

async def main():
    async with engine.begin() as conn:
        await conn.run_sync(SQLModel.metadata.drop_all)
        await conn.exec_driver_sql("DROP TYPE IF EXISTS rarity")
        await conn.exec_driver_sql("DROP TYPE IF EXISTS elementtype")
    await engine.dispose()

asyncio.run(main())
PY
DEBUG=false alembic upgrade head
```
Expected: **성공**(에러 없음). 확장이 테이블보다 먼저 안 생기면 `type "vector" does not exist`로 실패 → ⓐ 미적용. 실패 시 Step 2 ⓐ 교정 후 반복.
확인: `DEBUG=false alembic current` → head 리비전 표시. psql로 `\dt` 6테이블·`\dT` enum 2개 존재.

- [ ] **Step 4: 정답 판정 ② — autogenerate 빈 diff (ⓑⓒ 증명)**

upgrade head 상태(Step 3)에서:
```bash
cd apps/backend && DEBUG=false alembic revision --autogenerate -m "drift check TEMP"
```
생성된 임시 파일의 `upgrade()`/`downgrade()`가 **비어야**(`pass`) 한다 → 모델 ≡ baseline. Vector/enum이 diff로 잡히면(ⓑ/ⓒ 부정확) 그 파일 내용을 근거로 Step 2 교정.
확인 후 **임시 파일 삭제**: `rm alembic/versions/*drift_check_temp*.py`

- [ ] **Step 5: baseline 커밋**

```bash
git add apps/backend/alembic/versions/
git commit -m "feat(alembic): baseline 리비전 — 현 스키마 캡처(6테이블+vector확장+enum2), 손보정 ⓐⓑⓒ / upgrade성공+빈diff 검증"
```

---

### Task 3: 빌드경로 단일화 (create_all 은퇴)

앱 기동 auto-create 제거. 스키마는 이제 마이그레이션에서만.

**Files:**
- Modify: `apps/backend/app/main.py` (lifespan)
- Modify: `apps/backend/app/core/db.py` (init_db 축소)

**Interfaces:**
- Consumes: Task 2 baseline(스키마 소스).

- [ ] **Step 1: lifespan auto-create 제거**

`app/main.py`의 lifespan을 교체:
```python
@asynccontextmanager
async def lifespan(app: FastAPI):
    # 스키마는 Alembic 마이그레이션으로만 관리한다(create_all 은퇴).
    # 개발: docker compose up → `alembic upgrade head`(또는 reset_db) 후 기동.
    yield
```
(상단 `from app.core.db import init_db` import가 이제 미사용이면 제거.)

- [ ] **Step 2: db.py init_db 스키마 소스 은퇴**

`app/core/db.py`의 `init_db()` 삭제(또는 확장 설치만 남기고 create_all 제거). 삭제 권장 — 아무도 호출 안 함(lifespan 제거·reset_db는 T4에서 alembic 사용). 삭제 시 db.py는 engine/session_maker/get_session만 남는다. `from sqlmodel import SQLModel`·`from sqlalchemy import text` import가 미사용이면 제거.

- [ ] **Step 3: 앱 기동/테스트 무파손 확인 (체크포인트)**

- 마이그레이션된 DB(Task 2 upgrade head 상태)에서 앱 기동: `DEBUG=true python -m uvicorn app.main:app` → 에러 없이 뜨고 `/` 200(스키마가 마이그레이션에서 옴, create_all 없이 동작). Ctrl-C.
- Run: `cd apps/backend && DEBUG=false pytest -q` → 기존 순수 테스트 그린(repo 통합은 conftest가 아직 create_all이라 T5 전까지 그대로 동작 또는 skip).

- [ ] **Step 4: 커밋**

```bash
git add apps/backend/app/main.py apps/backend/app/core/db.py
git commit -m "feat(alembic): 빌드경로 단일화 — lifespan auto-create 제거 + init_db(create_all) 은퇴(스키마=마이그레이션 전용)"
```

---

### Task 4: reset_db(drop + upgrade head) + CLAUDE.md 워크플로

reset_db를 마이그레이션 경로로. 워크플로 두 경로 문서화.

**Files:**
- Modify: `apps/backend/app/scripts/reset_db.py`
- Modify: `CLAUDE.md`

**Interfaces:**
- Consumes: Task 2 baseline, Task 1 alembic.

- [ ] **Step 1: reset_db를 drop_all + alembic upgrade head로 교체**

`app/scripts/reset_db.py`:
```python
"""dev 전용: 테이블 drop 후 Alembic 마이그레이션으로 재구축. DEBUG에서만.

주의: downgrade/전체 drop은 dev 편의이며 prod 롤백 수단이 아니다(데이터 파괴적).
"""
import asyncio

from alembic import command
from alembic.config import Config
from sqlmodel import SQLModel

from app.core.config import settings
from app.core.db import engine
from app import models  # noqa: F401  메타데이터 등록


async def _reset() -> None:
    if not settings.debug:
        raise SystemExit("reset_db는 DEBUG=true에서만 (운영 데이터 보호)")
    # 1) 전체 drop(테이블 + enum 타입)
    async with engine.begin() as conn:
        await conn.run_sync(SQLModel.metadata.drop_all)
        await conn.exec_driver_sql("DROP TYPE IF EXISTS rarity")
        await conn.exec_driver_sql("DROP TYPE IF EXISTS elementtype")
    # 2) 마이그레이션으로 재구축 — async env.py가 내부 asyncio.run을 쓰므로
    #    반드시 별도 스레드에서 실행(중첩 이벤트루프 방지).
    await asyncio.to_thread(command.upgrade, Config("alembic.ini"), "head")
    print("DB reset: drop_all + alembic upgrade head 완료")


if __name__ == "__main__":
    asyncio.run(_reset())
```
(주의: `Config("alembic.ini")`는 `apps/backend`에서 실행 전제 — 기존 실행법과 동일.)

- [ ] **Step 2: reset_db 동작 확인**

Run: `cd apps/backend && DEBUG=true python -m app.scripts.reset_db`
Expected: "DB reset: drop_all + alembic upgrade head 완료". `alembic current` → head. 중첩 이벤트루프 에러 없음(to_thread 덕).

- [ ] **Step 3: CLAUDE.md 워크플로 문서화**

`CLAUDE.md`의 "개발 실행" 섹션에 백엔드 스키마 워크플로 추가(기존 reset_db 언급 갱신):
```
- 백엔드 스키마(Alembic):
  - 최초/새 마이그레이션 pull 후: `docker compose up` → `cd apps/backend && alembic upgrade head` → uvicorn.
  - 일상 원샷 초기화(데이터 버림): `DEBUG=true python -m app.scripts.reset_db`(drop + upgrade head).
  - 증분(데이터 보존): 모델 수정 → `alembic revision --autogenerate -m "..."` → **생성물 리뷰(pgvector/enum/server_default 수동 확인)** → `alembic upgrade head`. downgrade는 dev 편의(prod 롤백 아님).
  - 스키마 진실은 마이그레이션(create_all 은퇴).
```

- [ ] **Step 4: 커밋**

```bash
git add apps/backend/app/scripts/reset_db.py CLAUDE.md
git commit -m "feat(alembic): reset_db=drop+upgrade head + CLAUDE.md 워크플로 두 경로(원샷 reset / 증분 upgrade)"
```

---

### Task 5: 드리프트 가드 + conftest 단일화 + 데이터보존 실증 ⭐

마이그레이션 인프라의 자동 검증 + 목적 실증(데이터 보존).

**Files:**
- Create: `apps/backend/tests/test_migrations.py`
- Modify: `apps/backend/tests/conftest.py`

**Interfaces:**
- Consumes: Task 2 baseline, Task 1 alembic.

- [ ] **Step 1: conftest를 alembic upgrade(세션스코프) + truncate 격리로 교체**

`apps/backend/tests/conftest.py`:
```python
import asyncio
import os

import pytest
import pytest_asyncio
from alembic import command
from alembic.config import Config
from sqlalchemy import text
from sqlalchemy.ext.asyncio import AsyncSession, async_sessionmaker, create_async_engine
from sqlmodel import SQLModel

from app import models  # noqa: F401

TEST_DB = os.environ.get(
    "TEST_DATABASE_URL",
    "postgresql+asyncpg://postgres:postgres@localhost:5432/snapforge_test",
)


def _alembic_cfg() -> Config:
    cfg = Config("alembic.ini")
    cfg.set_main_option("sqlalchemy.url", TEST_DB)  # env.py는 settings를 보므로 override
    return cfg


@pytest_asyncio.fixture(scope="session")
async def _schema():
    """세션 1회: 마이그레이션으로 테스트 스키마 구축(빌드경로 단일화). 없으면 skip."""
    engine = create_async_engine(TEST_DB)
    try:
        async with engine.begin() as conn:
            await conn.run_sync(SQLModel.metadata.drop_all)
            await conn.exec_driver_sql("DROP TYPE IF EXISTS rarity")
            await conn.exec_driver_sql("DROP TYPE IF EXISTS elementtype")
    except Exception:
        pytest.skip("통합 DB 없음(TEST_DATABASE_URL/postgres) — repo 통합 테스트 skip")
    # env.py가 settings.database_url을 보므로, 테스트 DB로 강제 override 실행
    await asyncio.to_thread(command.upgrade, _alembic_cfg(), "head")
    yield engine
    await engine.dispose()


@pytest_asyncio.fixture
async def session(_schema):
    engine = _schema
    maker = async_sessionmaker(engine, class_=AsyncSession, expire_on_commit=False)
    async with maker() as s:
        yield s
    # per-test 격리: 전 테이블 truncate(스키마 유지, 데이터만).
    async with engine.begin() as conn:
        names = ", ".join(f'"{t.name}"' for t in reversed(SQLModel.metadata.sorted_tables))
        await conn.execute(text(f"TRUNCATE {names} RESTART IDENTITY CASCADE"))
```
동작 근거: T1 env.py는 `sqlalchemy.url`이 **이미 세팅됐으면 덮지 않는다**(조건부). 그래서 `_alembic_cfg()`가 `cfg.set_main_option("sqlalchemy.url", TEST_DB)`로 먼저 지정하면 env.py가 그걸 존중 → 마이그레이션이 **테스트 DB**로 간다(개발 DB 오염 없음). CLI(`alembic upgrade head`)는 alembic.ini의 빈 url이라 env.py가 settings로 채운다.

- [ ] **Step 2: 마이그레이션 테스트 작성 (드리프트 가드 + 데이터 보존)**

`apps/backend/tests/test_migrations.py`:
```python
"""Alembic 인프라 검증: baseline이 현 모델을 정확히 캡처(드리프트 가드) +
add_column이 기존 데이터를 보존(=deck_cost 재발 불가) 실증."""
import sqlalchemy as sa
from alembic.autogenerate import compare_metadata
from alembic.migration import MigrationContext
from alembic.operations import Operations
from sqlalchemy import text
from sqlmodel import SQLModel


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


async def test_add_column_preserves_existing_data(session):
    """데이터 보존 실증: 기존 행이 있는 테이블에 add_column(마이그레이션 연산)해도
    행이 보존된다(drop+create가 아니라 ALTER). deck_cost 사건 재발 불가의 증명."""
    await session.execute(text(
        "INSERT INTO effect (id, key, name) VALUES "
        "(gen_random_uuid(), 'demo_key', 'demo')"))  # 기존 데이터 1행
    await session.commit()
    conn = await session.connection()

    def _add(sync_conn):
        op = Operations(MigrationContext.configure(sync_conn))
        op.add_column("effect", sa.Column("demo_note", sa.String(), nullable=True))
    await conn.run_sync(_add)  # 마이그레이션의 add_column과 동일 연산

    rows = list(await session.execute(text("SELECT key, demo_note FROM effect")))
    assert len(rows) == 1                      # 기존 행 보존됨(소실 X)
    assert rows[0][0] == "demo_key"
    assert rows[0][1] is None                  # 새 컬럼 = null

    def _drop(sync_conn):                       # 격리: 스키마 원복
        op = Operations(MigrationContext.configure(sync_conn))
        op.drop_column("effect", "demo_note")
    await conn.run_sync(_drop)
```
*(effect 테이블 컬럼명은 실제 모델에 맞춰 조정 — `effect.py` 확인해 `key`/`name` 실제 필드로.)*

- [ ] **Step 3: 테스트 실행**

Run: `cd apps/backend && DEBUG=false pytest tests/test_migrations.py -q` (snapforge_test DB 필요)
Expected: 3 pass — baseline 테이블 존재 / **드리프트 빈 diff** / **add_column 데이터 보존**. DB 없으면 skip.
전체: `DEBUG=false pytest -q` → 기존 테스트 + 신규 그린(conftest가 이제 upgrade head 기반).

- [ ] **Step 4: ⭐ 실제 워크플로 수동 실증(리포트 증거, 되돌림)**

전체 워크플로가 실제로 데이터 보존하는지 손으로 1회 시연(커밋 안 함, 되돌림):
```bash
cd apps/backend
# 1) 마이그레이션된 dev DB에 데이터 한 행 넣기(예: psql 또는 스크립트로 effect 1행)
# 2) app/models/effect.py에 nullable 컬럼 임시 추가(예: demo_note: str | None = None)
DEBUG=false alembic revision --autogenerate -m "TEMP demo add column"
#   → 생성물이 add_column 하나인지 확인
DEBUG=false alembic upgrade head
# 3) 그 행이 그대로 있고 demo_note=null인지 psql로 확인(reset_db로 날린 게 아님!)
# 4) 되돌리기: DEBUG=false alembic downgrade -1; rm 그 리비전 파일; effect.py 원복
```
리포트에 before/after 행 수·컬럼 추가 결과를 기록. **이것이 "데이터 보존하며 스키마 변경 = deck_cost 재발 불가"의 실증.** (자동 회귀는 Step 2의 `test_add_column_preserves_existing_data`가 담당.)

- [ ] **Step 5: 커밋**

```bash
git add apps/backend/tests/test_migrations.py apps/backend/tests/conftest.py
git commit -m "test(alembic): 드리프트 가드(빈 diff) + 데이터보존(add_column) 테스트 + conftest upgrade head/truncate 단일화"
```

---

## Self-Review

**Spec coverage(§별):**
- §3 Alembic 셋업(async env·settings.database_url·SQLModel.metadata·pgvector) → T1. ✓
- §4 baseline + 손보정 ⓐⓑⓒ + §4.1 판정(upgrade성공+빈diff) → T2(Step 3·4가 판정 실행). ✓
- §5 create_all 은퇴(lifespan·init_db) → T3. ✓
- §6 reset_db(drop+upgrade)+워크플로 두 경로 → T4. ✓
- §7 드리프트 가드+baseline구축+conftest(upgrade head 세션스코프+truncate) → T5. ✓
- §8 downgrade dev전용 → T2 Step2(주석)·T4 reset_db 도크스트링·CLAUDE.md. ✓
- 데이터보존 실증(목적) → T5 Step2(자동)·Step4(수동 시연). ✓

**Placeholder scan:** TBD/TODO 없음. T5 Step1의 env.py-url-override 우선순위는 "구현자가 확인해 통일"로 명시(실제 코드 경로 2안 제시) — 모호가 아니라 환경 검증 지점. effect 컬럼명은 "모델 확인해 조정" 명시.

**Type consistency:** `settings.database_url`·`SQLModel.metadata`·`command.upgrade(Config, "head")`·`compare_metadata`·`Operations`/`MigrationContext` 전 태스크 일관. reset_db·conftest·env.py의 async→to_thread 패턴 일관. baseline 리비전이 T3/T4/T5의 스키마 소스.
