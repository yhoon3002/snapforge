import uuid
from datetime import datetime, timezone
from typing import TYPE_CHECKING, Optional

from pgvector.sqlalchemy import Vector
from sqlalchemy import Column
from sqlmodel import Field, Relationship, SQLModel

from .enums import ElementType, Rarity

if TYPE_CHECKING:
    from .effect import Effect
    from .user import User
    from .user_card import UserCard

# 임베딩 차원은 테이블 정의 시점에 고정된다. CLIP 모델 교체 시 함께 수정.
# OpenCLIP ViT-B-32 = 512, ViT-L-14 = 768
EMBED_DIM = 512

# 모든 카드의 고정 스탯 총 예산. 분배만 다르고 합은 항상 이 값.
STAT_BUDGET = 100


def utcnow() -> datetime:
    return datetime.now(timezone.utc)


class CanonicalItem(SQLModel, table=True):
    """공유 카탈로그 항목 — 디덥의 대상. 같은 물체를 찍은 사진 N장이 여기 하나로 접힌다."""

    __tablename__ = "canonical_item"

    id: uuid.UUID = Field(default_factory=uuid.uuid4, primary_key=True)
    canonical_name: str = Field(index=True)            # 예: "물병"
    embedding: Optional[list[float]] = Field(
        default=None, sa_column=Column(Vector(EMBED_DIM))
    )
    art_url: Optional[str] = Field(default=None)       # 1회 생성·캐시된 게임 아트

    element_type: ElementType = Field(default=ElementType.MINERAL, index=True)
    rarity: Rarity = Field(default=Rarity.COMMON, index=True)

    # 스탯 분배(효과카드 합=STAT_BUDGET=100, none카드=108·프리미엄+8). 정규화가 결정적으로 계산해 저장.
    base_attack: int = Field(default=25)
    base_health: int = Field(default=25)
    base_speed: int = Field(default=25)
    base_special: int = Field(default=25)

    capture_count: int = Field(default=0, index=True)  # 디플레이션 입력 (전역 촬영 횟수)
    power_modifier: float = Field(default=1.0)         # 인기 디플레 배수 (숨김)

    effect_id: Optional[uuid.UUID] = Field(default=None, foreign_key="effect.id")
    discovered_by: Optional[uuid.UUID] = Field(default=None, foreign_key="user.id")

    created_at: datetime = Field(default_factory=utcnow)

    # A1 canonical 캐시(슬러그 dedup). embedding은 A2 backfill.
    canonical_key: Optional[str] = Field(default=None, index=True, unique=True)
    effect_key: str = Field(default="none")         # sim 효과 문자열
    sprite_base64: Optional[str] = Field(default=None)
    source_image_base64: Optional[str] = Field(default=None)  # 정규화 원본(A2)
    category: Optional[str] = Field(default=None)  # A1 미사용(파이프라인 미생산, 항상 NULL) — A2/후속
    degraded: bool = Field(default=False)           # 검증 강등·force-regen 후보

    # 멀티포즈 C(walk): 물체당 1회 Kontext 생성·캐시. 렌더가 이동중 walk로 스왑.
    # 전부 nullable(기존 행 안전·drift 클린). walk_status None ≡ WALK_NONE.
    walk_sprite_base64: Optional[str] = Field(default=None)   # rembg 후 walk PNG base64
    walk_status: Optional[str] = Field(default=None)          # None|pending|ready|failed
    walk_requested_at: Optional[datetime] = Field(default=None)  # pending 진입 시각(stale 복구)

    # 전투 사거리 확장 v1(병종). 평문 str·nullable, walk_status 동형. None ≡ ATTACK_MELEE.
    attack_type: Optional[str] = Field(default=None, nullable=True)  # None ≡ melee

    # 멀티포즈 attack(fast-follow): walk와 대칭. 전부 nullable(기존 행 안전·drift 클린).
    # attack_status None ≡ 준비전(walk_status 동형).
    attack_sprite_base64: Optional[str] = Field(default=None)
    attack_status: Optional[str] = Field(default=None, nullable=True)  # None ≡ 준비전
    attack_requested_at: Optional[datetime] = Field(default=None, nullable=True)

    # 포즈 생성 실패 재시도 카운트(완전주의 편성·실패 UX). nullable·None≡0.
    # canonical=글로벌 생성물이라 카운트도 글로벌(원인=idle+Kontext가 유저 무관). POSE_MAX_RETRIES 초과 시 자동재킥 중단.
    walk_retry_count: Optional[int] = Field(default=None, nullable=True)
    attack_retry_count: Optional[int] = Field(default=None, nullable=True)

    # 크리처 정체성/성격(순수 코스메틱, 아트 프롬프트 전용). nullable·None≡기본값.
    # typical_shape = 카테고리 전형 지오메트리 문구(R3: 비아이코닉 물체 인식 해결).
    # temperament = 성격 레지스터(R4: 물체별 dark/cool/good 범위). 스탯·dedup·canonical_key 무관.
    typical_shape: Optional[str] = Field(default=None, nullable=True)
    temperament: Optional[str] = Field(default=None, nullable=True)  # None ≡ DEFAULT_TEMPERAMENT

    # geometryStyle 레버(part_mapping|shape_description). 코스메틱·디버깅·재생성 노출 신호.
    # None ≡ 미상(플립 전 생성 행) — 재생성 버튼 노출 신호로 사용.
    geometry_style: Optional[str] = Field(default=None, nullable=True)

    # visualFeatures(P2): 카테고리-전형 색/마킹 시각 시그니처(콤마-join 문자열, 순수 코스메틱).
    # None ≡ 없음(플립/features 전 생성 행) — 재생성 버튼 노출 신호. 아트 프롬프트 전용.
    visual_features: Optional[str] = Field(default=None, nullable=True)

    # 관계
    effect: Optional["Effect"] = Relationship(back_populates="items")
    discoverer: Optional["User"] = Relationship(back_populates="discovered_items")
    instances: list["UserCard"] = Relationship(back_populates="canonical_item")


# walk_status 값(평문 str; None ≡ WALK_NONE). repo·pose_pipeline 공유(순환 회피).
WALK_NONE = "none"
WALK_PENDING = "pending"
WALK_READY = "ready"
WALK_FAILED = "failed"

# attack_type 값(평문 str; None ≡ ATTACK_MELEE). 전투 사거리 확장 v1(병종).
ATTACK_MELEE = "melee"
ATTACK_RANGED = "ranged"

# 포즈 종류 상수(멀티포즈 walk/attack 공유 식별자). pose_pipeline 등에서 참조.
POSE_WALK = "walk"
POSE_ATTACK = "attack"

# temperament 값(평문 str; None ≡ DEFAULT_TEMPERAMENT). 아트 성격 레지스터(코스메틱).
TEMPERAMENTS = ("dark", "cool", "good")
DEFAULT_TEMPERAMENT = "cool"

# geometry_style 값(평문 str; None ≡ 미상). geometryStyle 레버(코스메틱).
GEOMETRY_STYLES = ("part_mapping", "shape_description")
