#!/usr/bin/env python3
"""Generate ElixirTorrent icons (CLI only — no Icon Composer GUI required)."""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parents[3]
MACOS = ROOT / "priv" / "macos"
STATIC = ROOT / "priv" / "static"
IMAGES = STATIC / "images"
ICONSET = MACOS / "AppIcon.iconset"
ICNS = MACOS / "AppIcon.icns"
ICON_BUNDLE = MACOS / "AppIcon.icon"
ICON_ASSETS = ICON_BUNDLE / "Assets"
DOC_ICONSET = MACOS / "TorrentDocument.iconset"
DOC_ICNS = MACOS / "TorrentDocument.icns"
DOC_PNG = MACOS / "TorrentDocument.png"

SIZE = 1024
# Brand purple; also the Liquid Glass fill behind the bitmap layer.
PURPLE = (124, 43, 217)
PURPLE_RGBA = (*PURPLE, 255)

# Artwork is described on a 100x100 grid (full-bleed square; macOS masks it).
GRID = 100
# Diagonal background gradient: violet -> purple -> magenta.
GRADIENT_STOPS = [
    (0.0, (139, 92, 246)),
    (0.6, (124, 43, 217)),
    (1.0, (176, 36, 158)),
]
# Soft top-left highlight (white, fading out).
HIGHLIGHT_CENTER = (0.3, 0.1)
HIGHLIGHT_RADIUS = 0.8
HIGHLIGHT_ALPHA = 0.3
# "T" whose stem ends in a download arrow. Shapes are filled and then
# outlined with GLYPH_OUTLINE so every corner comes out softly rounded.
GLYPH_BAR = (20, 20, 80, 34, 3)  # x0, y0, x1, y1, corner radius
GLYPH_STEM = (42.5, 30, 57.5, 64)
GLYPH_ARROW = [(28, 60), (72, 60), (50, 82)]
GLYPH_OUTLINE = 4
SHADOW_OFFSET_Y = 2
SHADOW_BLUR = 2
SHADOW_RGBA = (42, 6, 64, 115)
# Render big, then downsample: Pillow's polygons are not anti-aliased.
SUPERSAMPLE = 4
GRADIENT_RES = 256


ICONSET_SIZES = {
    "icon_16x16.png": 16,
    "icon_16x16@2x.png": 32,
    "icon_32x32.png": 32,
    "icon_32x32@2x.png": 64,
    "icon_128x128.png": 128,
    "icon_128x128@2x.png": 256,
    "icon_256x256.png": 256,
    "icon_256x256@2x.png": 512,
    "icon_512x512.png": 512,
    "icon_512x512@2x.png": 1024,
}


def lerp_color(stops: list[tuple[float, tuple[int, int, int]]], t: float) -> tuple[int, int, int]:
    t = min(1.0, max(0.0, t))
    for (t0, c0), (t1, c1) in zip(stops, stops[1:]):
        if t <= t1:
            k = 0.0 if t1 == t0 else (t - t0) / (t1 - t0)
            return tuple(round(a + (b - a) * k) for a, b in zip(c0, c1))
    return stops[-1][1]


def background(size: int) -> Image.Image:
    res = GRADIENT_RES
    grad = Image.new("RGB", (res, res))
    grad.putdata(
        [lerp_color(GRADIENT_STOPS, (x + y) / (2 * (res - 1))) for y in range(res) for x in range(res)]
    )
    img = grad.resize((size, size), Image.Resampling.BICUBIC).convert("RGBA")

    cx, cy = HIGHLIGHT_CENTER
    alpha = Image.new("L", (res, res))
    alpha.putdata(
        [
            round(255 * HIGHLIGHT_ALPHA * max(0.0, 1 - ((x / res - cx) ** 2 + (y / res - cy) ** 2) ** 0.5 / HIGHLIGHT_RADIUS))
            for y in range(res)
            for x in range(res)
        ]
    )
    white = Image.new("RGBA", (size, size), (255, 255, 255, 255))
    white.putalpha(alpha.resize((size, size), Image.Resampling.BICUBIC))
    return Image.alpha_composite(img, white)


def glyph_mask(size: int) -> Image.Image:
    u = size / GRID
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    w = GLYPH_OUTLINE * u
    r = w / 2

    x0, y0, x1, y1, radius = GLYPH_BAR
    draw.rounded_rectangle(
        (x0 * u - r, y0 * u - r, x1 * u + r, y1 * u + r), radius=(radius * u + r), fill=255
    )
    sx0, sy0, sx1, sy1 = GLYPH_STEM
    draw.rectangle((sx0 * u - r, sy0 * u - r, sx1 * u + r, sy1 * u + r), fill=255)

    pts = [(x * u, y * u) for x, y in GLYPH_ARROW]
    draw.polygon(pts, fill=255)
    # Round-joined outline: a thick quad along each edge plus a disc per corner
    # (Pillow's wide-line joins leave notches at sharp angles).
    for (ax, ay), (bx, by) in zip(pts, pts[1:] + pts[:1]):
        length = ((bx - ax) ** 2 + (by - ay) ** 2) ** 0.5
        nx, ny = -(by - ay) / length * r, (bx - ax) / length * r
        draw.polygon([(ax + nx, ay + ny), (bx + nx, by + ny), (bx - nx, by - ny), (ax - nx, ay - ny)], fill=255)
    for x, y in pts:
        draw.ellipse((x - r, y - r, x + r, y + r), fill=255)
    return mask


