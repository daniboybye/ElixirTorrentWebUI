#!/usr/bin/env python3
"""Generate ElixirTorrent icons (CLI only — no Icon Composer GUI required)."""

from __future__ import annotations

import json
import subprocess
import sys
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter

ROOT = Path(__file__).resolve().parents[3]
MACOS = ROOT / "priv" / "macos"
STATIC = ROOT / "priv" / "static"
IMAGES = STATIC / "images"
ICONSET = MACOS / "AppIcon.iconset"
ICNS = MACOS / "AppIcon.icns"
ICON_BUNDLE = MACOS / "AppIcon.icon"
ICON_ASSETS = ICON_BUNDLE / "Assets"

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

    mapping = {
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

    for name, dim in mapping.items():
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
    print(f"Generated {ICNS}")
    print(f"Generated {ICON_BUNDLE} (Liquid Glass)")
    print(f"Generated {IMAGES / 'app-icon.png'}")
    print(f"Generated {STATIC / 'favicon.ico'}")

    if compile_liquid_glass():
        print(f"Generated {MACOS / 'Assets.car'} (Liquid Glass)")
    else:
        print("Skipped Liquid Glass compile (run priv/scripts/macos/build-liquid-glass-icon.sh manually)")

    return 0


if __name__ == "__main__":
    sys.exit(main())
