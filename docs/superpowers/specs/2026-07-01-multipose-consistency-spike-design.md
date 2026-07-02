# 멀티포즈 워크사이클 C — 일관성 Spike 설계

날짜: 2026-07-01
상태: **R&D spike (go/no-go 실험)**. C 구현이 아니라 "C가 가능한지" 확인.
관련: 백로그 노트 `2026-06-30-multipose-walkcycle-c-backlog.md`(3블로커·접근표), 렌더 B(flip 드롭 한계).

## 1. 목표 · 비목표

**목표**: 실제 fal 호출로 핵심 질문에 답한다 — **"같은 크리처 A에서 걷기 포즈(및 측면 시점)를 생성하면 첫(idle) 크리처와 같은 캐릭터로 나오나?"** → C 가능 여부·접근 판정.

**비목표**: C 구현·앱 통합·파이프라인 배선·저장/스키마·비용 최적화. 스크립트는 **버려질 실험**(투자 최소, 미커밋).

**판정 게이트**: Kontext가 ①일관성 ②포즈/시점 변화를 만족 → **C 가능 → C 본설계(brainstorm→spec→plan)로**. 불만족 → ControlNet(OpenPose+IP-Adapter) 시도 or C 재고.

## 2. 배경 (노트 이후 변화)

노트(6/30)의 접근표는 낡음 — 이후 **FLUX.1 Kontext**(지시 기반 이미지 편집, *바뀌지 않는 부분 보존*이 설계 목적)가 "같은 캐릭터·다른 포즈"의 최강 후보로 등장. fal 지원 확인(2026-07):
- **Kontext**: `fal-ai/flux-kontext/dev` — `image_url`+`prompt`(편집 지시)→img. steps 28·guidance 2.5·seed. img2img strength 딜레마를 우회(보존이 본질).
- **img2img**: `fal-ai/flux/dev/image-to-image` — `image_url`+`prompt`+`strength`(0~1). 낮으면 포즈 안 변함/높으면 캐릭터 잃음(딜레마).
- (ControlNet OpenPose = `fal-ai/flux-general`, 골격+IP-Adapter — spike 범위 밖, 폴백.)

현 fal 통합은 **순수 t2i**(`fal_gen.py`, 이미지 입력 없음). spike가 image-input 경로의 첫 실험.

## 3. 입력 크리처 (형태 스펙트럼 필수 3개)

우유팩 단독은 "그 물체에만 되는지" 판정 불가 → **형태 스펙트럼 커버**(예전 A/B 우유-단독 불안 재발 방지):
- **우유팩**(milk carton) — 딱딱/각진 박스형.
- **가위**(scissors) — 날카로움/금속/얇은 형태.
- **화분**(flowerpot/plant) — 유기적/부드러움.

각 크리처의 **idle sprite는 기존 `fal_gen.generate()`(t2i)로 생성**(실제 생성기 출력 = 실사용 대표). 이 idle이 각 편집의 입력.

## 4. 접근 · 파라미터

각 크리처의 idle sprite를 입력으로:
- **Kontext — 포즈**: `prompt`="same creature, identical body/colors/face, now in a walking pose, mid-stride". **seed 3개**(핵심: 여러 포즈가 seed 달라도 일관되나 = C는 포즈마다 별 생성이라 seed-일관성이 관건). guidance 2.5·steps 28.
- **Kontext — facing(시점)**: `prompt`="same creature, identical appearance, side/three-quarter view". (렌더 B가 flip 드롭한 한계 = 정면 스프라이트. 측면 시점이 같은 캐릭터로 나오면 flip/facing도 이 경로로 풀림 — 한 spike에서 싸게 검증.)
- **img2img — 기준선**: `prompt`="the creature walking, side view", **strength 0.3 / 0.5 / 0.7**(딜레마 지점 관찰).

## 5. 방법 · 결과표

각 크리처마다 idle 원본 + 아래 변형들을 **한 폴더에 나란히 저장**(파일명에 접근·파라미터). 실행 후 **육안 판정**으로 결과표를 채운다(spike라 자동 지표 없음 — 예전 A/B 방식).

**결과 (2026-07-02 실행, 21 gen 호출, 육안):**

| 크리처 | Kontext 포즈(seed1/2/3) | Kontext facing | img2img(s0.3/0.5/0.7) |
|---|---|---|---|
| 우유팩 | ①**상**(3seed 동일 크리처) ②**상**(걷기 명확; seed2만 약간 약함) | ①상 ②**하**(정면 유지, 회전 거의 안 함) | ①상 ②**하**(3 strength 모두 idle 유지, 포즈 안 변함) |
| 가위 | ①**상** ②**상**(3seed 걷기·정체성 유지) | ①상 ②**하**(정면 유지) | ①상 ②**하** |
| 화분 | ①**상** ②**상** | ①상 ②**중**(¾ 회전 성공) | ①상 ②**하**(str0.7도 idle) |

