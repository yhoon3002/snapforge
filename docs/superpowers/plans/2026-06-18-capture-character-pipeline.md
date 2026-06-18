# 촬영물 → 2.5D 캐릭터 카드 파이프라인 (thin-slice) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: superpowers:executing-plans. 빌드 순서 **①(사진 echo)→②(gen swap-in)**. 백엔드 정규화는 순수 TDD; Claude/fal 실호출·이미지 빌보드는 수동(키·실기기). Steps use checkbox (`- [ ]`).

**Goal:** "찍은 게 캐릭터가 돼 싸운다" end-to-end — 촬영→Claude 카드 JSON(합100 정규화)→[②fal 캐릭터화]→컬렉션→전투 빌보드(생성 스프라이트).

**Architecture:** 무상태 FastAPI 엔드포인트가 사진→Claude→정규화→스프라이트(①echo/②gen)→{카드+base64}. 앱은 리포지토리 seam(card_gen_service)으로 받아 OwnedCard(artBytes) 조립→collectionStore→기존 덱/전투. 전투 렌더는 E/F 경로 재사용(`_drawIcon`만 이미지로, onLoad 1회 디코드 캐시). sim·결정성 무관.

**Tech Stack:** FastAPI/anthropic/Pillow/(fal-client), Flutter/http/Flame, pytest·flutter_test.

설계: `docs/superpowers/specs/2026-06-18-capture-character-pipeline-design.md`. 브랜치: `feat/capture-character-pipeline`(현재 main).

---

## File Structure
**백엔드(`apps/backend`):** `app/schemas/card.py`(응답), `app/services/card_normalize.py`(순수 정규화), `app/services/card_pipeline.py`(오케스트레이션 + stub sprite), `app/integrations/claude_card.py`(멀티모달), (②)`app/integrations/fal_gen.py`·`fal_bg.py`, `app/routers/cards.py`(엔드포인트); 수정 `app/api.py`·`app/core/config.py`·`requirements.txt`·`.env.example`; 테스트 `tests/test_card_normalize.py`·`tests/test_cards_endpoint.py`.
**모바일(`apps/mobile`):** `data/card_gen_service.dart`(http seam), `data/collection_store.dart`(ChangeNotifier); 수정 `data/models/game_models.dart`(artBytes), `features/capture/capture_screen.dart`·`card_reveal_screen.dart`, `features/collection/collection_screen.dart`, `features/battle/render/battle_game.dart`·`battle_screen.dart`, `pubspec.yaml`; 테스트 `test/data/card_gen_service_test.dart`·`collection_store_test.dart`.

---

## Task 1: 브랜치
- [ ] **Step 1**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git checkout -b feat/capture-character-pipeline && git branch --show-current
```
Expected: `feat/capture-character-pipeline`

---

# Phase ① — 데이터 흐름 (사진=아트)

## Task 2 (P1): 백엔드 의존성·설정·키

**Files:** Modify `apps/backend/requirements.txt`, `apps/backend/app/core/config.py`, `apps/backend/.env.example`

- [ ] **Step 1: requirements 추가**

`apps/backend/requirements.txt` 끝에:
```
anthropic>=0.40
httpx>=0.27
pillow>=10
pytest>=8
pytest-asyncio>=0.23
```

- [ ] **Step 2: 설정에 키·모델 추가**

`app/core/config.py`의 `Settings`에 필드 추가(`embed_dim` 아래):
```python
    claude_api_key: str = ""
    claude_model: str = "claude-sonnet-4-6"
    fal_key: str = ""
```

- [ ] **Step 3: .env.example 키 이름**

`apps/backend/.env.example` 끝에:
```
CLAUDE_API_KEY=
CLAUDE_MODEL=claude-sonnet-4-6
FAL_KEY=
```

- [ ] **Step 4: 설치 + 확인**

Run: `cd apps/backend && pip install -r requirements.txt && python -c "from app.core.config import settings; print(settings.claude_model)"`
Expected: `claude-sonnet-4-6` (가상환경 활성 상태).

- [ ] **Step 5: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/requirements.txt apps/backend/app/core/config.py apps/backend/.env.example
git commit -m "chore(backend): 카드 생성 의존성(anthropic·httpx·pillow·pytest) + 키 설정"
```

---

## Task 3 (P1): 정규화 — 예산 불변 (순수 TDD)

**Files:** Create `apps/backend/app/services/card_normalize.py`, `apps/backend/tests/test_card_normalize.py`, `apps/backend/tests/__init__.py`

- [ ] **Step 1: 실패 테스트**

