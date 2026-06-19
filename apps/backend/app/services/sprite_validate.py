"""생성 스프라이트 콘텐츠 검증(캐시 독 방지). 모드별: rembg=알파, 불투명 fallback=알파상한 미적용."""
import io

from PIL import Image

_MIN_COVER = 0.03   # 알파 모드 하한(과다제거)
_MAX_COVER = 0.98   # 알파 모드 상한(미제거) — 불투명 fallback엔 미적용
_MIN_BBOX = 0.02
_MIN_STD = 8.0      # 보이는 픽셀 luminance std(단색 reject)


def _luma_std(pixels: list[tuple[int, int, int]]) -> float:
    if len(pixels) < 2:
        return 0.0
    lumas = [0.299 * r + 0.587 * g + 0.114 * b for r, g, b in pixels]
    m = sum(lumas) / len(lumas)
    return (sum((x - m) ** 2 for x in lumas) / len(lumas)) ** 0.5


def validate_sprite(img_bytes: bytes, *, require_alpha: bool) -> bool:
    if not img_bytes:
        return False
    try:
        img = Image.open(io.BytesIO(img_bytes))
        img.load()
    except Exception:
        return False
    w, h = img.size
    if w < 8 or h < 8:
        return False

    if require_alpha:
        rgba = img.convert("RGBA")
        px = rgba.load()
        visible = []
        minx, miny, maxx, maxy = w, h, -1, -1
        for y in range(h):
            for x in range(w):
                r, g, b, a = px[x, y]
                if a > 16:
                    visible.append((r, g, b))
                    minx, miny = min(minx, x), min(miny, y)
                    maxx, maxy = max(maxx, x), max(maxy, y)
        cover = len(visible) / (w * h)
        if not (_MIN_COVER <= cover <= _MAX_COVER):
            return False
        if maxx < 0:
            return False
        bbox = (maxx - minx + 1) * (maxy - miny + 1) / (w * h)
        if bbox < _MIN_BBOX:
            return False
        return _luma_std(visible) >= _MIN_STD

    rgb = img.convert("RGB")
    px = rgb.load()
    allpx = [px[x, y] for y in range(h) for x in range(w)]
    return _luma_std(allpx) >= _MIN_STD
