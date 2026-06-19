from typing import Optional

from pydantic import BaseModel


class CardPayload(BaseModel):
    name: str
    element: str
    attack: int
    health: int
    speed: int
    special: int
    effect: str
    rarity: str
    spriteBase64: Optional[str] = None  # 인식(MISS)엔 없음, hit/생성엔 있음


class RecognizeResponse(BaseModel):
    status: str                          # "hit" | "miss" | "retake"
    card: Optional[CardPayload] = None   # retake엔 없음
    canonicalKey: str = ""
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
    canonicalKey: str = ""
