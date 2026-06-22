import io

import numpy as np
from PIL import Image

from app.services.object_isolate import keep_largest_in_sprite, main_object_cover


def _rgba_two_blobs() -> bytes:
    # 32x32 투명 + 큰 블롭(2..13 = 144px) + 작은 블롭(28..30 = 9px)
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    px = im.load()
    for x in range(2, 14):
        for y in range(2, 14):
            px[x, y] = ((x * 7) % 256, (y * 9) % 256, 100, 255)
    for x in range(28, 31):
        for y in range(28, 31):
            px[x, y] = (200, 50, 50, 255)
    buf = io.BytesIO()
    im.save(buf, "PNG")
    return buf.getvalue()


def test_keep_largest_drops_smaller_blob():
    out = keep_largest_in_sprite(_rgba_two_blobs())
    a = np.array(Image.open(io.BytesIO(out)).convert("RGBA"))
    assert a[29, 29, 3] == 0   # 작은 블롭 → 투명
    assert a[7, 7, 3] > 16     # 큰 블롭 → 유지


def test_keep_largest_passthrough_on_garbage():
    assert keep_largest_in_sprite(b"notpng") == b"notpng"


def test_cover_is_largest_component_fraction():
    # 큰 블롭 144px / 1024 ≈ 0.14 (작은 블롭 9px은 미포함 — 최대 성분만)
    c = main_object_cover(_rgba_two_blobs())
    assert 0.10 < c < 0.20


def test_cover_zero_on_empty_mask():
    blank = io.BytesIO()
    Image.new("RGBA", (32, 32), (0, 0, 0, 0)).save(blank, "PNG")
    assert main_object_cover(blank.getvalue()) == 0.0


def test_cover_failopen_on_garbage():
    assert main_object_cover(b"notpng") == 1.0
