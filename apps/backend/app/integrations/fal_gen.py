"""인식 라벨(canonical_key+description) → fal text→image(물체가 살아난 크리처) → PNG bytes.
(fal_client는 호출 시 지연 임포트. 이미지 입력 없음 — 순수 t2i.)"""
from __future__ import annotations

import base64
import re
from dataclasses import dataclass

import httpx

# ── t2i 튜닝 상수(값만 바꿔 반복) ─────────────────────────────────
IMAGE_SIZE = "square_hd"


@dataclass(frozen=True)
class ModelSpec:
    model_id: str           # fal 모델 id
    supports_negative: bool  # False=negative_prompt 무시(Flux 계열 등)
    steps: int              # num_inference_steps(모델별 최적 상수)


# A/B 노브: 키만 화이트리스트(엔드포인트가 검증).
MODELS = {
    "sdxl": ModelSpec("fal-ai/fast-sdxl", supports_negative=True, steps=30),
    "flux": ModelSpec("fal-ai/flux/dev", supports_negative=False, steps=28),
}

# {object}=canonical_key(슬러그→공백), {description}=Claude 영어 묘사.
# body(1차): 물체를 *살아있는 크리처의 바디*로. themed(S3): 물체 자체가 주어(살아난 캐릭터)·원형 실루엣 유지.
_BODY = (
    "an original creature character with a cute face, big expressive eyes, "
    "little arms and legs, animated mascot, brought to life; "
    "its body is made of a {object} ({description}); "
    "anthropomorphic, ornate, glowing magical aura, stylized fantasy game art, "
    "centered full body, plain background"
)
_BODY_NO_DESC = (
    "an original creature character with a cute face, big expressive eyes, "
    "little arms and legs, animated mascot, brought to life; "
    "its body is made of a {object}; "
    "anthropomorphic, ornate, glowing magical aura, stylized fantasy game art, "
    "centered full body, plain background"
)
_THEMED = (
    "the {object} ({description}) itself brought to life as a character — "
    "retaining its original silhouette, exact shape and proportions, "
    "adding only expressive eyes, a small mouth and minimal tiny limbs, "
    "in the style of a Pixar object character, stylized game art, "
    "centered full body, plain background"
)
_THEMED_NO_DESC = (
    "the {object} itself brought to life as a character — "
    "retaining its original silhouette, exact shape and proportions, "
    "adding only expressive eyes, a small mouth and minimal tiny limbs, "
    "in the style of a Pixar object character, stylized game art, "
    "centered full body, plain background"
)
TEMPLATES = {
    "body": (_BODY, _BODY_NO_DESC),
    "themed": (_THEMED, _THEMED_NO_DESC),
}

# 기기 A/B 승자(2026-06-24): flux × themed × guidance 3.5 = 가장 크리처다움 → 새 기본값.
# 노브(model·tmpl·guidance 쿼리 파라미터)는 유지 — 다른 물체 재튜닝용. 재튜닝 시 여기만 갱신.
DEFAULT_MODEL = "flux"
DEFAULT_TMPL = "themed"
DEFAULT_GUIDANCE = 3.5

# fast-sdxl는 negative로 회피. Flux는 negative 무시 → 회피를 positive로 부착.
NEGATIVE_PROMPT = (
    "plain object, inanimate, no face, just an object, lifeless, still life, product photo, "
    "photo, photograph, photorealistic, realistic, 3d render, "
    "separate character beside the object, multiple subjects, "
    "text, watermark, cluttered background"
)
POSITIVE_GUARD = (
    "a living creature character with a face, eyes, and limbs — not a lifeless plain "
    "inanimate object; a single subject only; clean plain background; no text or watermark"
)
GENERIC_OBJECT = "object"
# S3 전환(방식 b): themed(물체-정체성) 경로는 자체 문구가 강해 POSITIVE_GUARD 생략 —
# spike 조건(가드 없음)과 일치, "living creature" 가드가 물체-실루엣 보존을 희석하지 않도록.
_GUARDLESS_TMPLS = frozenset({"themed"})
# ──────────────────────────────────────────────────────────────────

_UNSAFE = re.compile(r"[{}\x00-\x1f]")
_WS = re.compile(r"\s+")


def _safe(s: str | None) -> str:
    """프롬프트 주입/포맷 깨짐 방어: {}·제어문자 제거, 공백 collapse, 200자 캡."""
    t = _UNSAFE.sub(" ", s or "")
    return _WS.sub(" ", t).strip()[:200]


def build_creature_prompt(canonical_key: str | None, description: str | None,
                          *, model: str = "sdxl", tmpl: str = "body") -> str:
    """model/tmpl은 MODELS/TEMPLATES의 키여야 함(엔드포인트가 400으로 검증;
    아니면 KeyError)."""
    obj = _safe(canonical_key).replace("_", " ").strip() or GENERIC_OBJECT
    desc = _safe(description)
    with_desc, no_desc = TEMPLATES[tmpl]
    prompt = (with_desc if desc else no_desc).format(object=obj, description=desc)
    if not MODELS[model].supports_negative and tmpl not in _GUARDLESS_TMPLS:   # Flux 등: 회피를 positive로 (themed=S3는 생략)
        prompt = f"{prompt}; {POSITIVE_GUARD}"
    return prompt


