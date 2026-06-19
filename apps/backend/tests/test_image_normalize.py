import io

from PIL import Image

from app.services.image_normalize import normalize_to_jpeg


def _png(w: int, h: int, mode: str = "RGB") -> bytes:
    color = (200, 10, 10) if mode == "RGB" else (200, 10, 10, 128)
    img = Image.new(mode, (w, h), color)
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


def test_png_becomes_rgb_jpeg():
    out = normalize_to_jpeg(_png(20, 20))
    img = Image.open(io.BytesIO(out))
    assert img.format == "JPEG"
    assert img.mode == "RGB"


def test_rgba_flattened_to_rgb():
    out = normalize_to_jpeg(_png(10, 10, mode="RGBA"))
    img = Image.open(io.BytesIO(out))
    assert img.mode == "RGB"  # JPEG는 알파 없음


def test_large_resized_within_1568():
    out = normalize_to_jpeg(_png(4000, 100))
    img = Image.open(io.BytesIO(out))
    assert max(img.size) <= 1568


def test_small_not_upscaled():
    out = normalize_to_jpeg(_png(50, 30))
    img = Image.open(io.BytesIO(out))
    assert img.size == (50, 30)
