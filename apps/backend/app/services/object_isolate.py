"""메인 물체 격리.

여러 물체/배경이 같이 캐릭터화되는 걸 막는다:
- `crop_to_main_object`: fal *전에* rembg 마스크의 가장 큰 연결성분 bbox로 원본을 크롭.
- `keep_largest_in_sprite`: fal *후에* 스프라이트 알파에서 가장 큰 성분만 남겨 잔여 물체 떨굼(안전망).

추가 모델 없음(rembg 마스크 + scipy 연결성분 분석만). 디코드 실패/무성분이면 입력 그대로 통과.
"""
from __future__ import annotations

import io

import numpy as np
from PIL import Image
from scipy import ndimage

_ALPHA_THR = 16  # 알파 > 이 값이면 전경


def _largest_label(alpha_bool: np.ndarray):
    """가장 큰 연결성분의 (labeled 배열, 그 성분 라벨id). 성분 없으면 (None, None)."""
    labeled, n = ndimage.label(alpha_bool)
    if n == 0:
        return None, None
    sizes = ndimage.sum(alpha_bool, labeled, range(1, n + 1))
    largest = int(np.argmax(sizes)) + 1
    return labeled, largest


def keep_largest_in_sprite(sprite_png_bytes: bytes) -> bytes:
    """스프라이트 알파에서 가장 큰 연결성분만 남기고 나머지는 투명화."""
    try:
        img = Image.open(io.BytesIO(sprite_png_bytes)).convert("RGBA")
    except Exception:
        return sprite_png_bytes
    arr = np.array(img)
    alpha = arr[:, :, 3] > _ALPHA_THR
    labeled, largest = _largest_label(alpha)
    if labeled is None:
        return sprite_png_bytes
    keep = labeled == largest
    arr[:, :, 3] = np.where(keep, arr[:, :, 3], 0).astype(np.uint8)
    buf = io.BytesIO()
    Image.fromarray(arr).save(buf, "PNG")
    return buf.getvalue()


def main_object_cover(mask_png_bytes: bytes) -> float:
    """rembg 마스크의 가장 큰 연결성분이 전체에서 차지하는 비율 [0,1].

    retake 게이트용. 디코드 실패 → 1.0(fail-open: 게이트 통과). 무성분 → 0.0(게이트).
    """
    try:
        mask = Image.open(io.BytesIO(mask_png_bytes)).convert("RGBA")
    except Exception:
        return 1.0
    alpha = np.array(mask)[:, :, 3] > _ALPHA_THR
    labeled, largest = _largest_label(alpha)
    if labeled is None:
        return 0.0
    total = int(alpha.size)
    if total == 0:
        return 0.0
    return int(np.sum(labeled == largest)) / total


def crop_to_main_object(
    image_bytes: bytes, mask_png_bytes: bytes, pad: float = 0.08
) -> bytes:
    """원본을 rembg 마스크의 largest-CC bbox(+패딩)로 크롭. 실패/무성분이면 원본 그대로."""
    try:
        img = Image.open(io.BytesIO(image_bytes)).convert("RGB")
        mask = Image.open(io.BytesIO(mask_png_bytes)).convert("RGBA")
    except Exception:
        return image_bytes
    if mask.size != img.size:
        mask = mask.resize(img.size)
    alpha = np.array(mask)[:, :, 3] > _ALPHA_THR
    labeled, largest = _largest_label(alpha)
    if labeled is None:
        return image_bytes
    ys, xs = np.where(labeled == largest)
    if len(xs) == 0:
        return image_bytes
    w, h = img.size
    px, py = int(w * pad), int(h * pad)
    x0 = max(0, int(xs.min()) - px)
    x1 = min(w, int(xs.max()) + 1 + px)
    y0 = max(0, int(ys.min()) - py)
    y1 = min(h, int(ys.max()) + 1 + py)
    buf = io.BytesIO()
    img.crop((x0, y0, x1, y1)).save(buf, "JPEG", quality=90)
    return buf.getvalue()
