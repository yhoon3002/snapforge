# 멀티포즈 C 일관성 Spike Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development or superpowers:executing-plans. Steps use checkbox (`- [ ]`) syntax. ⚠️ 이 spike의 산출물은 **사람이 육안 판정할 이미지**라, 실행은 **inline(executing-plans) 권장**(코드 리뷰보다 이미지 관찰이 핵심).

**Goal:** 실제 fal 호출로 "같은 크리처에서 걷기 포즈/측면 시점을 생성하면 같은 캐릭터로 나오나"를 3형태로 확인 = 멀티포즈 C의 go/no-go.

**Architecture:** 버려질 백엔드 스크립트 하나(`apps/backend/spike_multipose.py`, 미커밋). 기존 `fal_gen.generate`(idle t2i)·`fal_bg.remove_background`(rembg) 재사용 + 신규 이미지-입력 호출(Kontext·img2img). 3크리처 × {Kontext 포즈(seed3)/Kontext facing/img2img(str3)} → 결과를 rembg로 배경 통일 → `spike_out/`에 자기설명적 파일명으로 idle과 나란히 저장. 사람이 결과표 채움.

**Tech Stack:** Python·`fal_client` 1.0.0·httpx. fal 모델: `fal-ai/flux-kontext/dev`(Kontext), `fal-ai/flux/dev/image-to-image`(img2img), `fal-ai/imageutils/rembg`(rembg), `fal-ai/flux/dev`(idle t2i, 기존 fal_gen).

## Global Constraints

- **버려질 실험 = 미커밋.** 스크립트(`spike_multipose.py`)·출력(`spike_out/`)은 **커밋하지 않는다.** 유일한 커밋 산출물 = 이 spike의 **findings**(스펙 doc §5 결과표 채우기, T3).
- **이미지 입력(첫 관문)**: fal Kontext/img2img는 `image_url` 필요. 로컬 sprite bytes → `fal_client.upload_async(bytes, "image/png")` → CDN URL. 실패 시 fallback = `fal_bg`가 쓰는 **data_uri**(`"data:image/png;base64,"+b64`). **T1에서 이 경로를 먼저 확정**(안 되면 Kontext 호출 자체가 불가).
- **배경 오염 방지**: 결과 sprite를 **`remove_background`로 다시 태워** 투명 배경 통일 → 일관성 판정이 "캐릭터 자체"만 보게(모델이 배경 새로 그려도 오판 X). **raw + rembg 둘 다 저장**(raw=배경 거동 관찰용, clean=판정용).
- **실패 로깅**: 모든 fal 호출을 try/except로 감싸 `[크리처][접근][파라미터] ok/FAIL latency=Xs -> 파일` 콘솔 출력. 예상 밖 응답 형태는 키를 찍는다. 조용히 넘어가지 말 것.
- **자기설명적 파일명**: `spike_out/<creature>/<creature>_<approach>_<param>.png`(예: `milk_idle.png`, `milk_kontext_walk_seed1.png`, `milk_kontext_walk_seed1_raw.png`, `milk_kontext_facing.png`, `milk_img2img_str0.5.png`). 크리처별 한 폴더에 idle과 나란히.
- **비용 상한(폭주 방지)**: 예상 = idle(gen+rembg) + Kontext 포즈(3 gen+3 rembg) + Kontext facing(1+1) + img2img(3+3) = **크리처당 16 fal 호출 × 3 = 48**. gen ~24회(flux/dev/Kontext, ~$0.025~0.05/장 → ~$0.6~1.2), rembg ~24회(imageutils, ~$0.001~0.005 → ~$0.1). **총 <~$1.5, ~5~10분.** 스크립트에 `CALL_BUDGET=60` 하드 가드(초과 시 abort) + 실행 카운트 로깅.
- 3형태 필수: **우유팩·가위·화분**(딱딱/중간/부드러움 스펙트럼). Kontext seed 3개(포즈마다 별 생성 → seed-일관성 관건).
- 커밋(findings)은 **명시적 staging**(spec doc만). `git add -A` 금지. 현재 브랜치 `feat/multipose-spike`. mobile dev 파일(터널·coverage·spec)은 미커밋 유지. `spike_multipose.py`/`spike_out/`도 스테이징 금지.

## File Structure

- 신규(미커밋): `apps/backend/spike_multipose.py`(스크립트), `apps/backend/spike_out/`(출력 이미지).
- 수정(커밋): `docs/superpowers/specs/2026-07-01-multipose-consistency-spike-design.md`(§5 결과표 채움, T3).
- 재사용(무변경): `app/integrations/fal_gen.py`(generate), `app/integrations/fal_bg.py`(remove_background), `app/services/object_isolate.py`(keep_largest_in_sprite).

