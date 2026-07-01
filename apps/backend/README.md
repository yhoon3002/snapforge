# Snapforge — Backend

사진을 찍어 만든 카드로 1:1 턴제 대전을 하는 모바일 카드 배틀러의 백엔드 (FastAPI + PostgreSQL/pgvector).
이 스캐폴드는 **도메인 1: 컬렉션·카탈로그**의 데이터 모델과 프로젝트 골격을 담는다.

## 요구 사항

- Python 3.11+
- PostgreSQL 14+ with the `pgvector` extension

로컬 Postgres가 없으면 pgvector 공식 이미지로 한 줄에 띄울 수 있다:

```bash
docker run -d --name snapforge-pg \
  -e POSTGRES_PASSWORD=postgres -e POSTGRES_DB=snapforge \
  -p 5432:5432 pgvector/pgvector:pg16
```

## 시작하기

```bash
python -m venv .venv
source .venv/bin/activate          # Windows: .venv\Scripts\activate
pip install -r requirements.txt

cp .env.example .env               # 필요 시 DATABASE_URL 수정

uvicorn app.main:app --reload
```

- API 문서: http://localhost:8000/docs
- 헬스 체크: http://localhost:8000/api/v1/health

`DEBUG=true`이면 서버 시작 시 `vector` 확장이 설치된다. 스키마는 Alembic 마이그레이션으로 관리(`alembic upgrade head` 또는 `python -m app.scripts.reset_db`).

## 프로젝트 구조

```
app/
├── main.py            # FastAPI 앱 + lifespan
├── api.py             # 라우터 (health)
├── core/
│   ├── config.py      # 설정 (pydantic-settings)
│   └── db.py          # 비동기 엔진 / 세션
└── models/            # SQLModel ORM (도메인 1)
    ├── enums.py       # ElementType(5종 상성), Rarity
    ├── user.py
    ├── effect.py
    ├── canonical_item.py
    ├── user_card.py
    └── deck.py
```

## 도메인 모델 (도메인 1)

- `CanonicalItem` — 공유 카탈로그. 사진 N장이 디덥으로 여기 하나로 접힌다.
  `embedding`(pgvector)이 매칭 키, `base_*`는 고정 예산 100 분배, `capture_count`/`power_modifier`는 인기 디플레이션.
- `UserCard` — 유저별 소유 + 개인 레이어(원본 사진, 직접 지은 이름, 강화 레벨). 정규 아이템 참조.
- `Effect` — 큐레이션된 효과 풀 (가속·봉인·복사 …), 아이템과 N:1.
- `Deck` / `DeckCard` — 덱과 M:N 조인. 전투 덱은 최대 8장 고정.
- `User` — 화폐(gold/crystals/upgrade_material)·진행도·촬영 에너지.

## 다음 단계 (메모)

- 스키마 변경: 모델 수정 → `alembic revision --autogenerate -m "..."` → 생성물 리뷰(pgvector/enum 수동 확인) → `alembic upgrade head`. downgrade는 dev 편의, prod 롤백 수단이 아님.
- 임베딩 차원: `canonical_item.EMBED_DIM`은 테이블 정의 시점에 고정되므로 CLIP 모델과 일치시킬 것.
- 이후 도메인(전투·소셜, 보상·코스메틱, 결제·원장, 시즌·패스)과 변환 파이프라인(VLM → CLIP → 룰북 → 아트)을 추가.
