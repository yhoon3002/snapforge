# Alembic 마이그레이션 도입 — 설계

날짜: 2026-07-01
브랜치: `feat/alembic-migrations` (main `2e6f44f` 기준)

## 1. 배경 · 목표 · 비목표

**문제**: 현재 스키마 관리가 `reset_db`(drop+create_all)뿐이라, 스키마 변경 시 DB 데이터가 전부 소실(deck_cost 사건). 증분 마이그레이션 경로가 없다.

**목표**: Alembic 인프라 셋업 + **현 스키마를 캡처한 baseline 마이그레이션** + 스키마 빌드 경로를 Alembic로 단일화 + 팀 워크플로 문서화. 이후 컬럼 추가/제거를 **데이터 보존하며** 할 수 있게 한다.

**비목표(명시적 제외)**:
- **실제 스키마 변경**(A2 CLIP 임베딩 backfill, 인증 컬럼 등) — 별개 작업. 이번은 인프라만.
- prod 배포/CI 자동 마이그레이션 — 지금은 dev 로컬 워크플로만.

## 2. 현 구조 (조사 결과)

- 스키마 = SQLModel 모델(`app/models/*`) → `SQLModel.metadata.create_all` ([`app/core/db.py`](../../../apps/backend/app/core/db.py) `init_db()`). `init_db`가 `CREATE EXTENSION vector` + `create_all`. **비동기 엔진**(asyncpg), URL = `settings.database_url`(`postgresql+asyncpg://...`).
- `init_db` 호출처: **DEBUG 앱 기동 lifespan**([`app/main.py`](../../../apps/backend/app/main.py)) + **`reset_db`**([`app/scripts/reset_db.py`](../../../apps/backend/app/scripts/reset_db.py), drop_all+init_db).
- **Alembic은 원래 계획**: `alembic/versions/.gitkeep` 슬롯이 git에 있고, `init_db` 도크스트링에 "운영에서는 Alembic 사용". 단 alembic 의존성·alembic.ini·env.py·리비전 전무.
- Postgres enum 2종: `ElementType`(metal/organic/liquid/electronic/mineral), `Rarity`(common/rare/epic/legendary) ([`app/models/enums.py`](../../../apps/backend/app/models/enums.py)). pgvector `Vector(512)` 컬럼(canonical_item.embedding).
- 테스트: `tests/conftest.py`의 `session` fixture가 **function-scoped**로 `create_all`(+CREATE EXTENSION) → yield → `drop_all`. 통합 DB 없으면 skip. `snapforge_test` DB.

## 3. Alembic 셋업

- 신규 의존성 `alembic`(requirements.txt).
- `apps/backend/alembic.ini` + **async env.py**(alembic `-t async` 템플릿) — **앱과 같은 asyncpg 재사용, sync 드라이버 추가 없음**.
- env.py는 **단일 소스 참조**: `config.set_main_option("sqlalchemy.url", settings.database_url)`(alembic.ini에 하드코딩 X), `target_metadata = SQLModel.metadata`(`import app.models`로 전 테이블 등록). pgvector 렌더 위해 `import pgvector.sqlalchemy`.
- 리비전은 기존 `alembic/versions/` 슬롯에 생성.

## 4. baseline 마이그레이션 (현 상태 캡처)

- `alembic revision --autogenerate -m "baseline current schema"` 후 **손보정 3곳**(autogenerate 한계):
  - **ⓐ** `upgrade()` 최상단 `op.execute("CREATE EXTENSION IF NOT EXISTS vector")` — Vector 컬럼 테이블보다 먼저(autogenerate는 확장을 모름). `downgrade()`엔 확장 드롭 안 함(다른 것이 쓸 수 있음).
  - **ⓑ** pgvector `Vector(512)` 컬럼이 `pgvector.sqlalchemy.Vector(dim=512)`로 렌더되는지 확인(마이그레이션에 `import pgvector.sqlalchemy`).
  - **ⓒ** Postgres enum 타입(ElementType/Rarity) 생성/삭제 정합.
- `upgrade()`=전 테이블+확장+enum 생성, `downgrade()`=역순 드롭.

### 4.1 baseline 정답 판정 기준 (§7 드리프트 가드와 인과 연결)

