"""업로드 이미지 정규화: 무엇이 오든(octet-stream/HEIC/이상한 라벨/큰 사진) → RGB JPEG.
Claude/fal 입력 안정화. media_type은 호출부에서 항상 image/jpeg로 고정(content_type 불신)."""
import io

from PIL import Image

try:  # HEIC(아이폰 기본 포맷) 지원
    from pillow_heif import register_heif_opener

    register_heif_opener()
except Exception:  # pillow-heif 미설치 → HEIC는 UnidentifiedImageError(원인 502로 노출)
    pass

_MAX_DIM = 1568  # Claude 권장 상한 부근 + 폰 대형 사진 안전·속도


def normalize_to_jpeg(raw: bytes, quality: int = 85) -> bytes:
    """임의 포맷/라벨/HEIC/대형 사진 → 항상 RGB JPEG bytes(최대 _MAX_DIM 리사이즈)."""
    img = Image.open(io.BytesIO(raw))
    img = img.convert("RGB")  # 알파/팔레트/그레이 → RGB(JPEG는 알파 없음)
    img.thumbnail((_MAX_DIM, _MAX_DIM))  # 비율 유지 축소(작으면 그대로)
    buf = io.BytesIO()
    img.save(buf, format="JPEG", quality=quality)
    return buf.getvalue()
