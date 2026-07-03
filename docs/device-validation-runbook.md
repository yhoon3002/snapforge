# 기기 검증 런북 (living doc)

실기기 검증 항목: **① 컬렉션 영속화**(2e6f44f) · **② B 전신 스프라이트 렌더**(06e6146) · **③ 멀티포즈 C walk**(feat/multipose-c + canonicalKey 0dd5b78) · **④ 전투 사거리 근접/원거리**(combat-ranges 693b224).
전제 공통: 백엔드 살아있고(FAL_KEY 로드), 마이그 반영된 DB(walk 3컬럼 + attack_type), 실기기가 터널로 백엔드에 도달.

> 터널 URL·기기 ID는 세션마다 바뀌니 명령의 `<...>`를 그때 값으로 채운다. reset_db는 최신 마이그(attack_type 포함)까지 재구축하므로 병종 검증도 같은 환경.

---

## 1. 환경 기동 (순서 지킬 것)

### 1-1. 인프라
```bash
cd /Users/lim_younghoon/Desktop/snapforge
docker compose up -d
docker exec snapforge-db-1 pg_isready        # 성공 신호: "accepting connections"
```
**성공 신호:** `pg_isready` → `... accepting connections`. redis도 `docker ps`에 Up.

### 1-2. DB 리셋 — ⚠️ `DEBUG=true` 필수 (walk 3컬럼 + attack_type 반영)
```bash
cd apps/backend && source .venv/bin/activate
DEBUG=true python -m app.scripts.reset_db
```
**성공 신호:** `DB reset: drop_all + alembic upgrade head 완료`.
- ⚠️ `DEBUG=true` 안 하면 스크립트가 `reset_db는 DEBUG=true에서만` 하고 **거부**(운영 데이터 보호). 그럼 walk 3컬럼(walk_sprite_base64/walk_status/walk_requested_at)이 안 생겨 generate-pose가 500난다 — deck_cost 계열 사건.
- 확인(선택): `docker exec snapforge-db-1 psql -U postgres -d snapforge -c "\d canonical_item" | grep walk` → walk_* 3컬럼 보이면 OK.

### 1-3. 백엔드 기동 — .env에 FAL_KEY + CLAUDE_API_KEY 있어야 함
```bash
cd apps/backend            # venv 활성 상태
python -m uvicorn app.main:app --reload
```
**성공 신호:** `Uvicorn running on http://127.0.0.1:8000` + `Application startup complete`.
- **키 로드 확인:** `.env`에 `FAL_KEY`(없으면 스프라이트가 stub echo라 walk도 불가) + `CLAUDE_API_KEY`(없으면 recognize 실패). `grep -E 'FAL_KEY|CLAUDE_API_KEY' apps/backend/.env`로 존재만 확인.
- DEBUG는 이제 기동 스키마에 영향 없음(create_all 은퇴, lifespan no-op). 관례상 uvicorn은 DEBUG 미설정/false로 둔다. **schema 리셋만 DEBUG=true**(1-2).
- ⚠️ `python -m uvicorn` 필수(시스템 uvicorn 충돌 회피).

### 1-4. 터널 (실기기가 맥 백엔드 도달)
```bash
cloudflared tunnel --url http://localhost:8000
```
**성공 신호:** 콘솔에 `https://<랜덤>.trycloudflare.com` 출력 → 이 URL 복사.
- 대안: 같은 LAN이면 `http://<맥LAN_IP>:8000`.
- ⚠️ 커밋된 기본값은 `http://localhost:8000`(기기에선 맥에 못 닿음) → **반드시 `--dart-define`로 주입**(1-5).

### 1-5. 앱 기동 (실기기, 릴리즈)
```bash
cd apps/mobile
flutter devices                              # 기기 ID 확인
flutter run --release -d <device-id> --dart-define=BACKEND_URL=<터널URL>
```
**성공 신호:** 앱 설치·실행 → 홈 허브 뜨고 하단 5탭. (디버그 attach가 iOS 26.5에서 불안정 → **릴리즈**로 단독 실행.)
- 연결 스모크: 촬영 탭 → 셔터 → "인식…" 진행되면 기기↔백엔드 도달 OK. 즉시 실패(에러 스낵/타임아웃)면 §트러블슈팅.

---

## 2. 검증 절차 + 관찰 체크리스트

