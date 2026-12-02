# Copyright (c) 2026 [LEGAL OWNER NAME]. All rights reserved. See LICENSE.md.
"""Builds every app icon from the owner's artwork (development tool, not shipped).

Only the central "R + chain" mark is used. The Android, Windows and Apple logos that
appear around it in the artwork are other companies' trademarks and are NOT used.

Run from the repository root:  python3 tools/icons/make_icons.py
Needs: Pillow and numpy.
"""
import json
import os
import sys

import numpy as np
from PIL import Image, ImageDraw, ImageFont

ROOT = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
SRC = os.path.join(ROOT, "assets", "icons", "source", "original-art.png")
OUT = os.path.join(ROOT, "assets", "icons")
BRAND = os.path.join(ROOT, "app", "assets", "brand")
GLYPH_BOX = (485, 445, 780, 735)  # the R + chain mark inside the artwork (pixels)
BG_A, BG_B = (9, 20, 58), (20, 52, 128)  # deep navy gradient used behind the mark
FONT = "/usr/share/fonts/truetype/dejavu/DejaVuSans-Bold.ttf"


def smoothstep(x, lo, hi):
    t = np.clip((x - lo) / (hi - lo), 0.0, 1.0)
    return t * t * (3 - 2 * t)


def largest_component(mask):
    """Boolean mask -> float mask (1.0 inside every shape bigger than 2% of the largest, plus a soft rim)."""
    h, w = mask.shape
    label = np.zeros((h, w), np.int32)
    sizes = {}
    current = 0
    for y in range(h):
        for x in range(w):
            if mask[y, x] and label[y, x] == 0:
                current += 1
                stack = [(y, x)]
                label[y, x] = current
                n = 0
                while stack:
                    cy, cx = stack.pop()
                    n += 1
                    for dy in (-1, 0, 1):
                        for dx in (-1, 0, 1):
                            ny, nx = cy + dy, cx + dx
                            if 0 <= ny < h and 0 <= nx < w and mask[ny, nx] and label[ny, nx] == 0:
                                label[ny, nx] = current
                                stack.append((ny, nx))
                sizes[current] = n
    biggest = max(sizes.values())
    keep = [k for k, v in sizes.items() if v >= 0.02 * biggest]  # the R and the chain links, not specks
    core = np.isin(label, keep).astype(np.float32)
    # grow by 2 pixels so the soft anti-aliased edge of the kept shape survives
    grown = core.copy()
    for _ in range(2):
        padded = np.pad(grown, 1)
        grown = np.maximum.reduce([padded[1 + dy:1 + dy + h, 1 + dx:1 + dx + w] for dy in (-1, 0, 1) for dx in (-1, 0, 1)])
    return grown


def extract_glyph():
    """Cut the mark out of its dark tile: pixels far from the tile colour become opaque."""
    art = Image.open(SRC).convert("RGB").crop(GLYPH_BOX)
    a = np.asarray(art).astype(np.float32)
    ring = np.concatenate([a[:6].reshape(-1, 3), a[-6:].reshape(-1, 3), a[:, :6].reshape(-1, 3), a[:, -6:].reshape(-1, 3)])
    bg = np.median(ring, axis=0)
    dist = np.sqrt(((a - bg) ** 2).sum(axis=2))
    alpha = smoothstep(dist, 80.0, 130.0)
    rgba = np.dstack([a, alpha * 255.0]).astype(np.uint8)
    keep = largest_component(alpha > 0.12)
    rgba[..., 3] = (rgba[..., 3] * keep).astype(np.uint8)
    img = Image.fromarray(rgba, "RGBA")
    bbox = img.getchannel("A").point(lambda v: 255 if v > 24 else 0).getbbox()
    return img.crop(bbox)


GLYPH = extract_glyph()


def gradient(size):
    w, h = size if isinstance(size, tuple) else (size, size)
    y, x = np.mgrid[0:h, 0:w].astype(np.float32)
    t = (x / max(w - 1, 1) * 0.35 + y / max(h - 1, 1) * 0.65)[..., None]
    a, b = np.array(BG_A, np.float32), np.array(BG_B, np.float32)
    rgb = a + (b - a) * t
    cx, cy = w * 0.5, h * 0.55  # soft glow behind the mark
    d = np.sqrt((x - cx) ** 2 + (y - cy) ** 2) / (0.5 * max(w, h))
    glow = np.clip(1.0 - d, 0, 1)[..., None] ** 2 * 38.0
    rgb = np.clip(rgb + glow * np.array([0.1, 0.55, 1.0], np.float32), 0, 255)
    return Image.fromarray(rgb.astype(np.uint8), "RGB")