Create `apps/backend/tests/__init__.py` (빈 파일). Create `apps/backend/tests/test_card_normalize.py`:
```python
from app.services.card_normalize import normalize_card

def test_sum_forced_to_100():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 999, "health": 1, "speed": 1, "special": 1,
                        "effect": "explode"})
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100

def test_axis_clamped_10_to_70():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 0, "speed": 0, "special": 0,
                        "effect": "none"})
    for k in ("attack", "health", "speed", "special"):
        assert 10 <= c[k] <= 70
    assert c["attack"] + c["health"] + c["speed"] + c["special"] == 100

def test_two_axes_exceed_redistribute():
    # [1000,1000,1,1] → 작은 둘 min(10)로, 큰 둘은 재분배로 내려 합 100·경계 유지
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 1000, "speed": 1, "special": 1,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 100
    for v in vals:
        assert 10 <= v <= 70
    assert c["attack"] == c["health"]  # 대칭 입력 → 대칭 결과(결정적)

def test_min_raised_redistribute():
    # [1000,1000,1000,1] → 4번째 min(10)로 올리고 나머지서 차감, 합 100
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 1000, "health": 1000, "speed": 1000, "special": 1,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 100
    assert c["special"] == 10  # min으로 올라감
    for v in vals:
        assert 10 <= v <= 70

def test_rounding_residual_exact_100():
    # 소수부 발생 입력 → 정수 잔차 보정으로 합 정확히 100
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 7, "health": 11, "speed": 13, "special": 17,
                        "effect": "none"})
    vals = [c["attack"], c["health"], c["speed"], c["special"]]
    assert sum(vals) == 100
    for v in vals:
        assert 10 <= v <= 70

def test_converges_and_valid_for_skewed_inputs():
    # 다양한 치우친 입력 → 항상 합 100·경계·무한루프 없음(수렴)
    cases = [[100, 0, 0, 0], [1, 2, 3, 4], [50, 50, 50, 50],
             [999, 999, 999, 999], [0, 0, 1, 99], [3, 3, 3, 91]]
    for raw in cases:
        c = normalize_card({"name": "x", "element": "metal", "effect": "none",
                            "attack": raw[0], "health": raw[1],
                            "speed": raw[2], "special": raw[3]})
        vals = [c["attack"], c["health"], c["speed"], c["special"]]
        assert sum(vals) == 100, raw
        for v in vals:
            assert 10 <= v <= 70, raw

def test_all_zero_defaults_even():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 0, "health": 0, "speed": 0, "special": 0,
                        "effect": "none"})
    assert [c["attack"], c["health"], c["speed"], c["special"]] == [25, 25, 25, 25]

def test_effect_out_of_pool_defaults_none():
    c = normalize_card({"name": "x", "element": "metal",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "effect": "teleport"})
    assert c["effect"] == "none"

def test_rarity_from_effect_tier():
    base = {"name": "x", "element": "metal",
            "attack": 25, "health": 25, "speed": 25, "special": 25}
    assert normalize_card({**base, "effect": "none"})["rarity"] == "common"
    assert normalize_card({**base, "effect": "shield"})["rarity"] == "rare"
    assert normalize_card({**base, "effect": "healAura"})["rarity"] == "rare"
    assert normalize_card({**base, "effect": "explode"})["rarity"] == "epic"

def test_invalid_element_defaults_metal():
    c = normalize_card({"name": "x", "element": "plasma",
                        "attack": 25, "health": 25, "speed": 25, "special": 25,
                        "effect": "none"})
    assert c["element"] == "metal"
```

- [ ] **Step 2: 실패 확인**

Run: `cd apps/backend && pytest tests/test_card_normalize.py -q`
Expected: FAIL (module `card_normalize` 없음).

- [ ] **Step 3: 구현**

Create `apps/backend/app/services/card_normalize.py`:
```python
"""Claude 드래프트 카드 → 검증/정규화(예산 불변). 순수·결정적."""

_ELEMENTS = {"metal", "organic", "liquid", "electronic", "mineral"}
_EFFECTS = {"explode", "healAura", "shield", "none"}
_MIN_AXIS = 10
_MAX_AXIS = 70
_TOTAL = 100
_EFFECT_RARITY = {"none": "common", "shield": "rare",
                  "healAura": "rare", "explode": "epic"}


def _axes_to_100(raw: list[float]) -> list[int]:
    """4축 → 합=_TOTAL·각 [_MIN_AXIS,_MAX_AXIS] 정수. 제약 반올림(재분배+잔차, 결정적, 수렴 보장).
    feasible: _MIN_AXIS*4(40) <= _TOTAL(100) <= _MAX_AXIS*4(280) → 해 항상 존재."""
    vals = [max(0.0, float(v)) for v in raw]
    total = sum(vals)
    if total <= 0:
        return [_TOTAL // 4] * 4  # 전부 0 → 균등(25)
    # 1) 합 _TOTAL 비례
    f = [v * _TOTAL / total for v in vals]
    # 2) [min,max] 클램프 후 남는/모자란 양을 *여유 있는 축*에 재분배(합 _TOTAL 유지, 반복 수렴)
    f = [min(max(x, _MIN_AXIS), _MAX_AXIS) for x in f]
    for _ in range(64):  # 4축이라 수 회 내 수렴; guard
        resid = _TOTAL - sum(f)
        if abs(resid) < 1e-9:
            break
        room = [i for i in range(4)
                if (resid > 0 and f[i] < _MAX_AXIS)
                or (resid < 0 and f[i] > _MIN_AXIS)]
        if not room:
            break
        share = resid / len(room)
        for i in room:
            f[i] = min(max(f[i] + share, _MIN_AXIS), _MAX_AXIS)
    # 3) 정수화: floor 후 ±1 잔차를 *소수부 큰 축*부터(경계 존중) 배분 → 합 정확히 _TOTAL
    out = [min(max(int(x), _MIN_AXIS), _MAX_AXIS) for x in f]
    order = sorted(range(4), key=lambda i: f[i] - int(f[i]), reverse=True)
    k = 0
    while sum(out) != _TOTAL and k < 1000:
        i = order[k % 4]
        if sum(out) < _TOTAL and out[i] < _MAX_AXIS:
            out[i] += 1
        elif sum(out) > _TOTAL and out[i] > _MIN_AXIS:
            out[i] -= 1
        k += 1
    return out


def normalize_card(draft: dict) -> dict:
    a, h, s, sp = _axes_to_100([
        draft.get("attack", 0), draft.get("health", 0),
        draft.get("speed", 0), draft.get("special", 0)
    ])
    element = draft.get("element")
    if element not in _ELEMENTS:
        element = "metal"
    effect = draft.get("effect")
    if effect not in _EFFECTS:
        effect = "none"
    name = str(draft.get("name") or "수수께끼 물체")[:40]
    return {
        "name": name, "element": element,
        "attack": a, "health": h, "speed": s, "special": sp,
        "effect": effect, "rarity": _EFFECT_RARITY[effect],
    }
```

- [ ] **Step 4: 통과**

