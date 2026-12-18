"""Build Android launcher resources from the approved Grsai icon master.

The master stays untouched. Legacy icons are rounded crops of the artwork;
adaptive layers separate the cream bowl/steam from the vermilion paper.
Requires Python 3 with Pillow and numpy.
"""

from __future__ import annotations

from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter


APP_ROOT = Path(__file__).resolve().parents[1]
MASTER = APP_ROOT / "assets" / "branding" / "app_icon_master.png"
RES = APP_ROOT / "android" / "app" / "src" / "main" / "res"

LEGACY_SIZES = {
    "mipmap-mdpi": 48,
    "mipmap-hdpi": 72,
    "mipmap-xhdpi": 96,
    "mipmap-xxhdpi": 144,
    "mipmap-xxxhdpi": 192,
}
ADAPTIVE_VIEWPORT = 432  # 108dp at xxxhdpi
SYMBOL_HEIGHT = 252  # 63dp; leaves room for every adaptive mask


def _resize_channel(channel: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    image = Image.fromarray(channel.astype(np.float32), mode="F")
    return np.asarray(image.resize(size, Image.Resampling.LANCZOS))


def _resize_rgba(rgba: np.ndarray, size: tuple[int, int]) -> np.ndarray:
    """Resize straight-alpha RGBA in premultiplied space, then unpremultiply."""
    rgb = rgba[..., :3].astype(np.float32) / 255.0
    alpha = rgba[..., 3].astype(np.float32) / 255.0
    out = np.zeros((size[1], size[0], 4), dtype=np.float32)
    out[..., 3] = np.clip(_resize_channel(alpha, size), 0.0, 1.0)
    premultiplied = rgb * alpha[..., None]
    for channel in range(3):
        value = _resize_channel(premultiplied[..., channel], size)
        out[..., channel] = np.divide(
            value,
            np.maximum(out[..., 3], 1e-6),
        )
    out = np.clip(out, 0.0, 1.0)
    # Keep transparent pixels cream instead of black so a launcher that
    # resamples the layer cannot pull dark fringes into the silhouette.
    out[out[..., 3] <= 1e-6, :3] = np.array([253, 227, 177]) / 255.0
    return out * 255.0


def _extract_symbol(master: Image.Image) -> np.ndarray:
    """Separate the cream artwork from the orange background.

    Green gives the antialiased coverage, but warm paper grain can also have
    a little green. Requiring blue as well removes those isolated warm
    highlights: without it they pulled the bounding box far to the right and
    made the real bowl sit visibly left of center in the adaptive icon.
    """
    source = np.asarray(master.convert("RGB")).astype(np.float32)
    green = source[..., 1]
    blue = source[..., 2]
    cream_pixels = (green > 65.0) & (blue > 45.0)
    alpha = np.clip((green - 56.0) / (190.0 - 56.0), 0.0, 1.0)
    alpha = np.where(cream_pixels, alpha, 0.0)
    cream = np.array([253.0, 227.0, 177.0], dtype=np.float32)
    rgb = source.copy()
    edge = (alpha > 0.0) & (alpha < 0.995)
    rgb[edge] = cream
    rgb[alpha == 0.0] = cream
    rgba = np.dstack([rgb, alpha * 255.0])
    ys, xs = np.where(cream_pixels)
    x0, x1 = int(xs.min()), int(xs.max()) + 1
    y0, y1 = int(ys.min()), int(ys.max()) + 1
    return rgba[y0:y1, x0:x1]


def _build_foreground(master: Image.Image) -> Image.Image:
    symbol = _extract_symbol(master)
    height = SYMBOL_HEIGHT
    width = round(symbol.shape[1] * height / symbol.shape[0])
    resized = _resize_rgba(symbol, (width, height))
    layer = np.zeros((ADAPTIVE_VIEWPORT, ADAPTIVE_VIEWPORT, 4), dtype=np.uint8)
    # A cream RGB under fully transparent pixels avoids dark fringes if a
    # launcher resamples the layer again.
    layer[..., :3] = (253, 227, 177)
    left = (ADAPTIVE_VIEWPORT - width) // 2
    top = (ADAPTIVE_VIEWPORT - height) // 2
    layer[top : top + height, left : left + width] = np.clip(
        resized + 0.5, 0, 255
    ).astype(np.uint8)
    return Image.fromarray(layer, mode="RGBA")


def _build_background(master: Image.Image) -> Image.Image:
    """Keep the master paper texture; softly fill behind the removed bowl."""
    viewport = (ADAPTIVE_VIEWPORT, ADAPTIVE_VIEWPORT)
    original = master.convert("RGB")
    source = np.asarray(original).astype(np.float32)
    # Exclude the silhouette plus a small neighbourhood. Mixing cream edge
    # pixels into the lower layer would leave a ghost outline around the bowl.
    foreground = Image.fromarray(
        ((source[..., 1] > 70) * 255).astype(np.uint8), "L"
    ).filter(ImageFilter.MaxFilter(11))
    background_mask = Image.eval(foreground, lambda value: 255 - value)
    weight = np.asarray(background_mask).astype(np.float32) / 255.0
    # Area-average only real paper pixels; there is no ringing at the edge.
    premultiplied = Image.fromarray(
        np.clip(source * weight[..., None] + 0.5, 0, 255).astype(np.uint8), "RGB"
    ).resize(viewport, Image.Resampling.BOX)
    weights = np.asarray(
        background_mask.resize(viewport, Image.Resampling.BOX)
    ).astype(np.float32) / 255.0
    reliable = weights > 0.05
    averaged = np.asarray(premultiplied).astype(np.float32)
    output = np.zeros((ADAPTIVE_VIEWPORT, ADAPTIVE_VIEWPORT, 3), dtype=np.float32)
    output[reliable] = averaged[reliable] / weights[reliable][:, None]
    known_rgb = Image.fromarray(
        np.clip(output + 0.5, 0, 255).astype(np.uint8), "RGB"
    )
    known_alpha = Image.fromarray((reliable * 255).astype(np.uint8), "L")
    remaining = ~reliable
    # Normalized Gaussian interpolation fills progressively wider gaps. Only
    # pixels hidden under the removed bowl are synthesized; the paper seen
    # through the heart and around the symbol is the approved texture.
    # Require a substantial share of nearby paper before trusting a blurred
    # value: dividing by a near-zero weight amplifies 8-bit rounding into
    # visible rings around the filled area.
    for sigma in (4, 8, 16, 32, 64, 128, 256, 512):
        blurred_rgb = np.asarray(
            known_rgb.filter(ImageFilter.GaussianBlur(sigma))
        ).astype(np.float32)
        blurred_alpha = (
            np.asarray(known_alpha.filter(ImageFilter.GaussianBlur(sigma)))
            .astype(np.float32)
            / 255.0
        )
        usable = remaining & (blurred_alpha > 0.2)
        output[usable] = blurred_rgb[usable] / blurred_alpha[usable][:, None]
        remaining[usable] = False
    if bool(remaining.any()):
        raise RuntimeError("Background interpolation left uncovered pixels")
    return Image.fromarray(np.clip(output + 0.5, 0, 255).astype(np.uint8), "RGB")


def _build_legacy(master: Image.Image, size: int) -> Image.Image:
    large = 1024
    artwork = master.convert("RGB").resize(
        (large, large), Image.Resampling.LANCZOS
    ).convert("RGBA")
    mask = Image.new("L", (large, large), 0)
    ImageDraw.Draw(mask).rounded_rectangle(
        (0, 0, large - 1, large - 1), radius=round(large * 0.225), fill=255
    )
    artwork.putalpha(mask)
    return artwork.resize((size, size), Image.Resampling.LANCZOS)


def main() -> None:
    master = Image.open(MASTER).convert("RGB")
    if master.size != (1254, 1254):
        raise ValueError(f"Unexpected icon master size: {master.size}")

    for folder, size in LEGACY_SIZES.items():
        destination = RES / folder
        destination.mkdir(parents=True, exist_ok=True)
        _build_legacy(master, size).save(
            destination / "ic_launcher.png", format="PNG", optimize=True
        )

    drawable = RES / "drawable-xxxhdpi"
    drawable.mkdir(parents=True, exist_ok=True)
    _build_foreground(master).save(
        drawable / "ic_launcher_foreground.png", format="PNG", optimize=True
    )
    _build_background(master).save(
        drawable / "ic_launcher_background.png", format="PNG", optimize=True
    )

    adaptive = RES / "mipmap-anydpi-v26"
    adaptive.mkdir(parents=True, exist_ok=True)
    (adaptive / "ic_launcher.xml").write_text(
        '<?xml version="1.0" encoding="utf-8"?>\n'
        '<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
        '    <background android:drawable="@drawable/ic_launcher_background" />\n'
        '    <foreground android:drawable="@drawable/ic_launcher_foreground" />\n'
        "</adaptive-icon>\n",
        encoding="utf-8",
    )
    print("Launcher icons generated from", MASTER)


if __name__ == "__main__":
    main()
