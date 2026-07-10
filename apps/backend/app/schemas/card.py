from typing import Optional

from pydantic import BaseModel

from app.models.canonical_item import ATTACK_MELEE, DEFAULT_TEMPERAMENT


class CardPayload(BaseModel):
    name: str
    element: str
    attack: int
    health: int
    speed: int
    special: int
    effect: str
    rarity: str
    attackType: str = ATTACK_MELEE  # 전투 사거리 확장 v1(병종). 누락→melee.
    spriteBase64: Optional[str] = None  # 인식(MISS)엔 없음, hit/생성엔 있음


class RecognizeResponse(BaseModel):
    status: str                          # "hit" | "miss" | "retake"
    card: Optional[CardPayload] = None   # retake엔 없음
    canonicalKey: str = ""
    description: str = ""                 # 아트 생성용 영어 묘사(generate-art 핸드오프)
    typicalShape: str = ""               # 카테고리 전형 지오메트리(코스메틱, generate-art 핸드오프)
    temperament: str = DEFAULT_TEMPERAMENT            # 크리처 성격 레지스터(코스메틱, generate-art 핸드오프)
    geometryStyle: str = ""               # geometryStyle 레버(코스메틱)
    visualFeatures: str = ""              # 카테고리-전형 색/마킹(코스메틱, generate-art 핸드오프)
    message: Optional[str] = None        # retake 안내문


class RecognitionInput(BaseModel):
    name: str
    element: str
    attack: int
    health: int
    speed: int
    special: int
    effect: str
    rarity: str
    attackType: str = ATTACK_MELEE  # 전투 사거리 확장 v1(병종). 누락(구 클라)→melee.
    canonicalKey: str = ""
    description: str = ""
    typicalShape: str = ""               # 카테고리 전형 지오메트리(코스메틱)
    temperament: str = DEFAULT_TEMPERAMENT            # 크리처 성격 레지스터(코스메틱)
    geometryStyle: str = ""               # geometryStyle 레버(코스메틱)
    visualFeatures: str = ""              # 카테고리-전형 색/마킹(코스메틱, generate-art 핸드오프)


class GeneratePoseInput(BaseModel):
    canonicalKey: str
    kind: str = "walk"  # 멀티포즈 fast-follow(가산 필드): walk|attack. 생략 시 기존 walk 동작 무변경.


class WalkStatusResponse(BaseModel):
    walkStatus: str


class PosePayload(BaseModel):
    walkStatus: str
    walkSpriteBase64: Optional[str] = None
    walkRetryCount: int = 0


class AttackStatusResponse(BaseModel):
    attackStatus: str


class AttackPosePayload(BaseModel):
    attackStatus: str
    attackSpriteBase64: Optional[str] = None
    attackRetryCount: int = 0