Run: `cd apps/backend && pytest tests/test_card_normalize.py -q`
Expected: 10 passed.

- [ ] **Step 5: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/services/card_normalize.py apps/backend/tests/test_card_normalize.py apps/backend/tests/__init__.py
git commit -m "feat(backend): 카드 정규화(예산 불변·합100·축클램프·효과풀·rarity티어) + 테스트"
```

---

## Task 4 (P1): Claude 통합 + 파이프라인 + stub 스프라이트

**Files:** Create `apps/backend/app/integrations/claude_card.py`, `apps/backend/app/services/card_pipeline.py`

- [ ] **Step 1a: parse_draft 견고화(펜스 제거·실패 시 fallback) — 순수 TDD**

Create `apps/backend/tests/test_parse_draft.py`:
```python
from app.integrations.claude_card import parse_draft, FALLBACK_DRAFT

def test_plain_json():
    d = parse_draft('{"name":"머그","element":"mineral","attack":40,'
                    '"health":30,"speed":20,"special":10,"effect":"shield"}')
    assert d["name"] == "머그" and d["effect"] == "shield"

def test_code_fence_stripped():
    d = parse_draft('```json\n{"name":"펜스","element":"metal","attack":25,'
                    '"health":25,"speed":25,"special":25,"effect":"none"}\n```')
    assert d["name"] == "펜스"

def test_garbage_falls_back():
    assert parse_draft("죄송하지만 JSON이 아닙니다") == FALLBACK_DRAFT

def test_empty_falls_back():
    assert parse_draft("") == FALLBACK_DRAFT
```
Run: `cd apps/backend && pytest tests/test_parse_draft.py -q` → FAIL(미정의).

- [ ] **Step 1: Claude 멀티모달 통합 (parse_draft + fallback)**

Create `apps/backend/app/integrations/claude_card.py`:
```python
"""사진 → Claude 멀티모달 → 드래프트 카드 dict(정규화 전)."""
import base64
import json

from anthropic import AsyncAnthropic

from app.core.config import settings

_PROMPT = (
    "이 사진 속 물체를 1:1 카드 배틀러의 카드로 변환해라. "
    "반드시 JSON만 출력(설명 금지). 스키마:\n"
    '{"name": "한국어 카드 이름", '
    '"element": "metal|organic|liquid|electronic|mineral", '
    '"attack": int, "health": int, "speed": int, "special": int, '
    '"effect": "explode|healAura|shield|none"}\n'
    "스탯 4축은 합 100 근처로(서버가 재정규화). 물체의 의미에 맞는 원소·효과. "
    "effect는 반드시 네 값 중 하나."
)


async def draft_card_from_photo(photo_bytes: bytes, media_type: str = "image/jpeg") -> dict:
    client = AsyncAnthropic(api_key=settings.claude_api_key)
    b64 = base64.standard_b64encode(photo_bytes).decode()
    msg = await client.messages.create(
        model=settings.claude_model,
        max_tokens=400,
        messages=[{
            "role": "user",
            "content": [
                {"type": "image",
                 "source": {"type": "base64", "media_type": media_type, "data": b64}},
                {"type": "text", "text": _PROMPT},
            ],
        }],
    )
    text = "".join(b.text for b in msg.content if b.type == "text")
    return parse_draft(text)


# 파싱 실패 시 안전 기본 카드(정규화가 유효 카드로 만듦).
FALLBACK_DRAFT = {
    "name": "수수께끼 물체", "element": "metal",
    "attack": 25, "health": 25, "speed": 25, "special": 25, "effect": "none",
}


def parse_draft(text: str) -> dict:
    """LLM 텍스트 → dict. ```json 펜스 제거, 실패 시 FALLBACK_DRAFT(딕 사본)."""
    t = (text or "").strip()
    if t.startswith("```"):
        # ```json\n...\n``` → 가운데
        t = t.strip("`")
        if "\n" in t:
            t = t.split("\n", 1)[1]
        t = t.rsplit("```", 1)[0].strip()
    try:
        d = json.loads(t)
        return d if isinstance(d, dict) else dict(FALLBACK_DRAFT)
    except (json.JSONDecodeError, ValueError):
        return dict(FALLBACK_DRAFT)
```

- [ ] **Step 2: 파이프라인 + stub 스프라이트(① echo)**

Create `apps/backend/app/services/card_pipeline.py`:
```python
"""촬영→카드 오케스트레이션. ①: 스프라이트=입력 사진 다운스케일 echo. ②: fal로 swap."""
import base64
import io

from PIL import Image

from app.integrations.claude_card import draft_card_from_photo
from app.services.card_normalize import normalize_card


def _stub_sprite_base64(photo_bytes: bytes) -> str:
    """① 단계: 입력 사진을 512px PNG로 다운스케일해 base64. (②에서 fal 생성물로 교체)"""
    img = Image.open(io.BytesIO(photo_bytes)).convert("RGBA")
    img.thumbnail((512, 512))
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return base64.standard_b64encode(buf.getvalue()).decode()


async def generate_card(photo_bytes: bytes, media_type: str) -> dict:
    draft = await draft_card_from_photo(photo_bytes, media_type)
    card = normalize_card(draft)
    card["spriteBase64"] = _stub_sprite_base64(photo_bytes)  # ②: await characterize(...)
    return card
```

- [ ] **Step 3: 분석(임포트 정상)**

Run: `cd apps/backend && python -c "import app.services.card_pipeline; import app.integrations.claude_card; print('ok')"`
Expected: `ok`.

- [ ] **Step 4: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/integrations/claude_card.py apps/backend/app/services/card_pipeline.py
git commit -m "feat(backend): Claude 멀티모달 카드 통합 + 파이프라인(① stub 스프라이트=사진 echo)"
```

---

## Task 5 (P1): 엔드포인트 + 스키마 + 라우터 (mock 통합 테스트)

