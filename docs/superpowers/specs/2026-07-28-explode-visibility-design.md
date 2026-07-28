# 폭발 가시화 (렌더 트랙) — 설계

날짜: 2026-07-28. 출처: ③ 효과 재조정 b 백로그("원소 이펙트 자산 재사용 폭발 버스트 강화 + 반경 표시") — 검증 정책 전환(2026-07-28)으로 관찰 대기 없이 착수.

## 문제

explode 발동 순간이 현 렌더로는 잘 안 읽힌다. 현 `_Burst`는 0.4s 소형 주황 링(8→46px) 하나뿐 —
①실제 AoE 반경(`BattleConfig.explodeRadius`=45 논리단위)이 전달 안 되고 ②누가(원소·크리처) 터졌는지
정보가 없으며 ③발동 순간의 시선 앵커가 약하다.

## 설계 (렌더 전용, sim 무접촉)

**1. 히트이펙트 자산 재사용 리팩터** — `hit_effect.dart`의 원소별 파티클 스위치를 공개 함수
`drawElementShape(...)`로 추출(r·p·색·입자수·시드 파라미터화). `drawHitEffect`는 위임 —
순수 파라미터 추출이라 동작 불변(구조적 증명).

**2. `_Burst` 확장** — `element`(터진 크리처 원소)·`color`(크리처 대표색 `_creatureColor`,
폴백 원소색)·`seed`(`hitSeed(id,id,tick)` 재사용) 보유. duration 0.4→0.55s.

**3. `_drawBursts` 3층 재작성**:
- **① 지면 진실 반경 링**: 스크린 반경 = `BattleConfig.explodeRadius × scaleAt(y)` — AoE와 동일
  (게임플레이 이해 전달이 목적이므로 렌더 임의값 금지). 첫 35% ease-out 급팽창 + 스트로크 페이드
  + 옅은 위험구역 채움(α 0.12). 지면 원(aura 글로우와 동일 규약).
- **② 원소 파티클 버스트**: `drawElementShape` 재사용 — 히트이펙트 대비 반경 2.6×·입자 +4·
  굵기 2.2×, 크리처 대표색. 앵커는 bodyMidY(히트이펙트와 동일 규약).
- **③ 코어 플래시**: 첫 30% 백열 원 팝(발동 순간 시선 앵커).

## 불변 조건

- sim·컨트롤러 무접촉 → 골든 byte-identical 자명. 스폰은 기존 sim틱당 1회 게이트(removedThisStep) 유지.
- 결정성: 시드 명시(`hitSeed`), RNG·시간 의존 없음(에이징은 기존 렌더 타이머).
- 수치(배율·duration·α)는 렌더 상수 — 핫리로드 튜닝 대상.

## Out of scope

폭발 연쇄(sim), on-bridge explode(sim 백로그), 사운드, 화면 셰이크.