---

### Task 1: fal 이미지-입력 게이트웨이 (첫 관문) ⭐

full 루프 전에 **이미지-입력 경로가 실제로 도나** 한 크리처로 확인. upload → Kontext → 이미지 반환 → 저장까지 end-to-end. 안 되면 여기서 멈추고 보고(원인: upload API·Kontext endpoint·파라미터).

**Files:** Create: `apps/backend/spike_multipose.py`(부분 — 게이트웨이만)

**Interfaces:**
- Produces: `async def upload_image(png: bytes) -> str`(fal CDN url, 실패 시 data_uri), `async def call_kontext(image_url: str, prompt: str, *, seed: int) -> bytes`, `async def download(url: str) -> bytes`.

- [ ] **Step 1: 스크립트 골격 + upload/kontext/download 헬퍼 작성**

`apps/backend/spike_multipose.py` (게이트웨이 부분):
```python
"""멀티포즈 C 일관성 spike (버려질 실험, 미커밋). cd apps/backend && python spike_multipose.py
FAL_KEY(.env) 필요. 결과 → spike_out/. 사람이 육안 판정."""
import asyncio
import base64
import time
from pathlib import Path

import httpx

from app.core.config import settings  # noqa: F401  .env(FAL_KEY) 로드 side-effect
from app.integrations.fal_gen import generate
from app.integrations.fal_bg import remove_background
from app.services.object_isolate import keep_largest_in_sprite

OUT = Path(__file__).parent / "spike_out"
KONTEXT_MODEL = "fal-ai/flux-kontext/dev"
IMG2IMG_MODEL = "fal-ai/flux/dev/image-to-image"

CALL_BUDGET = 60
_calls = 0


def _tick(label: str) -> None:
    global _calls
    _calls += 1
    if _calls > CALL_BUDGET:
        raise SystemExit(f"CALL_BUDGET({CALL_BUDGET}) 초과 — abort ({label})")


async def download(url: str) -> bytes:
    async with httpx.AsyncClient(timeout=120) as c:
        r = await c.get(url)
        r.raise_for_status()
        return r.content


async def upload_image(png: bytes) -> str:
    """로컬 PNG bytes → fal image_url. upload_async 우선, 실패 시 data_uri(fal_bg 방식)."""
    import fal_client
    try:
        return await fal_client.upload_async(png, "image/png")
    except Exception as e:  # noqa: BLE001
        print(f"  [upload] upload_async 실패({e!r}) → data_uri 폴백")
        return "data:image/png;base64," + base64.standard_b64encode(png).decode()


async def call_kontext(image_url: str, prompt: str, *, seed: int) -> bytes:
    import fal_client
    _tick(f"kontext seed={seed}")
    handler = await fal_client.submit_async(KONTEXT_MODEL, arguments={
        "image_url": image_url, "prompt": prompt,
        "num_inference_steps": 28, "guidance_scale": 2.5, "seed": seed,
    })
    result = await handler.get()
    return await download(result["images"][0]["url"])
```

- [ ] **Step 2: 게이트웨이 main (한 크리처로 end-to-end)**

같은 파일 하단에 임시 게이트웨이 실행 추가:
```python
async def _gateway() -> None:
    OUT.mkdir(exist_ok=True)
    print("[gateway] idle 생성(우유팩)...")
    raw = await generate("milk_carton", "a paper carton of milk",
                         model="flux", tmpl="themed", guidance=3.5)
    idle = keep_largest_in_sprite(await remove_background(raw))
    (OUT / "gateway_idle.png").write_bytes(idle)
    print("[gateway] upload...")
    url = await upload_image(idle)
    print(f"[gateway] image_url = {url[:60]}...")
    print("[gateway] Kontext walk...")
    t = time.time()
    walk = await call_kontext(
        url, "Keep this creature identical — same body shape, colors, face, "
        "and style. Change only the pose to a clear walking pose, mid-stride, "
        "legs apart. Plain background.", seed=1)
    (OUT / "gateway_kontext_walk.png").write_bytes(walk)
    print(f"[gateway] OK — walk 저장 (latency {time.time()-t:.1f}s)")


if __name__ == "__main__":
    asyncio.run(_gateway())
```

- [ ] **Step 3: 게이트웨이 실행 — 이미지-입력 경로 검증**