손보정한 baseline이 **현 모델을 정확히 캡처**했다는 판정은 두 증거의 곱:
1. **fresh 빈 DB에 `alembic upgrade head` 성공** → **ⓐ 확장 순서 증명**(Vector 컬럼은 확장이 먼저 없으면 `type "vector" does not exist`로 실패). 전 테이블·enum이 실제로 생성됨도 증명.
2. **upgrade head 후 `alembic revision --autogenerate`가 빈 마이그레이션** → **ⓑ Vector·ⓒ enum 형상이 모델과 일치 증명**(불일치면 autogenerate가 diff를 냄).
- ⚠️ 확장(ⓐ)은 autogenerate diff에 안 잡히므로 **1(upgrade 성공)**이 담당, 형상(ⓑⓒ)은 **2(빈 diff)**가 담당. 둘 다여야 baseline 정확. enum/Vector에서 autogenerate 노이즈가 나면 baseline(또는 env.py `compare_type` 등)을 고쳐 빈 diff로 만든다.

## 5. 빌드 경로 단일화 (⚠️ 동작 변경)

- **create_all을 스키마 진실에서 제거.** 앱 기동 lifespan의 자동 `init_db`(create_all) **제거** → dev도 명시적 `alembic upgrade head`(prod와 동일·의도적 단계·드리프트 원천 차단).
- `db.py`의 `init_db`(create_all 로직)는 스키마 소스에서 은퇴. (헬퍼로 남길지/삭제할지는 plan; 최소한 lifespan·reset_db에서 스키마 소스로 미사용.)

## 6. reset_db + 워크플로 (Q3/Q4)

- `reset_db` = `drop_all` + **`alembic upgrade head`**(create_all 아님). dev 빠른 "핵나이프" 유지 + 마이그레이션 경로로 빌드 → 매 reset이 마이그레이션 검증.
- **CLAUDE.md 워크플로 두 경로 명시**:
  - **일상 원샷 최신화**: `reset_db`(drop+upgrade head) 한 방 — 데이터 버리고 최신 스키마.
  - **증분(데이터 보존)**: `alembic upgrade head`.
  - **최초 셋업/새 마이그레이션 pull 후**: `docker compose up` → `alembic upgrade head` → uvicorn(3단계). 이후 스키마 변경 시: 모델 수정 → `alembic revision --autogenerate -m "..."` → **생성물 리뷰(pgvector/enum/server_default는 항상 수동 확인)** → `alembic upgrade head`. downgrade도 채운다.

## 7. 테스트

- **baseline 구축 테스트**: fresh 테스트 DB에 `alembic upgrade head` → 기대 테이블 전부 + 확장 존재(§4.1의 1). `downgrade base`로 드롭 확인.
- **드리프트 가드(핵심 자동 테스트)**: `upgrade head` 후 `alembic revision --autogenerate`(임시)가 **빈 op**을 내는지 단언(§4.1의 2). 모델 ≡ 마이그레이션 증명 + 미래 모델 변경 시 마이그레이션 누락 감지.
- **conftest 결정(단일화 반영)**: 테스트 스키마도 **`alembic upgrade head`로 구축**(create_all 아님) — **세션 스코프 fixture로 1회** 구축(속도), per-test 격리는 테이블 **truncate**(현 per-test create_all/drop_all 재빌드보다 빠르고 마이그레이션 경로도 검증). 통합 DB 없으면 skip 유지.

## 8. downgrade 정책 (오해 방지)

- **downgrade는 dev 편의 전용, prod 롤백 수단 아님.** baseline downgrade는 "전체 드롭"이라 사실상 파괴적(데이터 소실). 마이그레이션 파일·문서에 이 취지 주석 명시. prod 롤백은 별도 신중한 절차(이번 범위 밖).

## 9. 영향 파일

- 신규: `apps/backend/alembic.ini`, `apps/backend/alembic/env.py`, `apps/backend/alembic/script.py.mako`, `apps/backend/alembic/versions/<baseline>_baseline_current_schema.py`, 마이그레이션 테스트(`tests/test_migrations.py`).
- 수정: `apps/backend/requirements.txt`(alembic), `app/core/db.py`(init_db 스키마 소스 은퇴), `app/main.py`(lifespan auto-create 제거), `app/scripts/reset_db.py`(drop_all + upgrade head), `tests/conftest.py`(세션 스코프 upgrade head + truncate 격리), `CLAUDE.md`(워크플로).
- 무변경: 모델(`app/models/*`) — baseline이 현 모델을 그대로 캡처(스키마 변경 없음).