**Files:** Create `apps/backend/app/schemas/card.py`, `apps/backend/app/routers/cards.py`, `apps/backend/tests/test_cards_endpoint.py`. Modify `apps/backend/app/api.py`

- [ ] **Step 1: 스키마**

Create `apps/backend/app/schemas/card.py`:
```python
from pydantic import BaseModel


class GeneratedCardResponse(BaseModel):
    name: str
    element: str
    attack: int
    health: int
    speed: int
    special: int
    effect: str
    rarity: str
    spriteBase64: str
```

- [ ] **Step 2: 라우터**

Create `apps/backend/app/routers/cards.py`:
```python
from fastapi import APIRouter, File, HTTPException, UploadFile

from app.schemas.card import GeneratedCardResponse
from app.services.card_pipeline import generate_card

router = APIRouter()


@router.post("/generate-from-photo", response_model=GeneratedCardResponse)
async def generate_from_photo(photo: UploadFile = File(...)) -> GeneratedCardResponse:
    photo_bytes = await photo.read()
    if not photo_bytes:
        raise HTTPException(status_code=400, detail="빈 이미지")
    try:
        card = await generate_card(photo_bytes, photo.content_type or "image/jpeg")
    except Exception as e:  # Claude/fal/파싱 실패
        raise HTTPException(status_code=502, detail=f"카드 생성 실패: {e}") from e
    return GeneratedCardResponse(**card)
```

- [ ] **Step 3: api.py에 등록**

`apps/backend/app/api.py`에 추가:
```python
from app.routers.cards import router as cards_router
api_router.include_router(cards_router, prefix="/cards", tags=["cards"])
```

- [ ] **Step 4: 엔드포인트 테스트(파이프라인 monkeypatch)**

Create `apps/backend/tests/test_cards_endpoint.py`:
```python
import pytest
from fastapi.testclient import TestClient

from app.main import app
import app.routers.cards as cards_mod


@pytest.fixture
def client(monkeypatch):
    async def fake_generate(photo_bytes, media_type):
        return {"name": "테스트", "element": "metal",
                "attack": 25, "health": 25, "speed": 25, "special": 25,
                "effect": "none", "rarity": "common", "spriteBase64": "QQ=="}
    monkeypatch.setattr(cards_mod, "generate_card", fake_generate)
    return TestClient(app)


def test_generate_endpoint_returns_card(client):
    resp = client.post("/api/v1/cards/generate-from-photo",
                       files={"photo": ("p.jpg", b"\xff\xd8fakejpeg", "image/jpeg")})
    assert resp.status_code == 200
    body = resp.json()
    assert body["attack"] + body["health"] + body["speed"] + body["special"] == 100
    assert body["spriteBase64"]


def test_empty_photo_400(client):
    resp = client.post("/api/v1/cards/generate-from-photo",
                       files={"photo": ("p.jpg", b"", "image/jpeg")})
    assert resp.status_code == 400
```
(TestClient는 `httpx` 기반 — Task 2에서 설치됨. `app.main:app`의 lifespan은 DEBUG면 init_db 시도하나 테스트 DB 없으면 실패할 수 있음 → 테스트 실행 시 `DEBUG=false` 환경변수로 비활성: `DEBUG=false pytest`.)

- [ ] **Step 5: 통과**

Run: `cd apps/backend && DEBUG=false pytest tests/ -q`
Expected: normalize 6 + endpoint 2 = 8 passed.

- [ ] **Step 6: 수동 스모크(키 있으면, 선택)** — 백엔드 기동(`DEBUG=false python -m uvicorn app.main:app`) 후 실제 사진으로 `curl -F photo=@obj.jpg localhost:8000/api/v1/cards/generate-from-photo` → 카드 JSON+base64. (CLAUDE_API_KEY 필요. 없으면 건너뛰고 P2로.)

- [ ] **Step 7: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/schemas/card.py apps/backend/app/routers/cards.py apps/backend/app/api.py apps/backend/tests/test_cards_endpoint.py
git commit -m "feat(backend): POST /cards/generate-from-photo 엔드포인트 + 통합 테스트"
```

---

## Task 6 (P2): 모바일 의존성·OwnedCard.artBytes·컬렉션 스토어

**Files:** Modify `apps/mobile/pubspec.yaml`, `apps/mobile/lib/data/models/game_models.dart`. Create `apps/mobile/lib/data/collection_store.dart`, `apps/mobile/test/data/collection_store_test.dart`

- [ ] **Step 1: pubspec http**

`apps/mobile/pubspec.yaml`의 `dependencies:`에 추가(`flame:` 아래):
```yaml
  http: ^1.2.2
```
Run: `cd apps/mobile && flutter pub get`

- [ ] **Step 2: OwnedCard.artBytes**

`game_models.dart` `OwnedCard`에 `import 'dart:typed_data';`(파일 상단, `package:flutter/material.dart` 다음) 추가. 필드 `final EffectId effect;` 아래에:
```dart
  final Uint8List? artBytes; // 생성 스프라이트(null→icon 폴백)
```
생성자에 `this.artBytes,`(optional, `this.effect = EffectId.none,` 아래) 추가.

- [ ] **Step 3: 컬렉션 스토어 실패 테스트**

Create `apps/mobile/test/data/collection_store_test.dart`:
```dart
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/collection_store.dart';
import 'package:snapforge/data/mock/mock_data.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  test('mockCollection 시드 + add로 앞에 추가 + notify', () {
    final s = CollectionStore();
    expect(s.cards.length, mockCollection.length);
    var notified = false;
    s.addListener(() => notified = true);
    s.add(const OwnedCard(
      id: 'gen-1', name: '생성', element: CardElement.metal,
      rarity: CardRarity.common, icon: Icons.star, level: 1,
      attack: 25, health: 25, speed: 25, special: 25,
      effectName: '없음', effectDesc: '', effect: EffectId.none,
    ));
    expect(s.cards.length, mockCollection.length + 1);
    expect(s.cards.first.id, 'gen-1'); // 최신이 앞
    expect(notified, isTrue);
  });
}
```
(`Icons` import: 테스트 상단에 `import 'package:flutter/material.dart';` 추가.)

- [ ] **Step 4: 실패 확인** — `cd apps/mobile && flutter test test/data/collection_store_test.dart` → FAIL(collection_store 없음).

- [ ] **Step 5: 구현**

Create `apps/mobile/lib/data/collection_store.dart`:
```dart
import 'package:flutter/foundation.dart';

