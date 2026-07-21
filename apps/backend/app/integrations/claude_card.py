"""사진 → Claude 멀티모달 → 드래프트 카드 dict(정규화 전)."""
import base64
import json

from anthropic import AsyncAnthropic

from app.core.config import settings
from app.models.canonical_item import ATTACK_MELEE

_PROMPT = (
    "이 사진 속 물체를 1:1 카드 배틀러의 카드로 변환해라. "
    "반드시 JSON만 출력(설명 금지). 스키마:\n"
    '{"name": "물체를 판타지 게임 카드답게 재해석한 멋지고 짧은 한국어 표시명. '
    "직역 금지(예: \\\"컵 달린 보온병\\\" 같은 설명조 X). evocative하되 물체 단서를 "
    "남겨 무엇인지 알아보게 하라(예: 보온병→\\\"온기를 머금은 성배\\\", "
    "가위→\\\"쌍날의 재단사\\\", 머그컵→\\\"새벽의 잔\\\"). 문장이 아닌 이름체\", "
    '"element": "metal|organic|liquid|electronic|mineral", '
    '"attack": int, "health": int, "speed": int, "special": int, '
    '"effect": "explode|healAura|shield|none", '
    '"rarity": "common|rare|epic|legendary", '
    '"attackType": "melee|ranged", '
    '"description": "short ENGLISH GENERAL-FORM description of the object CATEGORY for art — '
    'ignore flavor/brand/color/model/variant (e.g. \\"a tube of toothpaste\\", \\"a coffee mug\\"). '
    '사실 묘사, 판타지 금지", '
    '"canonical_key": "lowercase english singular common noun for the GENERAL object category — '
    'ignore flavor/brand/color/model/variant (애플민트향 치약→toothpaste NOT apple_mint_toothpaste; '
    '빨간 머그컵→coffee_mug). underscores, no plural", '
    '"geometryStyle": "part_mapping | shape_description — if the object is normally HELD or '
    'WIELDED in the hand (tools, umbrella, hammer) use part_mapping; if it stands on its own '
    'or is a container (bottle, pouch, box, plush) use shape_description", '
    '"typicalShape": "ONE English sentence for the creature body, written in the chosen '
    'geometryStyle. part_mapping = map the CATEGORY-TYPICAL parts to creature anatomy so the '
    'WHOLE object stands on its own as one body and holds nothing, never a separate tool held '
    'in a hand (e.g. hammer: the handle is the upright standing body and legs, the head sits '
    'on top as the head; grips no tool). shape_description = the CATEGORY-TYPICAL overall form '
    'as ONE solid whole body, any lid/sheet/opening a small surface detail, never a container '
    'the creature climbs out of (e.g. wet-wipes: the soft pouch is the entire rounded body, '
    'the flip-lid and a peeking wipe are tiny details). 카테고리 전형만(개체색/브랜드 무시), '
    '판타지 금지", '
    '"temperament": "one of dark|cool|good — the creature personality suggested by the '
    'object itself (sharp/dangerous→dark, soft/cozy/cute→good, functional/neutral→cool). '
    '물체의 본래 성격에서 판정하고 한쪽으로 쏠리지 말 것(도감처럼 범위 있게)", '
    '"visualFeatures": "2 to 4 SHORT comma-separated English phrases naming the '
    'CATEGORY-TYPICAL surface COLORS and MARKINGS of the category you chose (canonical_key) '
    '— what a generic member of that category looks like on its surface (e.g. banana: '
    'yellow skin, brown speckled tips; basketball: orange surface, black seam lines; '
    'toothbrush: white handle, colored bristles). Category-typical ONLY — do NOT use one '
    "specific unit's brand/flavor/variant color. If the category has no single typical "
    'color, use assorted bright colors. 순수 코스메틱(아트 전용)·dedup/스탯/effect 무관"}\n'
    "스탯 4축의 합 = 물체의 전투 잠재력(총량 판정): 하찮은 소품(클립·지우개·병뚜껑)=합 40~60, 일상 도구(머그컵·가위·책)=70~100, 묵직한 물건(프라이팬·공구박스·의자)=110~140, 위압적 헤비(소화기·대형 공구·해머)=140~160. 총량은 오직 물체의 크기·질량·존재감으로 판정한다 — 작지만 위험한 물체(라이터·가위·커터칼)도 총량은 크기대로 낮게, 위험성은 총량이 아니라 attack 집중과 effect로 표현하라. 대부분의 일상 소품은 낮은 총량이 정상이다 — 합을 100 근처로 모으지 마라(서버가 재정규화). 분배 = 역할 모양(분배 판정): 무거움/단단함→health, 날카로움/위협→attack, 가벼움/작음→speed, 기이함/기능성→special. 물체의 두드러진 속성 1~2축에 몰아라(4축 균등 배분 금지). 물체의 의미에 맞는 원소·효과. "
    "effect는 반드시 네 값 중 하나. "
    "canonical_key·description은 **범주 레벨**(같은 종류 물체=같은 카드 — 모든 치약=toothpaste): "
    "맛·브랜드·색·모델 등 부차 속성은 무시하고 일반 물체 종류로만. "
    "effect는 물체의 기능으로만 분류한다 — 물성(단단함·날카로움·무거움·부드러움)은 이미 스탯 분배로 반영되므로 effect의 근거가 아니다. explode=폭발/분사/점화가 본성인 것(라이터·폭죽·스프레이). shield=몸을 지키는 것이 본래 기능인 것(방패·헬멧·갑옷). healAura=그 자체가 먹거리·생명·치유인 것(음식·식물·약). 담거나 나르는 물체(컵·병·그릇·가방·캐리어·케이스)는 내용물이 아니라 용기다 → none. 단단하기만 한 물체(책·프라이팬)도 none. 대부분의 일상 물체는 none이 정상이다. "
    "rarity는 물체의 일상적 발견 희귀성으로 추정(전투·스탯·효과 무관·코스메틱): "
    "흔한 생활용품=common, 전문 장비=rare, 앤티크/악기=epic, 매우 희귀/유일=legendary. "
    "typicalShape는 카테고리 전형 형태(개체 아님). temperament는 물체 성격 힌트(코스메틱·전투 무관): "
    "날카롭/위험=dark, 포근/귀엽/식물=good, 도구/중립=cool. dark/good/cool 어느 하나로 몰지 말 것. "
    "visualFeatures는 카테고리 전형 색/마킹(개체색·브랜드 금지, 코스메틱·dedup 무관). "
    "attackType은 기본 근접(melee). 명백히 발사/투척/분사/빔과 연관된 물체만 원거리(ranged) "
    "— 크리처로 해석하되 원거리 남발 금지. "
    "중요: name은 판타지 표시명(물체마다 멋지게), canonical_key는 판타지 금지·"
    "언어무관 직역 슬러그다. 같은 물체는 항상 같은 canonical_key여야 하니(캐시 키) "
    "key에는 절대 판타지/형용사를 넣지 마라."
)

# 파싱 실패 시 안전 기본 카드(정규화가 유효 카드로 만듦).
FALLBACK_DRAFT = {
    "name": "수수께끼 물체", "element": "metal",
    "attack": 15, "health": 15, "speed": 15, "special": 5, "effect": "none",
    "rarity": "common", "description": "", "attackType": ATTACK_MELEE,
    "typicalShape": "", "temperament": "cool", "geometryStyle": "",
    "visualFeatures": "",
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