def render_icon_bitmap(size: int) -> Image.Image:
    """App icon: white T-with-download-arrow on a violet/magenta gradient."""
    u = size / GRID
    img = background(size)
    mask = glyph_mask(size)

    shadow = Image.new("RGBA", (size, size), SHADOW_RGBA[:3] + (0,))
    shadow_alpha = Image.new("L", (size, size), 0)
    shadow_alpha.paste(mask, (0, round(SHADOW_OFFSET_Y * u)))
    shadow_alpha = shadow_alpha.filter(ImageFilter.GaussianBlur(SHADOW_BLUR * u))
    shadow.putalpha(shadow_alpha.point(lambda a: a * SHADOW_RGBA[3] // 255))
    img = Image.alpha_composite(img, shadow)

    glyph = Image.new("RGBA", (size, size), (255, 255, 255, 255))
    glyph.putalpha(mask)
    return Image.alpha_composite(img, glyph)


def render_icon(size: int) -> Image.Image:
    return render_icon_bitmap(size * SUPERSAMPLE).resize((size, size), Image.Resampling.LANCZOS)


# .torrent document icon: white page with a folded corner, the app icon in the
# middle and a "TORRENT" label. Coordinates are on a 1024 canvas.
DOC_PAGE = (152, 64, 872, 960)
DOC_PAGE_RADIUS = 44
DOC_FOLD = 200
DOC_APP_ICON = 400
DOC_APP_ICON_RADIUS = 0.225
DOC_LABEL = "TORRENT"
DOC_LABEL_RGB = (108, 40, 200)
DOC_LABEL_FONTS = [
    ("/System/Library/Fonts/SFNS.ttf", 0),
    ("/System/Library/Fonts/HelveticaNeue.ttc", 1),
    ("/System/Library/Fonts/Helvetica.ttc", 1),
    ("/usr/share/fonts/opentype/inter/InterDisplay-Bold.otf", 0),
    ("/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf", 0),
]


def label_font(px: int) -> ImageFont.FreeTypeFont | ImageFont.ImageFont:
    for path, index in DOC_LABEL_FONTS:
        if Path(path).exists():
            font = ImageFont.truetype(path, size=px, index=index)
            try:
                font.set_variation_by_name("Bold")
            except (OSError, ValueError, AttributeError):
                pass
            return font
    return ImageFont.load_default()


def page_mask(size: int, k: float) -> Image.Image:
    x0, y0, x1, y1 = (v * k for v in DOC_PAGE)
    fold = DOC_FOLD * k
    mask = Image.new("L", (size, size), 0)
    draw = ImageDraw.Draw(mask)
    draw.rounded_rectangle((x0, y0, x1, y1), radius=DOC_PAGE_RADIUS * k, fill=255)
    # Cut the top-right corner off along the fold line.
    draw.polygon([(x1 - fold, y0 - 1), (x1 + 1, y0 - 1), (x1 + 1, y0 + fold)], fill=0)
    return mask


def render_document_bitmap(size: int, with_label: bool) -> Image.Image:
    k = size / SIZE
    x0, y0, x1, y1 = (v * k for v in DOC_PAGE)
    fold = DOC_FOLD * k
    img = Image.new("RGBA", (size, size), (0, 0, 0, 0))

    mask = page_mask(size, k)
    shadow = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    shadow_alpha = Image.new("L", (size, size), 0)
    shadow_alpha.paste(mask, (0, round(10 * k)))
    shadow.putalpha(shadow_alpha.filter(ImageFilter.GaussianBlur(14 * k)).point(lambda a: a * 70 // 255))
    img = Image.alpha_composite(img, shadow)

    page = Image.new("RGBA", (size, size), (255, 255, 255, 255))
    page.putalpha(mask)
    img = Image.alpha_composite(img, page)

    draw = ImageDraw.Draw(img)
    draw.polygon([(x1 - fold, y0), (x1 - fold, y0 + fold), (x1, y0 + fold)], fill=(226, 220, 236, 255))

    icon_px = DOC_APP_ICON * k if with_label else DOC_APP_ICON * k * 1.25
    icon_px = round(icon_px)
    icon = render_icon(icon_px)
    rounded = Image.new("L", (icon_px, icon_px), 0)
    ImageDraw.Draw(rounded).rounded_rectangle(
        (0, 0, icon_px - 1, icon_px - 1), radius=icon_px * DOC_APP_ICON_RADIUS, fill=255
    )
    icon.putalpha(rounded)
    cx = (x0 + x1) / 2
    cy = (y0 + y1) / 2 - (40 * k if with_label else 0)
    img.alpha_composite(icon, (round(cx - icon_px / 2), round(cy - icon_px / 2)))

    if with_label:
        font = label_font(round(90 * k))
        ImageDraw.Draw(img).text(
            (cx, y1 - 150 * k), DOC_LABEL, font=font, fill=(*DOC_LABEL_RGB, 255), anchor="mm"
        )
    return img


def render_document(size: int) -> Image.Image:
    with_label = size >= 128
    return render_document_bitmap(size * SUPERSAMPLE, with_label).resize(
        (size, size), Image.Resampling.LANCZOS
    )


def write_document_icon() -> None:
    render_document(SIZE).save(DOC_PNG)
    DOC_ICONSET.mkdir(parents=True, exist_ok=True)
    for child in DOC_ICONSET.iterdir():
        child.unlink()
    for name, dim in ICONSET_SIZES.items():
        render_document(dim).save(DOC_ICONSET / name)
    subprocess.run(["iconutil", "-c", "icns", str(DOC_ICONSET), "-o", str(DOC_ICNS)], check=True)


def extended_srgb(color: tuple[int, ...]) -> str:
    channels = [f"{channel / 255:.5f}" for channel in color[:3]]
    alpha = 1.0 if len(color) < 4 else color[3] / 255
    channels.append(f"{alpha:.5f}")
    return "extended-srgb:" + ",".join(channels)


def write_iconset() -> None:
    if ICONSET.exists():
        for child in ICONSET.iterdir():
            child.unlink()
    else:
        ICONSET.mkdir(parents=True)

    for name, dim in ICONSET_SIZES.items():
        render_icon(dim).save(ICONSET / name)


def build_icns() -> None:
    subprocess.run(["iconutil", "-c", "icns", str(ICONSET), "-o", str(ICNS)], check=True)


def write_icon_bundle() -> None:
    """Emit AppIcon.icon for macOS 26 Liquid Glass (full gradient + glyph bitmap)."""
    if ICON_BUNDLE.exists():
        for child in ICON_BUNDLE.rglob("*"):
            if child.is_file():
                child.unlink()
    else:
        ICON_BUNDLE.mkdir(parents=True)

    ICON_ASSETS.mkdir(parents=True, exist_ok=True)
    render_icon(SIZE).save(ICON_ASSETS / "icon.png")

    purple = extended_srgb(PURPLE_RGBA)
    icon_json = {
        "fill": {"automatic-gradient": purple},
        "fill-specializations": [
            {
                "appearance": "dark",
                "value": {"automatic-gradient": purple},
            },
            {
                "appearance": "tinted",
                "value": {"automatic-gradient": purple},
            },
        ],
        "groups": [
            {
                "layers": [
                    {
                        "blend-mode": "normal",
                        "glass": True,
                        "image-name": "icon.png",
                        "name": "icon",
                        "position": {
                            "scale": 1,
                            "translation-in-points": [0, 0],
                        },
                    }
                ],
                "shadow": {"kind": "neutral", "opacity": 0.35},
                "translucency": {"enabled": True, "value": 0.25},
            }
        ],
        "supported-platforms": {
            "circles": ["watchOS"],
            "squares": "shared",
        },
    }

    (ICON_BUNDLE / "icon.json").write_text(
        json.dumps(icon_json, indent=2) + "\n",
        encoding="utf-8",
    )


def write_web_assets() -> None:
    IMAGES.mkdir(parents=True, exist_ok=True)

    render_icon(SIZE).save(IMAGES / "app-icon.png")
    render_icon(180).save(IMAGES / "app-icon-180.png")
    render_icon(32).save(IMAGES / "app-icon-32.png")

    favicon_sizes = [16, 32, 48]
    favicon_images = [render_icon(dim) for dim in favicon_sizes]
    # Pillow only writes sizes up to the saved image's own, so save the largest
    # and hand it the hand-rendered smaller sizes.
    favicon_images[-1].save(
        STATIC / "favicon.ico",
        format="ICO",
        sizes=[(dim, dim) for dim in favicon_sizes],
        append_images=favicon_images[:-1],
    )


def compile_liquid_glass() -> bool:
    script = ROOT / "priv" / "scripts" / "macos" / "build-liquid-glass-icon.sh"
    if not script.exists():
        return False

    result = subprocess.run([str(script)], check=False)
    return result.returncode == 0


def main() -> int:
    render_icon(SIZE).save(MACOS / "AppIcon-1024.png")
    write_iconset()
    build_icns()
    write_icon_bundle()
    write_web_assets()
    write_document_icon()
    print(f"Generated {ICNS}")
    print(f"Generated {ICON_BUNDLE} (Liquid Glass)")
    print(f"Generated {IMAGES / 'app-icon.png'}")
    print(f"Generated {STATIC / 'favicon.ico'}")
    print(f"Generated {DOC_ICNS}")

    if compile_liquid_glass():
        print(f"Generated {MACOS / 'Assets.car'} (Liquid Glass)")
    else:
        print("Skipped Liquid Glass compile (run priv/scripts/macos/build-liquid-glass-icon.sh manually)")

    return 0


if __name__ == "__main__":
    sys.exit(main())