import 'mock/mock_data.dart';
import 'models/game_models.dart';

/// 컬렉션(소유 카드) 인메모리 스토어. mock 시드 + 생성 카드 add.
/// deckStore 패턴 동형. (영속성·dedup 없음 — thin-slice.)
class CollectionStore extends ChangeNotifier {
  final List<OwnedCard> _cards = List.of(mockCollection);

  List<OwnedCard> get cards => List.unmodifiable(_cards);

  void add(OwnedCard card) {
    _cards.insert(0, card); // 최신이 앞
    notifyListeners();
  }
}

final collectionStore = CollectionStore();
```

- [ ] **Step 6: 통과** — `cd apps/mobile && flutter test test/data/collection_store_test.dart` → PASS.

- [ ] **Step 7: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile
git add pubspec.yaml pubspec.lock lib/data/models/game_models.dart lib/data/collection_store.dart test/data/collection_store_test.dart
git commit -m "feat(mobile): http 의존성 + OwnedCard.artBytes + collectionStore(mock 시드+add)"
```

---

## Task 7 (P2): card_gen_service (http seam) + 파싱 테스트

**Files:** Create `apps/mobile/lib/data/card_gen_service.dart`, `apps/mobile/test/data/card_gen_service_test.dart`

- [ ] **Step 1: 파싱 실패 테스트(순수 매핑)**

Create `apps/mobile/test/data/card_gen_service_test.dart`:
```dart
import 'dart:convert';
import 'package:flutter_test/flutter_test.dart';
import 'package:snapforge/data/card_gen_service.dart';
import 'package:snapforge/data/models/game_models.dart';

void main() {
  test('응답 JSON → OwnedCard 매핑(원소·효과·rarity·artBytes 디코드)', () {
    final json = jsonDecode('''
      {"name":"머그컵 골렘","element":"mineral",
       "attack":40,"health":30,"speed":20,"special":10,
       "effect":"shield","rarity":"rare","spriteBase64":"aGVsbG8="}''')
        as Map<String, dynamic>;
    final c = ownedCardFromResponse(json, id: 'gen-7');
    expect(c.id, 'gen-7');
    expect(c.name, '머그컵 골렘');
    expect(c.element, CardElement.mineral);
    expect(c.effect, EffectId.shield);
    expect(c.rarity, CardRarity.rare);
    expect(c.deckCost, 2); // rare→2
    expect(c.attack, 40);
    expect(c.artBytes, isNotNull);
    expect(utf8.decode(c.artBytes!), 'hello'); // base64 디코드
  });
}
```

- [ ] **Step 2: 실패 확인** — `cd apps/mobile && flutter test test/data/card_gen_service_test.dart` → FAIL.

- [ ] **Step 3: 구현**

Create `apps/mobile/lib/data/card_gen_service.dart`:
```dart
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;

import 'models/game_models.dart';

/// 백엔드 베이스 URL. 시뮬레이터=localhost, 실기기=맥 LAN IP로 교체.
const String kBackendBaseUrl = 'http://localhost:8000';

const _elementByName = {
  'metal': CardElement.metal, 'organic': CardElement.organic,
  'liquid': CardElement.liquid, 'electronic': CardElement.electronic,
  'mineral': CardElement.mineral,
};
const _effectByName = {
  'explode': EffectId.explode, 'healAura': EffectId.healAura,
  'shield': EffectId.shield, 'none': EffectId.none,
};
const _rarityByName = {
  'common': CardRarity.common, 'rare': CardRarity.rare,
  'epic': CardRarity.epic, 'legendary': CardRarity.legendary,
};
const _effectLabel = {
  EffectId.explode: ('폭발', '파괴 시 주변 적에게 폭발 피해'),
  EffectId.healAura: ('회복 오라', '주변 아군 지속 회복'),
  EffectId.shield: ('보호막', '배치 시 주변 아군에 흡수 실드'),
  EffectId.none: ('없음', '특수 효과 없음'),
};

/// 순수: 응답 JSON → OwnedCard. (테스트용으로 분리)
OwnedCard ownedCardFromResponse(Map<String, dynamic> j, {required String id}) {
  final effect = _effectByName[j['effect']] ?? EffectId.none;
  final label = _effectLabel[effect]!;
  return OwnedCard(
    id: id,
    name: j['name'] as String? ?? '수수께끼 물체',
    element: _elementByName[j['element']] ?? CardElement.metal,
    rarity: _rarityByName[j['rarity']] ?? CardRarity.common,
    icon: Icons.auto_awesome, // artBytes 있으면 미사용(폴백용)
    level: 1,
    attack: j['attack'] as int,
    health: j['health'] as int,
    speed: j['speed'] as int,
    special: j['special'] as int,
    effectName: label.$1,
    effectDesc: label.$2,
    effect: effect,
    artBytes: base64Decode(j['spriteBase64'] as String),
  );
}

/// 사진 bytes → 백엔드 → OwnedCard. 블로킹(긴 타임아웃).
Future<OwnedCard> generateCardFromPhoto(Uint8List photoBytes,
    {String filename = 'photo.jpg'}) async {
  final uri = Uri.parse('$kBackendBaseUrl/api/v1/cards/generate-from-photo');
  final req = http.MultipartRequest('POST', uri)
    ..files.add(http.MultipartFile.fromBytes('photo', photoBytes,
        filename: filename));
  final streamed = await req.send().timeout(const Duration(seconds: 90));
  final resp = await http.Response.fromStream(streamed);
  if (resp.statusCode != 200) {
    throw Exception('카드 생성 실패(${resp.statusCode}): ${resp.body}');
  }
  final j = jsonDecode(resp.body) as Map<String, dynamic>;
  final id = 'gen-${DateTime.now().microsecondsSinceEpoch}';
  return ownedCardFromResponse(j, id: id);
}
```

