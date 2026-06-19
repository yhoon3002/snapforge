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
    '"effect": "explode|healAura|shield|none", '
    '"canonical_key": "lowercase english singular common noun for the object '
    'category, underscores, no brand/adjective/plural (e.g. banana, coffee_mug)"}\n'
    "스탯 4축은 합 100 근처로(서버가 재정규화). 물체의 의미에 맞는 원소·효과. "
    "effect는 반드시 네 값 중 하나."
)

# 파싱 실패 시 안전 기본 카드(정규화가 유효 카드로 만듦).
FALLBACK_DRAFT = {
    "name": "수수께끼 물체", "element": "metal",
    "attack": 25, "health": 25, "speed": 25, "special": 25, "effect": "none",
}


def parse_draft(text: str) -> dict:
    """LLM 텍스트 → dict. ```json 펜스 제거, 실패 시 FALLBACK_DRAFT(딕 사본)."""
    t = (text or "").strip()
    if t.startswith("```"):
        t = t.strip("`")
        if "\n" in t:
            t = t.split("\n", 1)[1]
        t = t.rsplit("```", 1)[0].strip()
    try:
        d = json.loads(t)
        return d if isinstance(d, dict) else dict(FALLBACK_DRAFT)
    except (json.JSONDecodeError, ValueError):
        return dict(FALLBACK_DRAFT)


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
