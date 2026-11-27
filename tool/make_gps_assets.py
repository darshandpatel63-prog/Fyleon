#!/usr/bin/env python3
"""Makes the GPS Camera pictures from assets/icon/icon.png (the Fyleon logo):
  assets/icon/fyleon_mark.png      small rounded Fyleon logo (drawn in the corner of the photo stamp)
  assets/icon/gps_camera.png       camera symbol with the Fyleon logo as the lens (Files home tile, in-app buttons)
  tool/templates/gps_camera/res/drawable-nodpi/ic_gps_camera_widget.png          same symbol for the home-screen widget
  tool/templates/gps_camera/res/drawable-nodpi/gps_camera_widget_preview.png     preview card shown in the widget picker
Run:  python3 tool/make_gps_assets.py   (needs Pillow). The results are committed; run again only if the logo changes.
"""
from pathlib import Path
from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
LOGO = Image.open(ROOT / "assets/icon/icon.png").convert("RGBA")
SS = 4  # supersampling for smooth edges


def rounded_mask(size, radius):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).rounded_rectangle((0, 0, size - 1, size - 1), radius=radius, fill=255)
    return m


def circle_mask(size):
    m = Image.new("L", (size, size), 0)
    ImageDraw.Draw(m).ellipse((0, 0, size - 1, size - 1), fill=255)
    return m


def fyleon_mark(size=256):
    big = size * SS
    img = LOGO.resize((big, big), Image.LANCZOS)
    img.putalpha(rounded_mask(big, int(big * 0.22)))
    return img.resize((size, size), Image.LANCZOS)


def camera_symbol(size=512, body=(255, 255, 255, 255), shade=(30, 27, 75, 70)):
    """White camera body, viewfinder bump and flash dot. The lens window shows the Fyleon logo."""
    big = size * SS
    img = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    # soft shadow
    sh = Image.new("RGBA", (big, big), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    bx0, by0, bx1, by1 = int(big * 0.07), int(big * 0.26), int(big * 0.93), int(big * 0.86)
    sd.rounded_rectangle((bx0, by0 + big * 0.02, bx1, by1 + big * 0.02), radius=int(big * 0.13), fill=shade)
    sh = sh.filter(ImageFilter.GaussianBlur(big * 0.015))
    img.alpha_composite(sh)
    d = ImageDraw.Draw(img)
    # viewfinder bump on top
    d.rounded_rectangle((int(big * 0.30), int(big * 0.15), int(big * 0.58), int(big * 0.34)), radius=int(big * 0.05), fill=body)
    # body
    d.rounded_rectangle((bx0, by0, bx1, by1), radius=int(big * 0.13), fill=body)
    # small flash dot
    d.ellipse((int(big * 0.75), int(big * 0.32), int(big * 0.82), int(big * 0.39)), fill=(79, 70, 229, 255))
    # lens ring (dark indigo) + the Fyleon logo inside
    cx, cy = big // 2, int(big * 0.565)
    r_out = int(big * 0.235)
    d.ellipse((cx - r_out, cy - r_out, cx + r_out, cy + r_out), fill=(49, 46, 129, 255))
    r_ring = int(big * 0.205)
    d.ellipse((cx - r_ring, cy - r_ring, cx + r_ring, cy + r_ring), fill=(255, 255, 255, 255))
    r_logo = int(big * 0.185)
    logo = LOGO.resize((r_logo * 2, r_logo * 2), Image.LANCZOS)
    logo.putalpha(circle_mask(r_logo * 2))
    img.alpha_composite(logo, (cx - r_logo, cy - r_logo))
    return img.resize((size, size), Image.LANCZOS)


def widget_preview(w=420, h=180):
    big_w, big_h = w * 2, h * 2
    img = Image.new("RGBA", (big_w, big_h), (0, 0, 0, 0))
    grad = Image.new("RGBA", (big_w, big_h))
    px = grad.load()
    c0, c1 = (79, 70, 229), (6, 182, 212)
    for y in range(big_h):
        for x in range(big_w):
            t = (x / big_w * 0.7) + (y / big_h * 0.3)
            px[x, y] = tuple(int(c0[i] + (c1[i] - c0[i]) * t) for i in range(3)) + (255,)
    mask = Image.new("L", (big_w, big_h), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, big_w - 1, big_h - 1), radius=int(big_h * 0.28), fill=255)
    img.paste(grad, (0, 0), mask)
    icon = camera_symbol(int(big_h * 0.78))
    img.alpha_composite(icon, (int(big_h * 0.11), int(big_h * 0.11)))
    d = ImageDraw.Draw(img)
    try:
        f1 = ImageFont.truetype("DejaVuSans-Bold.ttf", int(big_h * 0.2))
        f2 = ImageFont.truetype("DejaVuSans.ttf", int(big_h * 0.12))
    except Exception:
        f1 = f2 = ImageFont.load_default()
    tx = int(big_h * 0.11) + int(big_h * 0.78) + int(big_h * 0.1)
    d.text((tx, int(big_h * 0.30)), "GPS Camera", font=f1, fill=(255, 255, 255, 255))
    d.text((tx, int(big_h * 0.56)), "Fyleon", font=f2, fill=(255, 255, 255, 200))
    return img.resize((w, h), Image.LANCZOS)


def main():
    (ROOT / "assets/icon").mkdir(parents=True, exist_ok=True)
    fyleon_mark(256).save(ROOT / "assets/icon/fyleon_mark.png", optimize=True)
    camera_symbol(512).save(ROOT / "assets/icon/gps_camera.png", optimize=True)
    res = ROOT / "tool/templates/gps_camera/res/drawable-nodpi"
    res.mkdir(parents=True, exist_ok=True)
    camera_symbol(256).save(res / "ic_gps_camera_widget.png", optimize=True)
    widget_preview().save(res / "gps_camera_widget_preview.png", optimize=True)
    print("GPS Camera pictures written")


if __name__ == "__main__":
    main()