- [ ] **Step 4: 통과 + 분석** — `cd apps/mobile && flutter test test/data/card_gen_service_test.dart && flutter analyze lib/data` → PASS, No issues.

- [ ] **Step 5: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile
git add lib/data/card_gen_service.dart test/data/card_gen_service_test.dart
git commit -m "feat(mobile): card_gen_service(http seam) + 응답→OwnedCard 매핑 테스트"
```

---

## Task 8 (P2): 촬영 플로우 — 제작 중→리빌(실카드)→수집

**Files:** Modify `apps/mobile/lib/features/capture/capture_screen.dart`, `apps/mobile/lib/features/capture/card_reveal_screen.dart`

- [ ] **Step 1: 리빌 화면이 OwnedCard 표시 + "수집"**

`card_reveal_screen.dart`를 OwnedCard 기반으로 조정: 생성자에 `final OwnedCard? generated;`(있으면 생성 모드) 추가하거나, 간단히 새 표시 경로를 둔다. **최소 변경:** 기존 `RevealedCard card` 표시는 유지하되, (a) 아트는 `generated?.artBytes != null ? Image.memory(generated!.artBytes!) : (imagePath != null ? Image.file(...) : 아이콘)`, (b) `generated != null`이면 하단에 "수집" 버튼 → `collectionStore.add(generated!)` 후 `Navigator.pop`. 상단 import에 `import 'dart:typed_data';`·`import '../../data/collection_store.dart';`·`import '../../data/models/game_models.dart';` 추가. 표시용 `RevealedCard`는 generated에서 파생하는 헬퍼로 구성(이름/스탯/원소/효과라벨).
구체: 생성자 시그니처를
```dart
  const CardRevealScreen({super.key, required this.card, this.imagePath, this.generated});
  final RevealedCard card;
  final String? imagePath;
  final OwnedCard? generated;
```
아트 위젯(기존 ClipOval 내부 child)을:
```dart
            child: generated?.artBytes != null
                ? Image.memory(generated!.artBytes!, fit: BoxFit.cover)
                : (imagePath != null
                    ? Image.file(File(imagePath!), fit: BoxFit.cover)
                    : Container(color: Colors.black.withValues(alpha: 0.3),
                        child: Icon(Icons.inventory_2_outlined,
                            size: 40, color: Colors.white.withValues(alpha: 0.4)))),
```
그리고 스탯 바 아래에 `if (generated != null)` "수집" `FilledButton` → `collectionStore.add(generated!); Navigator.of(context).pop();`.

- [ ] **Step 2: capture가 생성 호출 + 제작 중 + 실카드 리빌**

`capture_screen.dart` 상단 import에 `import 'package:flutter/foundation.dart';`(Uint8List)·`import '../../data/card_gen_service.dart';`·`import '../../data/models/game_models.dart';` 추가. `_capture`/`_openReveal` 교체:
```dart
  Future<void> _capture() async {
    final c = _controller;
    if (c == null || !c.value.isInitialized || _busy) return;
    setState(() => _busy = true);
    try {
      final file = await c.takePicture();
      final bytes = await file.readAsBytes();
      await _generateAndReveal(bytes);
    } catch (e) {
      _showError('$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _generateAndReveal(Uint8List bytes) async {
    // _busy=true가 셔터에 스피너 표시("제작 중…")
    final owned = await generateCardFromPhoto(bytes);
    if (!mounted) return;
    Navigator.of(context).push(MaterialPageRoute(
      builder: (_) => CardRevealScreen(
        card: _revealedFromOwned(owned),
        generated: owned,
      ),
    ));
  }

  void _showError(String msg) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('생성 실패: $msg')));
  }

  RevealedCard _revealedFromOwned(OwnedCard o) => RevealedCard(
        name: o.name, element: o.element, rarity: o.rarity,
        effectName: o.effectName, effectDesc: o.effectDesc,
        attack: o.attack, health: o.health, speed: o.speed, special: o.special,
      );
```
(no-camera 시뮬 경로는 카메라 없이 생성 불가 → 셔터 비활성/스낵바. 기존 `_openReveal(null)` mock 경로 제거 또는 유지하되 generated 없이 미리보기. 최소: `_noCamera`면 셔터가 "실기기 필요" 스낵바.)

- [ ] **Step 3: 분석 + 스모크**

Run: `cd apps/mobile && flutter analyze lib/features/capture && flutter test`
Expected: No issues; 전체 PASS(기존 무회귀).

- [ ] **Step 4: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile
git add lib/features/capture/capture_screen.dart lib/features/capture/card_reveal_screen.dart
git commit -m "feat(mobile): 촬영→제작중→백엔드 생성→리빌(실카드)→수집(collectionStore)"
```

---

## Task 9 (P3): 컬렉션·전투가 collectionStore 사용 + 이미지 빌보드(디코드 캐시)

**Files:** Modify `apps/mobile/lib/features/collection/collection_screen.dart`, `apps/mobile/lib/features/battle/battle_screen.dart`, `apps/mobile/lib/features/battle/render/battle_game.dart`

