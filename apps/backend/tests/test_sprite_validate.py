import io

from PIL import Image

from app.services.sprite_validate import validate_sprite


def _png(img: Image.Image) -> bytes:
    buf = io.BytesIO()
    img.save(buf, format="PNG")
    return buf.getvalue()


def _varied_rgba(cover: float) -> bytes:
    im = Image.new("RGBA", (32, 32), (0, 0, 0, 0))
    n = int(32 * 32 * cover)
    px = im.load()
    for i in range(n):
        x, y = i % 32, i // 32
        px[x, y] = ((x * 7) % 256, (y * 11) % 256, (i * 13) % 256, 255)
    return _png(im)


def test_alpha_mode_rejects_empty_and_full_and_solid():
    assert validate_sprite(_varied_rgba(0.0), require_alpha=True) is False
    full = Image.new("RGBA", (32, 32))
    px = full.load()
    for x in range(32):
        for y in range(32):
            px[x, y] = ((x * 7) % 256, (y * 11) % 256, (x + y) % 256, 255)
    assert validate_sprite(_png(full), require_alpha=True) is False
    solid = Image.new("RGBA", (32, 32), (120, 120, 120, 255))
    assert validate_sprite(_png(solid), require_alpha=True) is False


def test_alpha_mode_accepts_varied_blob():
    assert validate_sprite(_varied_rgba(0.4), require_alpha=True) is True


def test_opaque_mode_accepts_varied_full_no_alpha_cap():
    rgb = Image.new("RGB", (32, 32))
    px = rgb.load()
    for x in range(32):
        for y in range(32):
            px[x, y] = ((x * 9) % 256, (y * 5) % 256, (x * y) % 256)
    assert validate_sprite(_png(rgb), require_alpha=False) is True


def test_opaque_mode_rejects_solid_and_empty():
    assert validate_sprite(_png(Image.new("RGB", (32, 32), (10, 10, 10))),
                           require_alpha=False) is False
    assert validate_sprite(b"", require_alpha=False) is False
