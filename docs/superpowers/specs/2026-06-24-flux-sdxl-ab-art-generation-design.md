# Flux↔SDXL A/B 아트 생성 (concept-gen) — 설계

날짜: 2026-06-24 · 브랜치: feat/concept-generation · 범위: 백엔드만

## 배경 / 문제

기기 테스트에서 1차 크리처 템플릿(`body`: "its body is made of a {object}")이 여전히
살아있는 크리처가 아니라 *물체*로 렌더된다. 가설: fast-sdxl의 캐릭터-성 한계 + 지금은
**단일 모델·단일 프롬프트·단일 guidance** 한 조합만 보고 판단 중. 한 값(예: Flux
guidance=3.5)만 보고 "Flux 별로"라고 단정하면 안 된다 — Flux는 guidance가 캐릭터-성/프롬프트
준수에 크게 작용한다.

해결: 모델(`fast-sdxl`↔`Flux`)·템플릿(`body`↔`themed`)·`guidance`를 **generate-art 쿼리
파라미터로 토글**해, 기기에서 curl로 다조합 A/B를 돌리고 어느 조합이 물체를 크리처로
끌어올리는지 사람이 사후 대조한다.

### 비목표 (YAGNI)
- 모바일 변경 없음 (curl/httpie로 백엔드 직접 타격).
- env 변수 없음.
- 선택 설정(model/tmpl/guidance) DB 영속 없음 — transient A/B는 `force=true`로 덮어씀.
- "어느 조합이 더 낫다"는 자동 판정 없음 — 사람이 기기에서 시각 판단.

## 확정 결정
- A/B 전환 = generate-art 쿼리 파라미터 (앱/재시작 무관).
- 노브 = 모델 + 템플릿 + guidance. `steps`는 모델별 상수.
- 기본값 `model=sdxl, tmpl=body, guidance=None` → **현 출력과 비트단위 동일(무회귀)**.
- Flux는 `negative_prompt`를 무시 → 회피 큐를 positive guard로 **양 템플릿(body·themed)**에 부착.

## 아키텍처 (Approach A — fal_gen variant registry)

선택 근거: 생성/모델 지식을 `fal_gen` 한 모듈에 집중, `build_creature_prompt`를 순수 함수로
유지(4조합 단위테스트 용이), 기본값 경로가 현 동작과 동일(데이터 심 보존). 대안 B(모델별
함수 디스패치)는 프롬프트 조립·템플릿 조회가 중복돼 drift 위험 → 기각.

### 1. 파라미터 표면 — `POST /api/v1/cards/generate-art`

기존 `force: bool = False` 옆에 쿼리 파라미터 추가:

| 파라미터 | 타입 | 기본 | 허용 |
|---|---|---|---|
| `model` | str | `sdxl` | `sdxl`, `flux` |
| `tmpl` | str | `body` | `body`, `themed` |
| `guidance` | float \| None | `None` | `[1.0, 20.0]` 범위, 없으면 미전달 |

- 미허용 `model`/`tmpl`, 또는 범위 밖 `guidance` → `400`(명확 메시지).
- `recognize` 엔드포인트는 **무변경**(거긴 아트 생성이 없음).
- 멀티파트 엔드포인트라도 쿼리 파라미터는 동작한다(기존 `force`가 이미 그렇게 동작).

### 2. fal_gen registry

```python
@dataclass(frozen=True)
class ModelSpec:
    model_id: str          # fal 모델 id
    supports_negative: bool
    steps: int             # num_inference_steps (모델별 최적 상수)

MODELS = {
    "sdxl": ModelSpec("fal-ai/fast-sdxl", supports_negative=True,  steps=30),
    "flux": ModelSpec("fal-ai/flux/dev",  supports_negative=False, steps=28),
}
TEMPLATES = {
    "body":   (BODY_TMPL,   BODY_TMPL_NO_DESC),    # 현 1차 상수
    "themed": (THEMED_TMPL, THEMED_TMPL_NO_DESC),  # 현 2차(주석 해제)
}
```

- `BODY_*` = 현 `CREATURE_TEMPLATE` / `..._NO_DESC` (1차).
- `THEMED_*` = 현재 주석 처리된 2차안("…themed after a {object}…")을 상수로 승격.
- `POSITIVE_GUARD` = `NEGATIVE_PROMPT` 회피 큐의 긍정형 재서술:
  `"a living creature character with a face, eyes, and limbs — not a lifeless plain
  inanimate object; a single subject only; clean plain background; no text or watermark"`.
- `steps`는 모델별 상수로 노출(코드에서 핫튠). sdxl=30(현 값 유지), flux=28(flux/dev 기본).

### 3. `build_creature_prompt(key, desc, *, model="sdxl", tmpl="body") -> str`

1. `obj = _safe(key).replace("_"," ") or GENERIC_OBJECT`, `desc = _safe(desc)` (현 로직 유지).
2. `TEMPLATES[tmpl]`에서 desc 유무로 템플릿 선택 → `.format(object=obj, description=desc)`.
3. `if not MODELS[model].supports_negative:` → `prompt += "; " + POSITIVE_GUARD`.
   → **body·themed 어느 쪽이든** Flux면 guard 부착 ⇒ Flux×body·Flux×themed 둘 다 회피 큐가
   positive에 들어가 4조합이 공정.