- [ ] **Step 1: 컬렉션 화면이 store 구독**

`collection_screen.dart`의 `const cards = mockCollection;`을 store 기반으로: `AnimatedBuilder(animation: collectionStore, builder: (_, __) { final cards = collectionStore.cards; ... })`로 그리드를 감싼다(상단 `import '../../data/collection_store.dart';`). 카드 타일의 아트: `card.artBytes != null ? Image.memory(card.artBytes!, width:40,height:40,fit:BoxFit.cover) : Icon(card.icon, ...)`.

- [ ] **Step 2: cardLookup=collectionStore**

`battle_screen.dart`의 `cardLookup = {for (final c in mockCollection) c.id: c};`를 `{for (final c in collectionStore.cards) c.id: c}`로 교체(상단 import 추가). (생성 카드가 덱에 있으면 그 아트가 전투에서 조회됨.)

- [ ] **Step 3: battle_game — onLoad 디코드 캐시 + 이미지 드로우(E/F 경로 재사용)**

`battle_game.dart` 상단에 `import 'dart:ui' as ui;`·`import 'dart:typed_data';` 추가(이미 dart:math 있음). 필드 추가(`_lastVfxTick` 근처):
```dart
  final Map<String, ui.Image> _artCache = {}; // cardId→디코드 1회(프레임당 디코드 금지)
```
`onLoad` 추가(클래스에 없으면):
```dart
  @override
  Future<void> onLoad() async {
    for (final c in cardLookup.values) {
      final bytes = c.artBytes;
      if (bytes == null) continue;
      final codec = await ui.instantiateImageCodec(bytes);
      final frame = await codec.getNextFrame();
      _artCache[c.id] = frame.image;
    }
  }
```
`_drawEntities`의 아이콘 그리기(`final card = cardLookup[e.cardId]; final icon = ...; _drawIcon(...)`)를 교체:
```dart
      final card = cardLookup[e.cardId];
      final art = card != null ? _artCache[card.id] : null;
      if (art != null) {
        _drawArtImage(canvas, art, bill, r);
      } else {
        final icon = card?.icon ?? (e.isKing ? Icons.castle : Icons.shield);
        _drawIcon(canvas, icon, bill, r, Colors.white);
      }
```
(`bill`·`r`·flash·bob 등은 그대로 — 위치/스케일/VFX 불변.) `_drawArtImage` 추가(`_drawIcon` 근처):
```dart
  void _drawArtImage(Canvas canvas, ui.Image img, Offset center, double r) {
    final dst = Rect.fromCenter(center: center, width: r * 2, height: r * 2);
    final src = Rect.fromLTWH(0, 0, img.width.toDouble(), img.height.toDouble());
    canvas.drawImageRect(img, src, dst, Paint());
  }
```
(선택: `_drawGhosts`도 `_artCache[g.cardId]` 있으면 페이드 이미지 — `_Ghost`에 cardId 필드 추가 시. v1은 고스트 아이콘 유지 가능.)

- [ ] **Step 4: 분석 + 스모크**

Run: `cd apps/mobile && flutter analyze lib/features/battle lib/features/collection && flutter test`
Expected: No issues; 전체 PASS(기존 mock 카드 artBytes=null→아이콘 폴백, 무회귀).

- [ ] **Step 5: 수동 — end-to-end ①(실기기/백엔드 키 필요)** — 백엔드 기동 + `flutter run`(`kBackendBaseUrl`을 맥 IP로) → 촬영 → "제작 중" → 리빌에 (다운스케일) 사진 + 실 스탯 → "수집" → 컬렉션에 등장 → 덱 빌더로 덱 편입 → 전투 빌보드에 **그 사진**이 캐릭터 자리(아이콘 아님)로 등장. **데이터 흐름 ① 검증 완료.**

- [ ] **Step 6: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge/apps/mobile
git add lib/features/collection/collection_screen.dart lib/features/battle/battle_screen.dart lib/features/battle/render/battle_game.dart
git commit -m "feat(mobile): 컬렉션·전투 cardLookup=collectionStore + 이미지 빌보드(onLoad 디코드 캐시, E/F 경로 재사용)"
```

---

# Phase ② — gen swap-in

## Task 10 (P4): fal.ai img2img + 배경제거 (stub 교체)

**Files:** Create `apps/backend/app/integrations/fal_gen.py`, `apps/backend/app/integrations/fal_bg.py`. Modify `apps/backend/app/services/card_pipeline.py`, `apps/backend/requirements.txt`

- [ ] **Step 1: requirements + fal 키 확인**

`apps/backend/requirements.txt`에 `fal-client>=0.5` 추가. `pip install -r requirements.txt`. `.env`에 `FAL_KEY` 설정(사용자).

- [ ] **Step 2: fal img2img 통합**

Create `apps/backend/app/integrations/fal_gen.py`:
```python
"""사진 → fal img2img(2.5D 캐릭터화) → PNG bytes."""
import base64

import fal_client

from app.core.config import settings

_MODEL = "fal-ai/flux/dev/image-to-image"
_PROMPT = (
    "2.5D stylized mobile-game character, the photographed object turned into "
    "a cute battle creature/mascot, full body, centered, clean studio lighting, "
    "vibrant, game asset, plain background"
)


async def characterize(photo_bytes: bytes, media_type: str) -> bytes:
    data_uri = f"data:{media_type};base64," + base64.standard_b64encode(photo_bytes).decode()
    handler = await fal_client.submit_async(
        _MODEL,
        arguments={"image_url": data_uri, "prompt": _PROMPT, "strength": 0.65},
        # FAL_KEY는 환경변수 FAL_KEY로 fal_client가 읽음
    )
    result = await handler.get()
    img_url = result["images"][0]["url"]
    # fal은 보통 URL 반환 → 다운로드
    import httpx
    async with httpx.AsyncClient() as c:
        r = await c.get(img_url)
        return r.content
