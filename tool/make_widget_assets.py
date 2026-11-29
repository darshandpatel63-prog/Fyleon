#!/usr/bin/env python3
"""Session 25: pictures for the four home-screen widgets (Video, Gallery, Music, Voice Recorder).

Every symbol carries the Fyleon logo (assets/icon/icon.png), like the GPS Camera symbol:
  video    = screen with the logo in the middle + play badge
  gallery  = photo frame, the logo is the sun, mountains below
  music    = record disc with the logo as the label + note badge
  recorder = microphone, the logo sits in the capsule + red record dot

Writes:
  assets/icon/widget_<name>.png                                   512 px (in-app tiles / buttons)
  tool/templates/widgets/res/drawable-nodpi/ic_widget_<name>.png  256 px (widget picture)
  tool/templates/widgets/res/drawable-nodpi/widget_<name>_preview.png  420x180 (widget picker card)
The GPS Camera widget files are NOT touched.
Run:  python3 tool/make_widget_assets.py   (needs Pillow). Results are committed; run again only if the logo changes.
"""
from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
LOGO = Image.open(ROOT / "assets/icon/icon.png").convert("RGBA")
SS = 4  # supersampling

WHITE = (255, 255, 255, 255)
SHADE = (30, 27, 75, 70)

# name -> (title, subtitle, gradient start, gradient end)
WIDGETS = {
    "video": ("Videos", "Fyleon", (234, 88, 12), (245, 158, 11)),
    "gallery": ("Gallery", "Fyleon", (219, 39, 119), (124, 58, 237)),
    "music": ("Music", "Fyleon", (147, 51, 234), (79, 70, 229)),
    "recorder": ("Voice Recorder", "Fyleon", (220, 38, 38), (244, 63, 94)),
}


def circle_mask(size):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).ellipse((0, 0, size - 1, size - 1), fill=255)
    return m


def paste_logo(img, cx, cy, r_logo, ring=None, r_ring=None):
    """Round Fyleon logo centred on (cx, cy); optional coloured ring + white ring behind it."""
    d = ImageDraw.Draw(img)
    if ring is not None and r_ring:
        d.ellipse((cx - r_ring, cy - r_ring, cx + r_ring, cy + r_ring), fill=ring)
    logo = LOGO.resize((r_logo * 2, r_logo * 2), Image.LANCZOS)
    logo.putalpha(circle_mask(r_logo * 2))
    img.alpha_composite(logo, (cx - r_logo, cy - r_logo))


def shadow_of(draw_fn, big):
    sh = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    draw_fn(ImageDraw.Draw(sh))
    return sh.filter(ImageFilter.GaussianBlur(big * 0.015))