4. 순수 함수(부수효과·I/O 없음).

`model`/`tmpl`이 키에 없으면 `KeyError` 대신 호출 전 엔드포인트에서 검증(§7). 단위테스트는
유효 키만 전달.

### 4. `generate(key, desc, *, seed=0, model="sdxl", tmpl="body", guidance=None) -> bytes`

```python
spec = MODELS[model]
args = {
    "prompt": build_creature_prompt(key, desc, model=model, tmpl=tmpl),
    "image_size": IMAGE_SIZE,
    "num_inference_steps": spec.steps,
    "seed": seed,
}
if spec.supports_negative:
    args["negative_prompt"] = NEGATIVE_PROMPT      # Flux엔 미포함
if guidance is not None:
    args["guidance_scale"] = guidance              # 없으면 fal 기본값 사용
# fal_client.submit_async(spec.model_id, arguments=args) → png bytes (현 로직 유지)
```

**무회귀 핵심**: `model=sdxl, guidance=None` → args = `{prompt, negative_prompt, image_size,
num_inference_steps:30, seed}` = 현재와 **완전히 동일**(현재도 guidance_scale을 안 보냄).
Flux는 신규라 회귀 대상 아님.

### 5. 배선 (card_pipeline)

- `_generate_sprite(key, desc, *, model, tmpl, guidance)` → `generate(...)`로 3값 전달.
  `seed=attempt`(0, 재시도 1) 유지.
- `generate_art(session, photo, recog, *, force=False, model="sdxl", tmpl="body",
  guidance=None)` → `_generate_sprite`로 전달.
- 엔드포인트가 쿼리 3값을 `generate_art`로 넘김.

### 6. 로깅 + 설정↔출력 대조

- `_generate_sprite`/`generate_art` 로그에 `model · tmpl · guidance(값 또는 "default") ·
  seed(성공 attempt) · tier · degraded · cacheable` 포함.
- generate-art 응답에 헤더 추가:
  `X-Gen-Config: model=flux;tmpl=body;guidance=5.0;seed=0` (guidance 미지정 시 `guidance=default`).
  → curl 스크립트가 이 헤더로 출력 PNG 파일명을 생성("설정을 파일명에 박기"). 응답 바디는
  `CardPayload` 그대로(스키마 무변경).

### 7. 검증

- `fal_gen`이 `MODELS`/`TEMPLATES` 키를 export.
- 엔드포인트 **본문에서 수동 검증**(FastAPI `Query(ge/le)`가 아님 — 그건 422를 냄): `model`/
  `tmpl` 멤버십 + `guidance ∈ [1.0, 20.0]`를 체크해 위반 시 `HTTPException(400)`. 세 파라미터
  모두 **일관되게 400**. 잘못된 fal 모델 id가 fal에 도달하지 못함.

## 테스트 (기존 확장, 새 프레임워크 없음)

- **test_fal_gen.py**
  - `build_creature_prompt` 4조합(sdxl/flux × body/themed) 파라미터화:
    - flux 변형은 `POSITIVE_GUARD` 포함 + `{}`·빈괄호 `()` 없음.
    - `themed`는 "themed after", `body`는 "its body is made of" 포함.
    - sdxl 변형엔 guard **미포함**(회피는 negative_prompt 담당).
  - 기존 3개 테스트(기본값 경로)는 그대로 통과(시그니처 기본값 유지).
  - `generate()` arg 조립: `fal_client.submit_async`를 monkeypatch해 args 캡처 →
    flux엔 `negative_prompt` 없음·`num_inference_steps=28`; sdxl엔 `negative_prompt` 있음·
    `=30`; `guidance` 전달 시 `guidance_scale` 포함, None이면 키 없음.
- **test_cards_endpoint.py**
  - fake `generate_art`가 kwargs 캡처 → 엔드포인트가 `model`/`tmpl`/`guidance` 전달 검증.
  - `model=foo` → 400; `guidance=99` → 400; 정상 호출 응답에 `X-Gen-Config` 헤더 존재.
- 전부 순수/mock(실 fal 호출 없음). `DEBUG=false pytest`.

## 무회귀 / 데이터 심 체크리스트
- [ ] `model=sdxl, tmpl=body, guidance=None`(기본) → generate() args가 현재와 동일.
- [ ] `recognize` 엔드포인트·스키마 무변경.
- [ ] `CardPayload` 응답 바디 무변경(헤더만 추가).
- [ ] 모바일 `card_gen_service` 무변경(전송 파라미터 동일).
- [ ] DB 스키마·`canonical_repo` 무변경.

## A/B 실행 흐름 (참고, curl)
1. `POST /recognize?force=true` (MISS 보장) → `canonicalKey` + `description` + 인식 카드 획득.
2. 같은 사진으로 조합별 `POST /generate-art?model=…&tmpl=…&guidance=…&force=true`
   (예: sdxl/body, flux/body/3.5, flux/body/5, flux/body/7, flux/themed/5 …).
3. 각 응답의 `X-Gen-Config` 헤더로 PNG 저장명을 만들어 눈으로 비교 → 승자 조합을 코드 기본값/
   템플릿으로 승격(후속).