```
(fal_client는 `FAL_KEY` 환경변수를 읽음 → settings 로드 시 `os.environ["FAL_KEY"]=settings.fal_key` 보장 필요. config.py에서 설정하거나 .env가 프로세스 환경에 있으면 OK.)

- [ ] **Step 3: 배경 제거(fal rembg)**

Create `apps/backend/app/integrations/fal_bg.py`:
```python
"""PNG bytes → fal rembg → 투명 PNG bytes."""
import base64

import fal_client
import httpx


async def remove_background(png_bytes: bytes) -> bytes:
    data_uri = "data:image/png;base64," + base64.standard_b64encode(png_bytes).decode()
    handler = await fal_client.submit_async(
        "fal-ai/imageutils/rembg", arguments={"image_url": data_uri})
    result = await handler.get()
    async with httpx.AsyncClient() as c:
        r = await c.get(result["image"]["url"])
        return r.content
```

- [ ] **Step 4: 파이프라인 swap**

`card_pipeline.py`의 `generate_card`에서 stub을 실제 gen으로 교체:
```python
from app.integrations.fal_gen import characterize
from app.integrations.fal_bg import remove_background
...
async def generate_card(photo_bytes: bytes, media_type: str) -> dict:
    draft = await draft_card_from_photo(photo_bytes, media_type)
    card = normalize_card(draft)
    sprite = await characterize(photo_bytes, media_type)
    sprite = await remove_background(sprite)
    card["spriteBase64"] = base64.standard_b64encode(sprite).decode()
    return card
```
(`_stub_sprite_base64`는 폴백/테스트용으로 남겨두거나 제거. 환경변수 FAL_KEY 미설정 시 stub로 폴백하는 분기를 둬도 좋음: `if not settings.fal_key: card["spriteBase64"]=_stub_sprite_base64(photo_bytes)`.)

- [ ] **Step 5: 테스트 무회귀 + 임포트**

Run: `cd apps/backend && DEBUG=false pytest tests/ -q && python -c "import app.services.card_pipeline; print('ok')"`
Expected: 8 passed(엔드포인트 테스트는 generate_card monkeypatch라 fal 무관); ok.

- [ ] **Step 6: 수동 — end-to-end ②(키 필요)** — 백엔드(FAL_KEY+CLAUDE_API_KEY) 기동 + `flutter run` → 촬영 → **생성된 2.5D 캐릭터 스프라이트**가 리빌·컬렉션·전투 빌보드에. 문제 시 ①(stub)로 폴백해 루프 vs gen 切り分け.

- [ ] **Step 7: 커밋**
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add apps/backend/app/integrations/fal_gen.py apps/backend/app/integrations/fal_bg.py apps/backend/app/services/card_pipeline.py apps/backend/requirements.txt
git commit -m "feat(backend): fal img2img 캐릭터화 + rembg 배경제거(① stub 교체)"
```

---

## Task 11 (P5): 검증 + 문서

- [ ] **Step 1: 전체 테스트**
Run: `cd apps/backend && DEBUG=false pytest -q` (8 passed) + `cd ../mobile && flutter test` (전체 PASS) + `flutter analyze lib`(배틀/데이터 No issues; 기존 capture 무관 info 제외).

- [ ] **Step 2: 수동 end-to-end** — ①(stub)·②(gen) 둘 다 촬영→전투 등장 확인. `kBackendBaseUrl`·`strength`·프롬프트·`claude_model` 튜닝.

- [ ] **Step 3: 문서** — `CLAUDE.md`에 워크스트림 추가(촬영→Claude→정규화→fal 캐릭터화→배경제거→OwnedCard.artBytes→collectionStore→전투 이미지 빌보드; 백엔드 무상태·sim 무관; 키는 .env). 백엔드 실행에 `DEBUG=false pytest`·키 주입 메모. 커밋:
```bash
cd /Users/lim_younghoon/Desktop/snapforge
git add CLAUDE.md
git commit -m "docs: 촬영물→2.5D 캐릭터 카드 파이프라인 thin-slice 반영 (CLAUDE.md)"
```

---

## Self-Review 메모
- **스펙 커버리지:** §3 정규화(예산불변·클램프·효과풀·rarity)→T3(순수 TDD) / 엔드포인트§3→T5 / Claude§3→T4 / ① stub echo→T4 / 모바일 http·artBytes·store§4→T6·T7 / 촬영→리빌→수집§2→T8 / 이미지 빌보드·디코드캐시§5→T9 / fal gen·rembg§6→T10 / 영속성·테스트§7 전반.
- **[필수] 반영:** 예산 불변(T3 합100·축클램프·효과→none·LLM 합 불신) / E·F 경로 재사용(T9 `_drawIcon`만 교체, bill·r·flash·bob·VFX 불변) / 디코드 1회+캐시(T9 onLoad, draw는 read만) / 인메모리·dedup 없음.
- **타입 일관성:** `normalize_card(draft)→dict{...,rarity}` · `generate_card(bytes,media_type)` · `GeneratedCardResponse` · `ownedCardFromResponse(json,id)→OwnedCard` · `generateCardFromPhoto(bytes)` · `collectionStore.add` · `OwnedCard.artBytes` · `_artCache[cardId]`·`_drawArtImage`. 정의·사용 일치.
- **빌드 순서:** ①(T2~T9, 사진 echo로 흐름 검증) → ②(T10, fal swap). 문제 시 루프 vs gen 切り分け.
- **플레이스홀더:** 정규화·매핑·스토어·엔드포인트 완전 코드 + 테스트. gen/렌더 수동(키·실기기) 명시. 빈 항목 없음.
- **범위:** thin-slice만. dedup/캐싱DB/LoRA/룰북/영속성/인증 제외.