Run: `cd apps/backend && python spike_multipose.py`
Expected: 에러 없이 `spike_out/gateway_idle.png` + `gateway_kontext_walk.png` 생성. `image_url` 출력됨. **walk 이미지가 나오면 = 이미지-입력 경로 성사(첫 관문 통과).** upload 실패 시 data_uri 폴백 로그 후에도 walk이 나오는지 확인.
⚠️ Kontext endpoint 404/파라미터 400/응답 형태 이상이면 여기서 STOP·보고(원인 특정). **커밋하지 않음**(미커밋 스크립트).

---

### Task 2: full spike 스크립트 (3크리처 × 3접근)

게이트웨이가 통과하면, 전체 루프로 확장. 3크리처 × {Kontext 포즈 seed3 / Kontext facing / img2img str3}, 결과 raw+rembg 저장, 호출별 로깅, 카운트 가드.

**Files:** Modify: `apps/backend/spike_multipose.py`(게이트웨이 → full)

**Interfaces:**
- Consumes: T1의 `upload_image`/`call_kontext`/`download`/`_tick`.
- Produces: `async def call_img2img(image_url, prompt, *, strength, seed) -> bytes`, `async def save_variant(creature, name, raw_bytes)`(raw + rembg 저장), `async def run_creature(creature, key, desc)`.

- [ ] **Step 1: img2img 헬퍼 + 결과저장(raw+rembg) 추가**

`spike_multipose.py`에 추가:
```python
CREATURES = [
    ("milk", "milk_carton", "a paper carton of milk"),
    ("scissors", "scissors", "a pair of metal scissors"),
    ("flowerpot", "flowerpot", "a ceramic flowerpot with a small plant"),
]
WALK_INSTR = ("Keep this creature identical — same body shape, colors, face, and "
              "style. Change only the pose to a clear walking pose, mid-stride, "
              "legs apart. Plain background.")
FACING_INSTR = ("Keep this creature identical — same body, colors, face, and style. "
                "Show it from a side / three-quarter view. Plain background.")
IMG2IMG_WALK = "the same cute creature walking, mid-stride, side view, plain background"
STRENGTHS = [0.3, 0.5, 0.7]
SEEDS = [1, 2, 3]


async def call_img2img(image_url: str, prompt: str, *, strength: float, seed: int) -> bytes:
    import fal_client
    _tick(f"img2img str={strength}")
    handler = await fal_client.submit_async(IMG2IMG_MODEL, arguments={
        "image_url": image_url, "prompt": prompt, "strength": strength,
        "num_inference_steps": 28, "guidance_scale": 3.5, "seed": seed,
    })
    result = await handler.get()
    return await download(result["images"][0]["url"])


async def save_variant(creature: str, name: str, raw_bytes: bytes) -> None:
    """raw(배경 거동) + rembg(캐릭터 판정용) 둘 다 저장."""
    d = OUT / creature
    d.mkdir(parents=True, exist_ok=True)
    (d / f"{creature}_{name}_raw.png").write_bytes(raw_bytes)
    try:
        clean = keep_largest_in_sprite(await remove_background(raw_bytes))
        (d / f"{creature}_{name}.png").write_bytes(clean)
    except Exception as e:  # noqa: BLE001
        print(f"    [{creature}][{name}] rembg 실패({e!r}) — raw만 저장")
```

- [ ] **Step 2: run_creature(크리처 1개 전체) + 로깅**

```python
async def run_creature(creature: str, key: str, desc: str) -> None:
    print(f"\n=== {creature} ===")
    raw = await generate(key, desc, model="flux", tmpl="themed", guidance=3.5)
    idle = keep_largest_in_sprite(await remove_background(raw))
    (OUT / creature).mkdir(parents=True, exist_ok=True)
    (OUT / creature / f"{creature}_idle.png").write_bytes(idle)
    url = await upload_image(idle)
    print(f"  idle ok, image_url={url[:48]}...")

    async def _do(name: str, coro):
        t = time.time()
        try:
            out = await coro
            await save_variant(creature, name, out)
            print(f"  [{creature}][{name}] ok  {time.time()-t:.1f}s")
        except Exception as e:  # noqa: BLE001
            print(f"  [{creature}][{name}] FAIL  {e!r}")

    for s in SEEDS:
        await _do(f"kontext_walk_seed{s}", call_kontext(url, WALK_INSTR, seed=s))
    await _do("kontext_facing", call_kontext(url, FACING_INSTR, seed=1))
    for st in STRENGTHS:
        await _do(f"img2img_str{st}", call_img2img(url, IMG2IMG_WALK, strength=st, seed=1))
```

- [ ] **Step 3: main 교체 (게이트웨이 → 전체)**