def _build_args(canonical_key: str | None, description: str | None, *, seed: int,
                model: str, tmpl: str, guidance: float | None) -> dict:
    spec = MODELS[model]
    args: dict = {
        "prompt": build_creature_prompt(canonical_key, description, model=model, tmpl=tmpl),
        "image_size": IMAGE_SIZE,
        "num_inference_steps": spec.steps,
        "seed": seed,
    }
    if spec.supports_negative:
        args["negative_prompt"] = NEGATIVE_PROMPT   # Flux엔 미포함(무시되므로)
    if guidance is not None:
        args["guidance_scale"] = guidance           # 없으면 fal 기본값
    return args


async def generate(canonical_key: str | None, description: str | None, *,
                   seed: int = 0, model: str = "sdxl", tmpl: str = "body",
                   guidance: float | None = None) -> bytes:
    import fal_client  # 지연 임포트

    handler = await fal_client.submit_async(
        MODELS[model].model_id,
        arguments=_build_args(canonical_key, description, seed=seed, model=model,
                              tmpl=tmpl, guidance=guidance),
    )
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content


KONTEXT_MODEL = "fal-ai/flux-kontext/dev"
# spike 검증(2026-07-02): 3형태×3seed 정체성 보존 + 걷기 성공.
WALK_INSTR = (
    "Keep this object-creature identical — same object silhouette, exact shape, "
    "proportions, colors, and face. Do NOT make it more biological or animal-like. "
    "Change only the pose: the object walking on its small limbs, mid-stride, "
    "legs apart. Plain background."
)

# attack 포즈: 병종(attack_type)별. WALK_INSTR과 같은 object-정체성 보존 preamble(생물화
# 금지) + 포즈 지시. spike(2026-07-07)에서 생물반전 억제 검증된 object-어휘 계열.
ATTACK_MELEE_INSTR = (
    "Keep this object-creature identical — same object silhouette, exact shape, "
    "proportions, colors, and face. Do NOT make it more biological or animal-like. "
    "Change only the pose: mid-attack, lunging forward with a melee strike on its "
    "small limbs, aggressive. Plain background."
)
ATTACK_RANGED_INSTR = (
    "Keep this object-creature identical — same object silhouette, exact shape, "
    "proportions, colors, and face. Do NOT make it more biological or animal-like. "
    "Change only the pose: mid-attack, firing/projecting a ranged attack forward on "
    "its small limbs, aiming. Plain background."
)


def _pose_instr(kind: str, attack_type: str | None = None) -> str:
    """kind(+attack_type) → Kontext 지시 프롬프트. walk·attack(병종별) 구현."""
    if kind == "walk":
        return WALK_INSTR
    if kind == "attack":
        return ATTACK_RANGED_INSTR if attack_type == "ranged" else ATTACK_MELEE_INSTR
    raise ValueError(f"unknown pose kind {kind}")


def _pose_args(image_url: str, instr: str, *, seed: int) -> dict:
    """Kontext pose arg 빌더(순수). _walk_args가 이걸로 위임."""
    return {
        "image_url": image_url,
        "prompt": instr,
        "num_inference_steps": 28,
        "guidance_scale": 2.5,
        "seed": seed,
    }


def _walk_args(image_url: str, *, seed: int) -> dict:
    """Kontext walk arg 빌더(순수·테스트 대상). _pose_args 위임 — 출력 무변경."""
    return _pose_args(image_url, WALK_INSTR, seed=seed)


async def _upload_png(png: bytes) -> str:
    """로컬 PNG → fal image_url. upload_async 우선, 실패 시 data_uri 폴백."""
    import fal_client
    try:
        return await fal_client.upload_async(png, "image/png")
    except Exception:  # noqa: BLE001
        return "data:image/png;base64," + base64.standard_b64encode(png).decode()


async def generate_pose(kind: str, idle_png: bytes, attack_type: str | None = None, *,
                        seed: int = 1) -> bytes:
    """idle 스프라이트(PNG) → Kontext kind 포즈 raw PNG. rembg는 호출측.
    walk는 generate_walk에 위임(테스트 모킹 지점을 fal_gen.generate_walk 단일화 —
    pose_pipeline이 kind="walk"로 이 함수를 호출해도 monkeypatch된 generate_walk가 실행됨,
    동일 모듈 내 바인딩이 늦게 해석되기 때문)."""
    if kind == "walk":
        return await generate_walk(idle_png, seed=seed)
    import fal_client
    image_url = await _upload_png(idle_png)
    instr = _pose_instr(kind, attack_type)
    handler = await fal_client.submit_async(
        KONTEXT_MODEL, arguments=_pose_args(image_url, instr, seed=seed))
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content


async def generate_walk(idle_png: bytes, *, seed: int = 1) -> bytes:
    """idle 스프라이트(PNG) → Kontext walk 포즈 raw PNG. rembg는 호출측."""
    import fal_client
    image_url = await _upload_png(idle_png)
    handler = await fal_client.submit_async(
        KONTEXT_MODEL, arguments=_walk_args(image_url, seed=seed))
    result = await handler.get()
    img_url = result["images"][0]["url"]
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        r.raise_for_status()
        return r.content