> 순서 권장: **① 촬영·수집(영속화 준비 겸 walk 킥)** → **② 그 카드로 전투(B 렌더)** → 앱 종료·재시작 → **① 영속화 확인** → **③ walk 확인(다음 세션 전투)**. 한 번의 촬영이 3건 모두의 씨앗이 된다.

### ① 컬렉션 영속화 (2e6f44f)
**절차:**
1. 촬영 탭 → 물체 촬영 → (MISS면 "OO 인식!" → 처리 애니 → 아트 리빌 / HIT면 즉시 리빌) → **수집** 탭.
2. 컬렉션 탭에서 방금 카드 보이는지 확인(아트 이미지 뜨는지).
3. **앱 완전 종료**(iOS 앱 스위처에서 위로 스와이프 — 백그라운드 아님, 완전 kill).
4. 앱 재시작.

**체크리스트:**
- [ ] 재시작 후 컬렉션에 그 카드가 **남아있다**(사라지지 않음).
- [ ] 카드 **아트 이미지가 다시 뜬다**(아이콘 폴백 아님 = `<id>.png` 하이드레이트 성공).
- [ ] 촬영 카드가 mock 카드들 **앞**에 온다(최신 우선).
- [ ] 같은 카드가 **중복 안 뜬다**(이중 prepend 가드).

**판정:** 카드 유지 + 아트 복원 = **통과**. 카드는 남는데 아이콘만 뜨면 → 이미지 파일 하이드레이트 문제(**재확인**, `<id>.png` 저장/로드 경로).

### ② B 전신 스프라이트 렌더 (06e6146)
**절차:** 홈 "전투 시작" → 그 생성 카드가 포함된 덱으로 전투 진입 → 유닛 배치·이동·교전 관찰.

**체크리스트:**
- [ ] 스프라이트가 **발밑 지면에 앵커**(공중에 뜨거나 파묻히지 않음), 그림자 발밑 고정.
- [ ] **HP바 = 머리 위**, **데미지 숫자(-X) = 머리 위**에서 상승(몸통·발밑 아님).
- [ ] 피격 시 **flash**, 교전 시 windup→strike→recoil + 스파크가 **몸통/머리에 부착**(엉뚱한 위치 아님).
- [ ] 이동 시 **워크 모션**(bob + 약한 sway), 정지 시 idle bob만.
- [ ] 8장이 몰려도 **"군무"(동시 같은 위상) 없음**(id 위상 desync).
- [ ] **소유자색** 베이스 링으로 아군/적 식별됨.
- [ ] sway가 "빙빙 도는 느낌" 과하지 않음(`_kSwayAmp=2.5` 튜닝 결과 체감).

**판정:** 위 전부 자연스러우면 **통과**. 앵커 어긋남·VFX 위치 이상·군무는 **재확인**(`FieldSpriteGeometry`/위상). 수치 미세 불만은 `render/battle_game.dart` 상수 핫리로드 튜닝(버그 아님).

### ③ 멀티포즈 C walk (feat/multipose-c + 0dd5b78)
> **핵심 기대:** walk 스프라이트는 **거의 항상 다음 앱 실행부터** 뜬다. Kontext 생성이 15초~16분인데 클라 폴은 촬영 후 **[2s·6s·15s] 3회(≈23초)** 뿐이라, 첫 세션엔 대개 idle 그대로다. **첫 전투에 안 걸어도 버그 아님 — 생성 중.**

**절차 (2단계 확인):**

**(A) 서버가 walk를 생성하는가 — 수 분 내, DB로 확인:**
1. ①에서 촬영·수집하면 클라가 자동으로 `POST /generate-pose` 킥(add + 다음 세션 init 재개).
2. uvicorn 접속 로그에서 `POST /api/v1/cards/generate-pose` 200 + 반복 `GET /api/v1/cards/pose/<key>` 확인(클라가 킥·폴 중).
3. 수 분 뒤 DB 상태 폴링:
```bash
docker exec snapforge-db-1 psql -U postgres -d snapforge -c \
"SELECT canonical_key, walk_status, walk_requested_at, (walk_sprite_base64 IS NOT NULL) AS has_walk FROM canonical_item ORDER BY walk_requested_at DESC NULLS LAST;"
```
- [ ] walk_status가 `pending` → 수 분 뒤 **`ready`** + `has_walk=t` 로 전이.
- [ ] `failed`면 uvicorn 로그에 `walk generation failed key=...`(스택트레이스) — FAL_KEY/Kontext 문제.

