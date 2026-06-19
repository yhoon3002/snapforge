import io

import numpy as np
from PIL import Image

from app.services.object_isolate import (
    crop_to_main_object,
    keep_largest_in_sprite,
    main_object_cover,
)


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


def test_crop_to_main_object_tightens_to_mask_bbox():
    img = Image.new("RGB", (40, 40), (120, 80, 200))
    bi = io.BytesIO()
    img.save(bi, "JPEG")
    mask = Image.new("RGBA", (40, 40), (0, 0, 0, 0))
    mp = mask.load()
    for x in range(10, 20):
        for y in range(10, 20):
            mp[x, y] = (1, 1, 1, 255)
    bm = io.BytesIO()
    mask.save(bm, "PNG")
    out = crop_to_main_object(bi.getvalue(), bm.getvalue(), pad=0.0)
    assert Image.open(io.BytesIO(out)).size == (10, 10)  # 마스크 bbox 10..19


def test_crop_passthrough_on_garbage():
    assert crop_to_main_object(b"x", b"y") == b"x"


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