def badge(img, cx, cy, r, fill, glyph):
    d = ImageDraw.Draw(img)
    d.ellipse((cx - r - r // 8, cy - r - r // 8, cx + r + r // 8, cy + r + r // 8), fill=WHITE)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=fill)
    glyph(d, cx, cy, r)


def video_symbol(size=512):
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    x0, y0, x1, y1 = int(big * 0.08), int(big * 0.22), int(big * 0.92), int(big * 0.80)
    img.alpha_composite(shadow_of(lambda d: d.rounded_rectangle((x0, y0 + big * 0.02, x1, y1 + big * 0.02), radius=int(big * 0.10), fill=SHADE), big))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((x0, y0, x1, y1), radius=int(big * 0.10), fill=WHITE)
    # film perforation along top and bottom edge
    hole = int(big * 0.022)
    for i in range(8):
        x = int(big * 0.14) + i * int(big * 0.09)
        for y in (int(big * 0.265), int(big * 0.745)):
            if y > big * 0.5 and x > big * 0.66:
                continue  # the play badge sits there
            d.rounded_rectangle((x, y - hole, x + hole * 2, y + hole), radius=hole // 2, fill=(199, 210, 254, 255))
    cx, cy = big // 2, int(big * 0.51)
    paste_logo(img, cx, cy, int(big * 0.165), ring=(49, 46, 129, 255), r_ring=int(big * 0.205))

    def play(dd, bx, by, r):
        dd.polygon([(bx - r * 0.28, by - r * 0.42), (bx - r * 0.28, by + r * 0.42), (bx + r * 0.48, by)], fill=WHITE)

    badge(img, int(big * 0.80), int(big * 0.72), int(big * 0.095), (234, 88, 12, 255), play)
    return img.resize((size, size), Image.LANCZOS)


def gallery_symbol(size=512):
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    x0, y0, x1, y1 = int(big * 0.08), int(big * 0.14), int(big * 0.92), int(big * 0.86)
    img.alpha_composite(shadow_of(lambda d: d.rounded_rectangle((x0, y0 + big * 0.02, x1, y1 + big * 0.02), radius=int(big * 0.11), fill=SHADE), big))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle((x0, y0, x1, y1), radius=int(big * 0.11), fill=WHITE)
    # picture area with clipped mountains
    px0, py0, px1, py1 = int(big * 0.15), int(big * 0.21), int(big * 0.85), int(big * 0.79)
    pic = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    pd = ImageDraw.Draw(pic)
    pd.rectangle((px0, py0, px1, py1), fill=(224, 231, 255, 255))
    pd.polygon([(px0, py1), (int(big * 0.40), int(big * 0.47)), (int(big * 0.58), py1)], fill=(129, 140, 248, 255))
    pd.polygon([(int(big * 0.36), py1), (int(big * 0.62), int(big * 0.40)), (px1, py1)], fill=(79, 70, 229, 255))
    pd.polygon([(int(big * 0.60), py1), (int(big * 0.76), int(big * 0.57)), (px1, py1)], fill=(49, 46, 129, 255))
    mask = Image.new("L", (big, big), 0)
    ImageDraw.Draw(mask).rounded_rectangle((px0, py0, px1, py1), radius=int(big * 0.06), fill=255)
    img.paste(pic, (0, 0), mask)
    # the Fyleon logo is the sun
    paste_logo(img, int(big * 0.67), int(big * 0.36), int(big * 0.105), ring=(255, 255, 255, 255), r_ring=int(big * 0.125))
    return img.resize((size, size), Image.LANCZOS)


def music_symbol(size=512):
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    cx, cy, r = int(big * 0.47), int(big * 0.55), int(big * 0.38)
    img.alpha_composite(shadow_of(lambda d: d.ellipse((cx - r, cy - r + big * 0.02, cx + r, cy + r + big * 0.02), fill=SHADE), big))
    d = ImageDraw.Draw(img)
    d.ellipse((cx - r, cy - r, cx + r, cy + r), fill=WHITE)
    for k, col in ((0.82, (224, 231, 255, 255)), (0.66, WHITE), (0.52, (224, 231, 255, 255))):
        rr = int(r * k)
        d.ellipse((cx - rr, cy - rr, cx + rr, cy + rr), outline=col, width=max(2, int(big * 0.012)))
    paste_logo(img, cx, cy, int(r * 0.40), ring=(49, 46, 129, 255), r_ring=int(r * 0.47))

    def note(dd, bx, by, rr):
        w = max(2, int(rr * 0.17))
        dd.rectangle((bx + int(rr * 0.12), by - int(rr * 0.52), bx + int(rr * 0.12) + w, by + int(rr * 0.25)), fill=WHITE)
        dd.polygon([(bx + int(rr * 0.12), by - int(rr * 0.52)), (bx + int(rr * 0.12) + w, by - int(rr * 0.52)),
                    (bx + int(rr * 0.62), by - int(rr * 0.30)), (bx + int(rr * 0.62), by - int(rr * 0.12)),
                    (bx + int(rr * 0.12) + w, by - int(rr * 0.32))], fill=WHITE)
        dd.ellipse((bx - int(rr * 0.36), by + int(rr * 0.02), bx + int(rr * 0.22), by + int(rr * 0.46)), fill=WHITE)

    badge(img, int(big * 0.80), int(big * 0.23), int(big * 0.115), (147, 51, 234, 255), note)
    return img.resize((size, size), Image.LANCZOS)


def recorder_symbol(size=512):
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    cx = big // 2
    cap = (int(big * 0.31), int(big * 0.09), int(big * 0.69), int(big * 0.60))

    def shade(dd):
        dd.rounded_rectangle((cap[0], cap[1] + big * 0.02, cap[2], cap[3] + big * 0.02), radius=int(big * 0.19), fill=SHADE)
        dd.arc((int(big * 0.20), int(big * 0.29), int(big * 0.80), int(big * 0.77)), 0, 180, fill=SHADE, width=int(big * 0.05))

    img.alpha_composite(shadow_of(shade, big))
    d = ImageDraw.Draw(img)
    d.rounded_rectangle(cap, radius=int(big * 0.19), fill=WHITE)
    # holder arc, stem, base
    d.arc((int(big * 0.20), int(big * 0.27), int(big * 0.80), int(big * 0.75)), 0, 180, fill=WHITE, width=int(big * 0.05))
    d.rectangle((cx - int(big * 0.025), int(big * 0.75), cx + int(big * 0.025), int(big * 0.86)), fill=WHITE)
    d.rounded_rectangle((int(big * 0.34), int(big * 0.85), int(big * 0.66), int(big * 0.91)), radius=int(big * 0.03), fill=WHITE)
    paste_logo(img, cx, int(big * 0.345), int(big * 0.135), ring=(127, 29, 29, 255), r_ring=int(big * 0.16))

    def dot(dd, bx, by, r):
        dd.ellipse((bx - r * 0.45, by - r * 0.45, bx + r * 0.45, by + r * 0.45), fill=WHITE)

    badge(img, int(big * 0.80), int(big * 0.78), int(big * 0.09), (220, 38, 38, 255), dot)
    return img.resize((size, size), Image.LANCZOS)


SYMBOLS = {"video": video_symbol, "gallery": gallery_symbol, "music": music_symbol, "recorder": recorder_symbol}


def widget_preview(name, w=420, h=180):
    title, sub, c0, c1 = WIDGETS[name]
    big_w, big_h = w * 2, h * 2
    img = Image.new("RGBA", (big_w, big_h), (0, 0, 0, 0))
    grad = Image.new("RGBA", (big_w, big_h))
    px = grad.load()
    for y in range(big_h):
        for x in range(big_w):
            t = (x / big_w * 0.7) + (y / big_h * 0.3)
            px[x, y] = tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3)) + (255,)
    mask = Image.new("L", (big_w, big_h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, big_w - 1, big_h - 1), radius=int(big_h * 0.28), fill=255)
    img.paste(grad, (0, 0), mask)
    icon = SYMBOLS[name](int(big_h * 0.78))
    img.alpha_composite(icon, (int(big_h * 0.11), int(big_h * 0.11)))
    d = ImageDraw.Draw(img)
    try:
        f1 = ImageFont.truetype("DejaVuSans-Bold.ttf", int(big_h * (0.135 if len(title) > 9 else 0.2)))
        f2 = ImageFont.truetype("DejaVuSans.ttf", int(big_h * 0.12))
    except Exception:
        f1 = f2 = ImageFont.load_default()
    tx = int(big_h * 0.11) + int(big_h * 0.78) + int(big_h * 0.1)
    d.text((tx, int(big_h * 0.30)), title, font=f1, fill=(255, 255, 255, 255))
    d.text((tx, int(big_h * 0.56)), sub, font=f2, fill=(255, 255, 255, 200))
    return img.resize((w, h), Image.LANCZOS)


def main():
    (ROOT / "assets/icon").mkdir(parents=True, exist_ok=True)
    res = ROOT / "tool/templates/widgets/res/drawable-nodpi"
    res.mkdir(parents=True, exist_ok=True)
    for name, fn in SYMBOLS.items():
        fn(512).save(ROOT / f"assets/icon/widget_{name}.png", optimize=True)
        fn(256).save(res / f"ic_widget_{name}.png", optimize=True)
        widget_preview(name).save(res / f"widget_{name}_preview.png", optimize=True)
    print("Widget pictures written:", ", ".join(SYMBOLS))


if __name__ == "__main__":
    main()
