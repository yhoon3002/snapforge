# Snapforge

내 주변 물건을 사진으로 찍으면 전투 카드가 되는 1:1 턴제 카드 배틀러.
사진 → AI 변환(타입·스탯·효과·레어도) → 덱 빌드 → 비동기/실시간 PvP.

## 모노레포 구조
- `apps/mobile`  — Flutter 클라이언트
- `apps/backend` — FastAPI 서버 (AI 런타임·검출·워커 포함)
- `ml`           — AI 자산/실험 (LoRA 학습·프롬프트·평가)
- `infra`        — 도커·배포·IaC
- `docs`         — 설계 문서

## 빠른 시작
1. 로컬 인프라 기동: `docker compose up -d` (또는 `make up`) — postgres(pgvector) + redis
2. 백엔드: `make backend` (자세한 건 `apps/backend/README.md`)
3. 모바일: `cd apps/mobile && flutter create . && flutter pub get && flutter run`
4. VSCode: 루트의 `snapforge.code-workspace` 열기 (멀티루트)

공통 명령은 `make help`.