③ 지연/비용: **img2img 6~9s(안정)**, rembg 빠름, **Kontext dev 15s~16분(변동 극심** — 956/993/970s 이상치 3건). 21 gen 호출 ≈ <$1. 벽시계는 Kontext 이상치로 ~45분.

- **①일관성**: idle의 그 크리처로 알아볼 만한가(몸체·색·얼굴 동일성). seed 3개 걸쳐 일관된가.
- **②포즈/시점 변화**: 실제로 걷는 자세/측면 시점으로 바뀌었나(변화 없음도 실패).
- **③지연/비용**(집계): 호출당 latency·대략 비용. (총 ≈ 3 idle t2i + 크리처당 [포즈3+facing1+img2img3]=7 → ~24 fal 호출, 수 센트 규모.)
### VERDICT (2026-07-02): **C 진행 가능 (Kontext walk 경로).**

- **Kontext = walk 포즈 성공.** 3형태(딱딱 우유팩·날카로움 가위·유기적 화분) × 3 seed **모두 같은 크리처 유지**(몸체·색·얼굴·부속물[가위/새싹]까지) + **실제 걷기 mid-stride**. 핵심 블로커(일관성)가 실측으로 풀림 → **C 가능**.
- **img2img = 부적합.** strength 0.3/0.5/0.7 전부 정체성은 유지하나 **포즈가 idle에서 안 바뀜**(딜레마 실측 확인). 멀티포즈엔 Kontext 결정적 우위.
- **facing = 부분적.** Kontext facing이 정체성은 유지하나 시점 변화는 약함(가위/우유팩 정면 유지, 화분만 ¾). **field-B flip 한계는 Kontext로 부분 해결** — 별도 프롬프트/레버 R&D 필요, 지금은 신뢰도 낮음(C 1차에서 제외 권장).
- ⚠️ **실시간(블로커 3) 재평가 = 새 관문.** Kontext dev fal 지연이 **15s~16분 극변동**(이상치 3/9). 촬영-블로킹 UX 불가 → **포즈 생성은 반드시 비동기**(idle 즉시 카드화, walk 등 추가 포즈는 백그라운드/지연 생성·캐시). 또는 Kontext pro/acceleration 검증 필요.
- **다음**: C 본설계(brainstorm→spec→plan) 진행. 전제: (a) **포즈 비동기 생성**(촬영 안 막음), (b) walk 우선(facing는 별도 R&D), (c) 비용/저장(블로커 2)은 C 본설계에서 — 포즈 N장 = base64 N배라 오브젝트 스토리지 압박 검토.

## 6. 형태 (버려질 스크립트)

- **위치**: `apps/backend/spike_multipose.py`(백엔드 루트 — `app.core.config.settings`가 `.env`의 FAL_KEY 로드 + `app.integrations.fal_gen` 재사용 가능). **미커밋**(투척 실험).
- **실행**: `cd apps/backend && python spike_multipose.py`(venv·FAL_KEY 필요).
- **동작**: 3 크리처 idle을 `fal_gen.generate()`로 생성 → 각 PNG를 fal에 업로드(`fal_client.upload`)해 `image_url` 확보 → Kontext(포즈 seed×3 + facing) + img2img(strength×3) 호출(각 모델 id 직접) → 결과 PNG를 `apps/backend/spike_out/<크리처>/`에 idle 원본과 나란히 저장. 콘솔에 호출별 latency 출력.
- **산출물**: `spike_out/` 이미지 폴더(육안) + 이 설계 doc의 결과표를 채운 findings. 앱 코드 무변경.

## 7. 리스크 · 노트

- Kontext는 identity 보존을 **파라미터가 아니라 모델**로 함(fal 문서에 보장 파라미터 없음) → spike가 실측으로 확인하는 이유.
- fal 이미지 입력은 URL이라 로컬 idle PNG를 업로드해야 함(`fal_client.upload`/`upload_file`).
- 3형태 중 일부만 되면(예: 딱딱한 우유팩은 되고 유기적 화분은 안 됨) → 그 자체가 C 설계 입력(형태별 접근 분기 필요할 수도).
- 이 spike는 **일관성·포즈**만 본다. 비용/시간/저장(블로커 2·3)은 C 본설계에서(spike가 pass면).
