"""Generates the 1024x1024 VAUD app icon (purple/black + white waveform).

Usage: python scripts/make_icon.py
Writes VAUD/Assets.xcassets/AppIcon.appiconset/icon-1024.png
"""
from pathlib import Path

import numpy as np
from PIL import Image, ImageDraw, ImageFilter

SIZE = 1024
OUT = Path(__file__).resolve().parent.parent / "VAUD" / "Assets.xcassets" / "AppIcon.appiconset" / "icon-1024.png"

PURPLE = (168, 85, 247)
PURPLE_DEEP = (109, 40, 217)
PURPLE_NIGHT = (38, 12, 72)


def radial_glow(size: int, center: tuple[float, float], radius: float, color: tuple[int, int, int], strength: float) -> np.ndarray:
    ys, xs = np.mgrid[0:size, 0:size].astype(np.float32)
    cx, cy = center[0] * size, center[1] * size
    dist = np.sqrt((xs - cx) ** 2 + (ys - cy) ** 2)
    falloff = np.clip(1.0 - dist / radius, 0.0, 1.0) ** 2.2
    alpha = falloff * strength
    layer = np.zeros((size, size, 4), dtype=np.float32)
    layer[..., 0] = color[0]
    layer[..., 1] = color[1]
    layer[..., 2] = color[2]
    layer[..., 3] = alpha * 255.0
    return layer


def main() -> None:
    # --- background: deep vertical gradient + purple glows -------------------
    base = np.zeros((SIZE, SIZE, 3), dtype=np.float32)
    top = np.array(PURPLE_NIGHT, dtype=np.float32)
    for y in range(SIZE):
        t = y / (SIZE - 1)
        base[y, :, :] = top * (1.0 - t) ** 1.6

    image = Image.fromarray(np.clip(base, 0, 255).astype(np.uint8), "RGB").convert("RGBA")

    for layer in (
        radial_glow(SIZE, (0.50, 0.46), 0.62 * SIZE, PURPLE, 0.55),
        radial_glow(SIZE, (0.18, 0.08), 0.50 * SIZE, PURPLE_DEEP, 0.45),
        radial_glow(SIZE, (0.86, 0.92), 0.46 * SIZE, PURPLE_DEEP, 0.30),
    ):
        image = Image.alpha_composite(image, Image.fromarray(np.clip(layer, 0, 255).astype(np.uint8), "RGBA"))

    # --- waveform bars -------------------------------------------------------
    amplitudes = [0.42, 0.72, 1.0, 0.72, 0.42]
    bar_width = 62
    gap = 40
    max_height = 400
    total_width = len(amplitudes) * bar_width + (len(amplitudes) - 1) * gap
    start_x = (SIZE - total_width) // 2
    center_y = SIZE // 2

    bars = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    draw = ImageDraw.Draw(bars)
    for index, amplitude in enumerate(amplitudes):
        h = int(max_height * amplitude)
        x0 = start_x + index * (bar_width + gap)
        y0 = center_y - h // 2
        draw.rounded_rectangle([x0, y0, x0 + bar_width - 1, y0 + h - 1], radius=bar_width // 2, fill=(255, 255, 255, 255))

    # purple glow under the bars
    glow = bars.filter(ImageFilter.GaussianBlur(radius=46))
    glow_arr = np.array(glow).astype(np.float32)
    purple_arr = np.zeros_like(glow_arr)
    purple_arr[..., 0], purple_arr[..., 1], purple_arr[..., 2] = PURPLE
    purple_arr[..., 3] = np.clip(glow_arr[..., 3] * 1.25, 0, 255)
    image = Image.alpha_composite(image, Image.fromarray(purple_arr.astype(np.uint8), "RGBA"))

    # soft dark shadow so the bars pop
    shadow = Image.new("RGBA", (SIZE, SIZE), (0, 0, 0, 0))
    shadow.paste((0, 0, 0, 150), (0, 0), bars.split()[3].filter(ImageFilter.GaussianBlur(radius=18)))
    image = Image.alpha_composite(image, shadow)

    image = Image.alpha_composite(image, bars)

    OUT.parent.mkdir(parents=True, exist_ok=True)
    image.convert("RGB").save(OUT, "PNG")
    print(f"wrote {OUT} ({OUT.stat().st_size} bytes)")


if __name__ == "__main__":
    main()