`_gateway`/`if __name__` 블록을 교체:
```python
async def main() -> None:
    OUT.mkdir(exist_ok=True)
    for creature, key, desc in CREATURES:
        await run_creature(creature, key, desc)
    print(f"\n완료. fal 호출 {_calls}회. 결과: {OUT}/ (크리처별 폴더, idle과 나란히)")


if __name__ == "__main__":
    asyncio.run(main())
```

- [ ] **Step 4: 전체 실행**

Run: `cd apps/backend && python spike_multipose.py`
Expected: 3크리처 폴더에 idle + kontext_walk_seed{1,2,3}(+_raw) + kontext_facing(+_raw) + img2img_str{0.3,0.5,0.7}(+_raw) 저장. 콘솔에 호출별 ok/FAIL·latency + 총 호출 수(≤60). FAIL 있으면 그 접근/크리처만 비고. **커밋하지 않음.**

---

### Task 3: 육안 판정 + findings 기록 (커밋 산출물)

`spike_out/`를 크리처별로 idle과 나란히 보고, 스펙 doc §5 결과표를 채운다. 이게 go/no-go 판정.

**Files:** Modify: `docs/superpowers/specs/2026-07-01-multipose-consistency-spike-design.md`

- [ ] **Step 1: 결과 관찰**

각 크리처 폴더에서 `<creature>_idle.png`(원본) vs 각 결과(`_kontext_walk_seed*`, `_kontext_facing`, `_img2img_str*`)를 나란히 육안 비교. clean(rembg) 버전으로 **캐릭터 일관성**을, raw로 **배경 거동**을 본다.

- [ ] **Step 2: §5 결과표 + verdict 채우기**

스펙 doc §5 표의 각 셀에 **①일관성(같은 크리처로 알아볼 만한가·seed 3개 일관?) ②포즈/시점 변화(걷기/측면 됐나)**를 기록(예: `①상 ②상` / `①중 ②하(포즈 안 변함)`). ③지연/비용은 콘솔 로그에서 집계. 표 아래에 **verdict** 단락 추가:
  - Kontext가 3형태(딱딱/중간/부드러움) 모두에서 일관+포즈변화 되나 → **C 가능**.
  - facing도 되나 → field-B flip 한계도 이 경로로 풀림.
  - 형태별로 갈리면(예: 화분만 안 됨) → C 설계에 형태 분기 필요.
  - img2img가 Kontext보다 나은/못한 지점.
  - **최종: C 진행 가능 / ControlNet 시도 / C 재고** 중 하나 명시.

- [ ] **Step 3: findings 커밋 (명시적 staging — spec doc만)**

```bash
git add docs/superpowers/specs/2026-07-01-multipose-consistency-spike-design.md
git commit -m "docs(multipose-spike): 일관성 spike 결과 — 3크리처×{Kontext 포즈/facing/img2img} 육안 판정 + C go/no-go verdict"
```
⚠️ `spike_multipose.py`·`spike_out/`는 **스테이징 금지**(미커밋 투척).

---

## Self-Review

**Spec coverage(§별):** §1 목표/판정게이트 → T3 verdict. §2 배경(Kontext 등장) → T1/T2 모델 id. §3 3크리처 → T2 CREATURES. §4 접근·파라미터(Kontext 포즈 seed3·facing·img2img str3) → T2 SEEDS/STRENGTHS/instr. §5 결과표 → T3. §6 형태(스크립트 위치·실행·미커밋·저장) → Global Constraints·T2. §7 리스크(upload·배경) → T1 게이트웨이·Global(rembg 재태움). ✓

**5 refinements 반영:** 1(upload 첫 관문)=T1 게이트웨이+`upload_image`(upload_async→data_uri 폴백). 2(배경 오염)=`save_variant` raw+rembg 둘 다. 3(실패 로깅)=`_do` try/except + 콘솔. 4(자기설명 파일명)=`<creature>_<approach>_<param>.png` 규약. 5(비용 상한)=`CALL_BUDGET=60` 가드 + 예상 48회/<$1.5 명시. ✓

**Placeholder scan:** TBD/TODO 없음. 결과표 셀은 실행 후 채우는 관찰값(T3)이라 의도된 빈칸.

**Type consistency:** `upload_image`/`call_kontext`/`call_img2img`/`download`/`save_variant`/`run_creature`·`_tick`/`CALL_BUDGET`·모델 id 상수 T1/T2 일관. fal_gen.generate·fal_bg.remove_background·keep_largest_in_sprite 실제 시그니처와 일치.