**(B) 클라가 walk를 그리는가 — 다음 앱 실행:**
4. (A)에서 `ready` 확인 후 **앱 재시작**(init이 walk 없는 카드에 ensureWalk 재개 → `GET /pose`로 sprite 수령·로컬 저장).
5. 그 카드로 전투 → 유닛이 **이동할 때** 스프라이트 관찰.

**체크리스트:**
- [ ] (A) DB walk_status가 `ready` + has_walk=t 도달(서버 생성 성공).
- [ ] (B) 재시작 후 전투에서 유닛이 **이동 중일 때 walk 포즈** 스프라이트로 바뀐다.
- [ ] **정지하면 idle** 스프라이트로 돌아온다(+ bob/sway).
- [ ] walk 포즈일 때 sway 억제됨(걷는 자세라 안 흔들려도 자연스러움).
- [ ] walk 아직 없는 카드(생성 전/실패)는 **idle로 정상 폴백**(깨지지 않음).

**판정:**
- (A) `ready` 도달 = 서버 파이프라인 **통과**.
- (B) 다음 세션 이동 시 walk 뜨고 정지 시 idle = 렌더 스왑 **통과**.
- (A)는 되는데 (B) walk가 안 뜨면 → 클라 수령/디코드/스왑 **재확인**(로컬 `<id>.walk.png` 저장됐나: `<앱 도큐먼트>/collection_images/`; 또는 poseFor/`_walkCache`).
- (A)에서 `failed` → FAL_KEY/Kontext(§트러블슈팅), **버그 아닐 수 있음**(fal 일시 오류 → 20분 stale 후 재킥).

### ④ 전투 사거리 근접/원거리 (combat-ranges 693b224)
> 병종은 Claude가 촬영 인식 때 판정 → canonical 캐시. **attackType은 로그에 안 남으니 DB로 확인**(walk_status와 동형). 판정은 canonical당 고정(리롤 없음).

**절차:**
1. **원거리 후보 촬영** — "명백히 쏘는/뿌리는/던지는" 물체: 물총·분무기·장난감 활·스프레이 등. 수집.
2. **대조군 촬영** — 아무 일반 물체: 컵·인형·책 등. 수집. (안티-스큐 "기본 근접" 검증용.)
3. **DB로 판정 확인**(수집 후):
```bash
docker exec snapforge-db-1 psql -U postgres -d snapforge -c \
"SELECT canonical_key, attack_type, (sprite_base64 IS NOT NULL) AS has_idle FROM canonical_item ORDER BY created_at DESC;"
```
4. **전투 배치** — 두 카드를 덱에 넣고(덱빌더) 전투 → 이동/교전 관찰. (원거리는 근접보다 뒤에 배치해 카이팅 체감.)

**체크리스트:**
- [ ] 원거리 후보 카드 `attack_type = 'ranged'` (Claude가 발사/분사 물체를 원거리로 판정).
- [ ] 대조군 카드 `attack_type = 'melee'` (일반 물체는 기본 근접 — 안티-스큐 작동, 원거리 남발 없음).
- [ ] 전투에서 **원거리 = 적에게 ~55 거리서 멈춰 날아가는 투사체 발사**(구조물처럼), **lunge 잽 없음**.
- [ ] **근접 = 적에 붙어서(~22) windup→strike→recoil lunge 잽**. 둘이 **시각적으로 명확히 구분**됨.
- [ ] 원거리가 근접보다 **먼저 사거리에 들어가 먼저 때린다**(카이팅 구조 — 근접이 55→22 좁히는 동안 원거리가 선타).
- [ ] (겸사) 근접 앞 + 원거리 뒤 배치가 "누가 먼저 내냐"보다 전술적으로 깊어진 느낌.

**판정:**
- 3의 attack_type이 후보=ranged/대조군=melee = **판정(B) 통과**. 둘 다 melee면 안티-스큐가 과해 원거리 안 나옴(프롬프트 재검토) / 일반 물체가 ranged면 스큐(남발).
- 4의 시각 구분(원거리 투사체+no-lunge / 근접 lunge) = **렌더 통과**. 원거리가 근접처럼 붙어 때리면 → range 병종화/EntitySnapshot.attackType 전파 **재확인**(단, ⚠️ **정지·교전 중이 아니라 실제로 접근하는 순간**에 봐야; 이미 붙은 뒤면 둘 다 제자리).
- ⚠️ 원거리도 **강 건너는 못 쏜다**(같은 강변만 교전, 다리 우회) — 정상(v1 설계).

---

