help:
	@echo "make up       - docker compose up (postgres+redis)"
	@echo "make down     - docker compose down"
	@echo "make backend  - run FastAPI dev server"
	@echo "make worker   - run ARQ worker"
	@echo "make migrate  - alembic upgrade head"
	@echo "make test     - run backend tests"

up:
	docker compose up -d

down:
	docker compose down

backend:
	cd apps/backend && uvicorn app.main:app --reload

worker:
	cd apps/backend && arq app.workers.worker.WorkerSettings

migrate:
	cd apps/backend && alembic upgrade head

test:
	cd apps/backend && pytest
