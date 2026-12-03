"""Draw Craft It or Buy It's logo, banner and in-game icon.

Emblem: a balance scale weighing a crafting hammer (craft it) against a gold coin (buy it).

Needs Pillow and the wow-addon skill's make_brand_assets.py.
Run: python tools/make_art.py
"""
import os
import sys

sys.path.insert(0, os.path.expanduser("~/.claude/skills/wow-addon/scripts"))
import make_brand_assets as mba  # noqa: E402
from PIL import Image, ImageChops, ImageDraw, ImageFilter  # noqa: E402

REPO = os.path.join(os.path.dirname(os.path.abspath(__file__)), "..")
LIGHT = (232, 235, 242, 255)
DARK = (14, 15, 20, 255)


def mask(size, draw):
    m = Image.new("L", size, 0)
    draw(ImageDraw.Draw(m))
    return m


def paint(img, m, color):
    layer = Image.new("RGBA", img.size, color)
    layer.putalpha(m)
    img.alpha_composite(layer)


def outlined(img, m, fill, grow):
    """Paint a dark outline around a shape, then the shape (an image or a colour)."""
    paint(img, m.filter(ImageFilter.MaxFilter(grow | 1)), DARK)
    if isinstance(fill, Image.Image):
        img.paste(fill, (0, 0), m)
    else:
        paint(img, m, fill)


def emblem(img, title):
    W = img.size[0]
    accent = mba.vgradient(img.size, mba.ACCENT_TOP, mba.ACCENT_BOTTOM)
    gold = mba.vgradient(img.size, (255, 226, 120), (196, 132, 20))
    grow = int(W * 0.03)
    cx = W * 0.5
    beam_y = W * 0.27
    left_x, right_x = W * 0.20, W * 0.80
    pan_y = W * 0.60
    pan_r = W * 0.15

    # Base and post
    def stand(d):
        d.rounded_rectangle((cx - W * 0.035, beam_y, cx + W * 0.035, W * 0.83), radius=W * 0.02, fill=255)
        d.rounded_rectangle((cx - W * 0.20, W * 0.80, cx + W * 0.20, W * 0.87), radius=W * 0.03, fill=255)
    outlined(img, mask(img.size, stand), accent, grow)

    # Strings from the beam ends to the pans
    def strings(d):
        for x in (left_x, right_x):
            d.line((x, beam_y, x - pan_r * 0.95, pan_y), fill=255, width=int(W * 0.014))
            d.line((x, beam_y, x + pan_r * 0.95, pan_y), fill=255, width=int(W * 0.014))
    paint(img, mask(img.size, strings), LIGHT)

    # Beam and pivot
    def beam(d):
        d.rounded_rectangle((left_x - W * 0.03, beam_y - W * 0.025, right_x + W * 0.03, beam_y + W * 0.025),
                            radius=W * 0.02, fill=255)
    outlined(img, mask(img.size, beam), LIGHT, grow)
    pivot = mask(img.size, lambda d: d.ellipse((cx - W * 0.055, beam_y - W * 0.055, cx + W * 0.055, beam_y + W * 0.055), fill=255))
    outlined(img, pivot, accent, grow)

    # Pans: shallow bowls
    def pans(d):
        for x in (left_x, right_x):
            d.chord((x - pan_r, pan_y - pan_r * 0.55, x + pan_r, pan_y + pan_r * 0.55), 0, 180, fill=255)
    outlined(img, mask(img.size, pans), LIGHT, grow)

    # Left pan: a hammer (craft it)
    hx, hy = left_x, pan_y - W * 0.02

    def hammer(d):
        d.line((hx - W * 0.07, hy, hx + W * 0.05, hy - W * 0.17), fill=255, width=int(W * 0.035))
        head = [(hx + W * 0.005, hy - W * 0.215), (hx + W * 0.115, hy - W * 0.135),
                (hx + W * 0.085, hy - W * 0.095), (hx - W * 0.025, hy - W * 0.175)]
        d.polygon(head, fill=255)
    outlined(img, mask(img.size, hammer), accent, grow)

    # Right pan: a gold coin (buy it)
    r = W * 0.095
    ccx, ccy = right_x, pan_y - r - W * 0.005
    coin = mask(img.size, lambda d: d.ellipse((ccx - r, ccy - r, ccx + r, ccy + r), fill=255))
    outlined(img, coin, gold, grow)
    ring = mask(img.size, lambda d: d.ellipse((ccx - r * 0.66, ccy - r * 0.66, ccx + r * 0.66, ccy + r * 0.66),
                                              outline=255, width=max(2, int(W * 0.014))))
    paint(img, ring, (150, 96, 10, 255))
    shine = mask(img.size, lambda d: d.ellipse((ccx - r * 0.6, ccy - r * 0.8, ccx + r * 0.05, ccy - r * 0.3), fill=90))
    paint(img, ImageChops.multiply(shine, coin), (255, 255, 255, 255))


mba.draw_emblem = emblem

os.makedirs(os.path.join(REPO, "media"), exist_ok=True)
os.makedirs(os.path.join(REPO, "assets"), exist_ok=True)
logo = mba.make_logo("Craft It or Buy It")
logo.save(os.path.join(REPO, "assets", "logo.png"))
logo.resize((64, 64), Image.LANCZOS).save(os.path.join(REPO, "media", "icon.tga"))
mba.make_banner(logo, "Craft It or Buy It", "Is it cheaper to craft it, or to buy it?", "Buy").save(
    os.path.join(REPO, "assets", "banner.png"))
preview = os.environ.get("ART_PREVIEW", REPO)
logo.resize((64, 64), Image.LANCZOS).resize((256, 256), Image.NEAREST).save(os.path.join(preview, "icon_preview.png"))
print("ok")
