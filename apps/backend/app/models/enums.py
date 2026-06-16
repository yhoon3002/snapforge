from enum import Enum


class ElementType(str, Enum):
    """5종 원소 타입. 단일 순환 상성:
    금속 > 유기물 > 액체 > 전자 > 광물 > 금속.
    """

    METAL = "metal"            # 금속
    ORGANIC = "organic"        # 유기물
    LIQUID = "liquid"          # 액체
    ELECTRONIC = "electronic"  # 전자
    MINERAL = "mineral"        # 광물


class Rarity(str, Enum):
    """레어도. 스탯 예산이 아니라 '효과 등급'을 나타낸다 (예산은 항상 100 고정)."""

    COMMON = "common"
    RARE = "rare"
    EPIC = "epic"
    LEGENDARY = "legendary"


# 상성 우위 맵: key 타입이 value 리스트의 타입을 이긴다.
TYPE_ADVANTAGE: dict[ElementType, list[ElementType]] = {
    ElementType.METAL: [ElementType.ORGANIC],
    ElementType.ORGANIC: [ElementType.LIQUID],
    ElementType.LIQUID: [ElementType.ELECTRONIC],
    ElementType.ELECTRONIC: [ElementType.MINERAL],
    ElementType.MINERAL: [ElementType.METAL],
}