## 3. 함정 / 예상 상황 (미리 알기)

- **병종(attackType) 로그 라인 없다.** recognize는 `HIT/MISS key=`만 남긴다(walk_status처럼). Claude 판정은 **DB `attack_type` 컬럼**(④-3 쿼리)으로 확인. 신규 수집은 `'melee'`/`'ranged'` 명시 저장(구 행만 NULL≡melee).
- **원거리 카드도 스프라이트 필요.** 병종은 range/투사체만 바꾼다 — 카드가 렌더되려면 `tier=clean` idle 스프라이트가 있어야(③과 동일). placeholder면 재촬영.
- **원거리가 근접처럼 보이면 타이밍 문제일 수 있다.** 원거리 vs 근접 차이는 **접근 순간**(원거리는 55서 멈춤)에 드러난다. 이미 교전에 들어가 서로 붙은/멈춘 뒤면 구분 안 됨 — 유닛이 필드를 가로질러 적에게 **다가가는 구간**을 봐라.

- **walk가 첫 세션에 안 뜬다 = 정상.** 생성 15초~16분 vs 클라 폴 ≈23초. "안 걸어도 버그 아님, 생성 중." 다음 실행에서 확실히.
- **walk 성공 로그 라인은 없다.** `_do_walk_generation`은 성공 시 로그를 안 남긴다(실패만 `walk generation failed key=...`). 진행은 **DB `walk_status`**(2③A 쿼리) + uvicorn 접속 로그(generate-pose/pose)로 본다. `tier=clean/pre_rembg/placeholder` 로그는 **idle 스프라이트(generate-art)**용이지 walk용이 아니다.
- **walk는 idle 스프라이트에 의존한다.** recognize→generate-art가 `tier=placeholder`(sprite=null)면 walk도 생성 안 됨(`_do_walk_generation`이 idle 없으면 no-op). 로그에서 `generate_art: tier=clean ... done key=...` 떠야 idle 있음 → walk 가능. `tier=placeholder`면 재촬영(조명/각도).
- **502 Bad Gateway** = 거의 uvicorn 죽었거나 터널이 엉뚱한 데 붙음. 점검: (a) uvicorn 콘솔 살아있나, (b) cloudflared가 `http://localhost:8000` 대상인가, (c) `docker ps`에 postgres Up인가(백엔드가 DB 못 붙으면 요청마다 에러). — 지난 세션 반복 함정.
- **reset_db를 DEBUG=true 없이** = 거부되어 walk 컬럼 미반영 → generate-pose 500. 항상 `DEBUG=true python -m app.scripts.reset_db`.
- **기기에서 localhost 기본값** = 맥에 못 닿음 → `--dart-define=BACKEND_URL=<터널>` 빼먹으면 인식부터 실패. 
- **컴 재시작 후** docker 내려가 있음(지난 세션들 반복) → 1-1부터 다시.

---

## 4. 부록 — 빠른 명령

**DB walk 상태 폴링:**
```bash
docker exec snapforge-db-1 psql -U postgres -d snapforge -c \
"SELECT canonical_key, walk_status, (walk_sprite_base64 IS NOT NULL) AS has_walk, (sprite_base64 IS NOT NULL) AS has_idle FROM canonical_item ORDER BY walk_requested_at DESC NULLS LAST;"
```
**DB 병종(attackType) 확인:**
```bash
docker exec snapforge-db-1 psql -U postgres -d snapforge -c \
"SELECT canonical_key, attack_type, (sprite_base64 IS NOT NULL) AS has_idle FROM canonical_item ORDER BY created_at DESC;"
```
**walk 실패 로그만 보기:** uvicorn 콘솔에서 `walk generation failed` 검색.
**idle 생성 성공 확인:** uvicorn 로그 `generate_art: tier=clean ... done key=...`.
**키 존재 확인:** `grep -E 'FAL_KEY|CLAUDE_API_KEY' apps/backend/.env`
**기기 목록:** `flutter devices`

**전체 기동 원샷(복붙용, 각 터미널):**
```bash
# T1
cd /Users/lim_younghoon/Desktop/snapforge && docker compose up -d
cd apps/backend && source .venv/bin/activate && DEBUG=true python -m app.scripts.reset_db
python -m uvicorn app.main:app --reload
# T2
cloudflared tunnel --url http://localhost:8000        # → URL 복사
# T3
cd apps/mobile && flutter run --release -d <device-id> --dart-define=BACKEND_URL=<터널URL>
```
