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