def place(glyph, canvas_size, scale):
    """Glyph centred on a transparent square canvas; its largest side = scale * canvas."""
    w, h = glyph.size
    k = scale * canvas_size / max(w, h)
    g = glyph.resize((max(1, round(w * k)), max(1, round(h * k))), Image.LANCZOS)
    canvas = Image.new("RGBA", (canvas_size, canvas_size), (0, 0, 0, 0))
    canvas.alpha_composite(g, ((canvas_size - g.width) // 2, (canvas_size - g.height) // 2))
    return canvas


def full_icon(size, scale=0.62):
    base = gradient(size).convert("RGBA")
    base.alpha_composite(place(GLYPH, size, scale))
    return base


def white_silhouette(canvas):
    a = canvas.getchannel("A")
    out = Image.new("RGBA", canvas.size, (255, 255, 255, 0))
    out.putalpha(a)
    return out


def rounded(img, radius_frac=0.22):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, img.width - 1, img.height - 1), radius=int(img.width * radius_frac), fill=255)
    out = img.convert("RGBA")
    out.putalpha(mask)
    return out


def circle(img):
    mask = Image.new("L", img.size, 0)
    ImageDraw.Draw(mask).ellipse((0, 0, img.width - 1, img.height - 1), fill=255)
    out = img.convert("RGBA")
    out.putalpha(mask)
    return out


def save(img, *parts):
    path = os.path.join(OUT, *parts)
    os.makedirs(os.path.dirname(path), exist_ok=True)
    img.save(path)
    return path


def font(size):
    try:
        return ImageFont.truetype(FONT, size)
    except OSError:
        return ImageFont.load_default(size=size)


MASTER = full_icon(1024)
made = []

# ---- brand assets for the in-app splash screen and mark
os.makedirs(BRAND, exist_ok=True)
mark = place(GLYPH, 512, 0.92)
mark.save(os.path.join(BRAND, "logo-mark.png"))
mark.save(os.path.join(OUT, "source", "logo-mark-512.png"))
full_icon(512).save(os.path.join(BRAND, "logo-full.png"))

# ---- Android: legacy, round, adaptive layers, monochrome, notification
DENS = {"mdpi": 1.0, "hdpi": 1.5, "xhdpi": 2.0, "xxhdpi": 3.0, "xxxhdpi": 4.0}
for d, m in DENS.items():
    launcher = round(48 * m)
    made.append(save(rounded(full_icon(launcher * 2, 0.64).resize((launcher, launcher), Image.LANCZOS)), "android", "res", f"mipmap-{d}", "ic_launcher.png"))
    made.append(save(circle(full_icon(launcher * 2, 0.60).resize((launcher, launcher), Image.LANCZOS)), "android", "res", f"mipmap-{d}", "ic_launcher_round.png"))
    layer = round(108 * m)
    made.append(save(gradient(layer).convert("RGBA"), "android", "res", f"mipmap-{d}", "ic_launcher_background.png"))
    fg = place(GLYPH, layer * 2, 0.50).resize((layer, layer), Image.LANCZOS)
    made.append(save(fg, "android", "res", f"mipmap-{d}", "ic_launcher_foreground.png"))
    made.append(save(white_silhouette(fg), "android", "res", f"mipmap-{d}", "ic_launcher_monochrome.png"))
    note = round(24 * m)
    made.append(save(white_silhouette(place(GLYPH, note * 4, 0.92)).resize((note, note), Image.LANCZOS), "android", "res", f"drawable-{d}", "ic_stat_notify.png"))
ADAPTIVE = ('<?xml version="1.0" encoding="utf-8"?>\n<adaptive-icon xmlns:android="http://schemas.android.com/apk/res/android">\n'
            '    <background android:drawable="@mipmap/ic_launcher_background"/>\n'
            '    <foreground android:drawable="@mipmap/ic_launcher_foreground"/>\n'
            '    <monochrome android:drawable="@mipmap/ic_launcher_monochrome"/>\n</adaptive-icon>\n')
for name in ("ic_launcher.xml", "ic_launcher_round.xml"):
    p = os.path.join(OUT, "android", "res", "mipmap-anydpi-v26", name)
    os.makedirs(os.path.dirname(p), exist_ok=True)
    open(p, "w", encoding="utf-8").write(ADAPTIVE)
    made.append(p)

