# Snapforge — 아키텍처 개요

## 컨셉
사진으로 찍은 물건이 전투 카드가 되는 1:1 턴제 카드 배틀러.

## 스택
- 클라이언트: Flutter (2.5D, Flame/Rive, 카메라·센서)
- 백엔드: FastAPI + PostgreSQL(pgvector) + Redis + 오브젝트 스토리지 + ARQ
- AI: VLM(속성 추출) → CLIP(디덥 임베딩) → 결정적 룰북 → Diffusion+LoRA(아트)
- 검출: OpenCV 시차/모아레 + 기기 깊이 + 클라우드 NSFW
- GPU: 서버리스(fal.ai/Modal), 확장 시 RunPod

## 데이터 도메인 (5)
1. 컬렉션·카탈로그: canonical_item(디덥·고정예산100·디플레), user_card(개인 레이어), effect, deck/deck_card
2. 전투·소셜: match/match_participant(스냅샷 비동기), friendship
3. 보상·코스메틱: chest/chest_reward, cosmetic/user_cosmetic
4. 결제·원장: product/purchase, currency_ledger
5. 진행: season/battle_pass_tier/user_season_progress, quest/user_quest

## 변환 규칙 (핵심)
- 출력은 스칼라 전투력이 아니라 타입·스탯분배·효과·레어도 4가지.
- 스탯: 같은 코스트·같은 효과군 = 같은 cv(티어 양자화) — 코스트 내 절대 강자 없음. 합은 파생값, 파워의 가격은 코스트(1~9).
- 타입 상성(단일 순환): 금속 > 유기물 > 액체 > 전자 > 광물 > 금속.
- 효과는 물체 의미 → 큐레이션 풀. 레어도 = 물체 발견 희귀도(코스메틱 전용, 전투 영향 없음). 덱 코스트 = 스탯 파생 룰북(1–9) + 즉발 효과 +1.
- 정규 아이템당 1회 변환 후 캐시 → 리롤 불가, 인기 디플레로 어뷰징 방지.

## 강화·경제
- 강화: 조각 + 골드 (+ 범용 강화석 와일드카드). 4스탯 비례 상승(분배 보존). 매칭은 덱 파워로 버킷팅.
- 시즌 6주, 배틀패스 무료/프리미엄(독점 코스메틱·강화 가속·크리스탈). 카드는 UGC라 패스에 미포함.