# ---- Android TV banner (xhdpi 320x180) and wide store graphics
def banner(w, h, text_size, tag_size, glyph_scale):
    img = gradient((w, h)).convert("RGBA")
    g = place(GLYPH, h, glyph_scale)
    img.alpha_composite(g, (int(h * 0.12), 0))
    d = ImageDraw.Draw(img)
    x = int(h * 0.12) + h
    room = w - x - int(h * 0.10)
    name, tag = "RemoteLinkDesk", "Connect \u00b7 Control \u00b7 Anywhere"
    while text_size > 8 and font(text_size).getlength(name) > room:
        text_size -= 1
    while tag_size > 6 and font(tag_size).getlength(tag) > room:
        tag_size -= 1
    d.text((x, int(h * 0.30)), name, font=font(text_size), fill=(255, 255, 255, 255))
    d.text((x, int(h * 0.30) + text_size + int(h * 0.05)), tag, font=font(tag_size), fill=(120, 200, 255, 255))
    return img.convert("RGB")

made.append(save(banner(320, 180, 24, 12, 0.62), "tv", "banner-xhdpi-320x180.png"))
made.append(save(banner(1024, 500, 76, 36, 0.62), "store", "play-feature-graphic-1024x500.png"))
made.append(save(full_icon(512, 0.62).convert("RGB"), "store", "play-icon-512.png"))
made.append(save(full_icon(1024, 0.62).convert("RGB"), "store", "appstore-icon-1024.png"))

# ---- iOS (opaque squares; the system rounds the corners)
IOS = [("iphone", 20, 2), ("iphone", 20, 3), ("iphone", 29, 2), ("iphone", 29, 3), ("iphone", 40, 2), ("iphone", 40, 3),
       ("iphone", 60, 2), ("iphone", 60, 3), ("ipad", 20, 1), ("ipad", 20, 2), ("ipad", 29, 1), ("ipad", 29, 2),
       ("ipad", 40, 1), ("ipad", 40, 2), ("ipad", 76, 1), ("ipad", 76, 2), ("ipad", 83.5, 2), ("ios-marketing", 1024, 1)]
images, seen = [], set()
for idiom, pt, scale in IOS:
    label = f"{pt:g}"
    fname = f"Icon-App-{label}x{label}@{scale}x.png"
    px = round(pt * scale)
    if fname not in seen:
        seen.add(fname)
        made.append(save(full_icon(px * 2 if px < 512 else px, 0.62).convert("RGB").resize((px, px), Image.LANCZOS), "ios", "AppIcon.appiconset", fname))
    images.append({"size": f"{label}x{label}", "idiom": idiom, "filename": fname, "scale": f"{scale}x"})
p = os.path.join(OUT, "ios", "AppIcon.appiconset", "Contents.json")
open(p, "w", encoding="utf-8").write(json.dumps({"images": images, "info": {"version": 1, "author": "xcode"}}, indent=2) + "\n")
made.append(p)

# ---- macOS (rounded square with the usual margin) and Windows / Linux
def mac_icon(px):
    inner = round(px * 0.82)
    tile = rounded(full_icon(inner * 2, 0.62).resize((inner, inner), Image.LANCZOS), 0.2237)
    canvas = Image.new("RGBA", (px, px), (0, 0, 0, 0))
    canvas.alpha_composite(tile, ((px - inner) // 2, (px - inner) // 2))
    return canvas

mac_images = []
for pt, scale in [(16, 1), (16, 2), (32, 1), (32, 2), (128, 1), (128, 2), (256, 1), (256, 2), (512, 1), (512, 2)]:
    px = pt * scale
    fname = f"app_icon_{px}.png"
    p = os.path.join(OUT, "macos", "AppIcon.appiconset", fname)
    if not os.path.exists(p):
        made.append(save(mac_icon(px), "macos", "AppIcon.appiconset", fname))
    mac_images.append({"size": f"{pt}x{pt}", "idiom": "mac", "filename": fname, "scale": f"{scale}x"})
p = os.path.join(OUT, "macos", "AppIcon.appiconset", "Contents.json")
open(p, "w", encoding="utf-8").write(json.dumps({"images": mac_images, "info": {"version": 1, "author": "xcode"}}, indent=2) + "\n")
made.append(p)

win = rounded(full_icon(512, 0.64), 0.2)
ico_path = os.path.join(OUT, "windows", "app_icon.ico")
os.makedirs(os.path.dirname(ico_path), exist_ok=True)
win.save(ico_path, sizes=[(16, 16), (24, 24), (32, 32), (48, 48), (64, 64), (128, 128), (256, 256)])
made.append(ico_path)
for px in (16, 24, 32, 48, 64, 128, 256, 512):
    made.append(save(win.resize((px, px), Image.LANCZOS), "linux", f"remote_link_desk_{px}.png"))

print(f"{len(made)} files written under assets/icons and app/assets/brand")
