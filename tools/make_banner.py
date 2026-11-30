"""Draws CurseForge / GitHub banners for BB's Tour Guide (1280x400) in the addon's travel journal look: ink green,
cream, terracotta stamps and dashed rules. Several variants to pick from, written to media/banners/; the chosen one
is copied to media/banner_1280x400.png. Fixed seeds, so the files come out the same every run.

Run: python tools/make_banner.py   (needs Pillow and the Windows Georgia fonts)
"""
import math
import os
import random

from PIL import Image, ImageDraw, ImageFilter

ROOT = os.path.join(os.path.dirname(__file__), "..")
OUT = os.path.join(ROOT, "media", "banners")
W, H = 1280, 400

# Widgets.lua W.THEME, as 0-255
INK = (27, 40, 36)        # the page: deep ink green
BORDER = (74, 95, 87)
ACCENT = (217, 139, 95)   # terracotta
CREAM = (233, 228, 214)
MUTED = (159, 179, 169)   # sage
PAPER = (238, 230, 208)   # a lighter page, for the cream variant
DARK_TERRA = (178, 96, 58)

from PIL import ImageFont


def font(name, size):
    return ImageFont.truetype("C:/Windows/Fonts/" + name, size)


def noise(seed, size, sigma):
    random.seed(seed)
    return Image.effect_noise(size, sigma)


# Ground -------------------------------------------------------------------------------------------------------------

def ink_page(light_at=(250, 200), contours=True):
    img = Image.new("RGBA", (W, H), INK + (255,))
    glow = Image.new("L", (W, H), 0)
    x, y = light_at
    ImageDraw.Draw(glow).ellipse((x - 510, y - 420, x + 510, y + 420), fill=70)
    glow = glow.filter(ImageFilter.GaussianBlur(120))
    img = Image.composite(Image.new("RGBA", (W, H), (52, 74, 66, 255)), img, glow)
    grain = Image.effect_noise((W, H), 18).point(lambda v: max(0, v - 118) // 3)
    img = Image.composite(Image.new("RGBA", (W, H), (70, 92, 84, 255)), img, grain)
    if contours:
        d = ImageDraw.Draw(img)
        for k in range(7):
            y0 = 40 + k * 55
            pts = [(x, y0 + 14 * math.sin(x / 140 + k * 1.3) + 8 * math.sin(x / 53 + k)) for x in range(0, W + 10, 10)]
            d.line(pts, fill=(44, 62, 56, 255), width=1)
    return img


def paper_page():
    img = Image.new("RGBA", (W, H), PAPER + (255,))
    shade = Image.new("L", (W, H), 0)
    ImageDraw.Draw(shade).rectangle((0, 0, W, H), fill=0)
    edge = Image.new("L", (W, H), 255)
    ImageDraw.Draw(edge).rounded_rectangle((40, 30, W - 40, H - 30), 60, fill=0)
    edge = edge.filter(ImageFilter.GaussianBlur(50))
    img = Image.composite(Image.new("RGBA", (W, H), (214, 198, 160, 255)), img, edge.point(lambda v: v * 3 // 4))
    grain = Image.effect_noise((W, H), 22).point(lambda v: max(0, v - 120) // 2)
    img = Image.composite(Image.new("RGBA", (W, H), (200, 186, 150, 255)), img, grain)
    d = ImageDraw.Draw(img)
    # ruled journal lines
    for y in range(52, H, 34):
        d.line((0, y, W, y), fill=(206, 196, 170, 255), width=1)
    return img


def frame(img, outer=ACCENT, inner=BORDER):
    d = ImageDraw.Draw(img)
    d.rectangle((0, 0, W - 1, H - 1), outline=outer + (255,), width=4)
    d.rectangle((9, 9, W - 10, H - 10), outline=inner + (255,), width=1)


# Marks --------------------------------------------------------------------------------------------------------------

def dashed(d, pts, color, width=4, dash=14, gap=10):
    on, left = True, dash
    for (x0, y0), (x1, y1) in zip(pts, pts[1:]):
        seg = math.hypot(x1 - x0, y1 - y0)
        if seg == 0:
            continue
        t = 0.0
        while t < seg:
            step = min(left, seg - t)
            if on:
                a, b = t / seg, (t + step) / seg
                d.line((x0 + (x1 - x0) * a, y0 + (y1 - y0) * a, x0 + (x1 - x0) * b, y0 + (y1 - y0) * b),
                       fill=color, width=width)
            t += step
            left -= step
            if left <= 0:
                on = not on
                left = dash if on else gap


def route(img, pts, color, stops=(), ground=INK, cross=True, width=3):
    layer = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    dashed(d, pts, color, width=width)
    for t in stops:
        x, y = pts[int(t * (len(pts) - 1))]
        d.ellipse((x - 7, y - 7, x + 7, y + 7), fill=ground + (255,), outline=color[:3] + (230,), width=3)
    if cross:
        x, y = pts[-1]
        for s in (-1, 1):
            d.line((x - 11, y - 11 * s, x + 11, y + 11 * s), fill=color[:3] + (240,), width=5)
    img.alpha_composite(layer)


def curve(x0, x1, ybase, amp, waves, tilt=0, n=120):
    return [(x0 + (x1 - x0) * i / n, ybase - amp * math.sin(i / n * math.pi * waves) - tilt * i / n) for i in range(n + 1)]


def logo(size):
    return Image.open(os.path.join(ROOT, "media", "logo.png")).convert("RGBA").resize((size, size), Image.LANCZOS)


def shadow_of(layer, blur=10, alpha=150):
    sh = Image.new("RGBA", layer.size, (0, 0, 0, 0))
    sh.putalpha(layer.getchannel("A").point(lambda v: v * alpha // 255))
    return sh.filter(ImageFilter.GaussianBlur(blur))


def photo(img, ox, oy, size=264, angle=-4, caption="BB"):
    card = Image.new("RGBA", (size + 28, size + 52), CREAM + (255,))
    card.alpha_composite(logo(size), (14, 14))
    d = ImageDraw.Draw(card)
    d.rectangle((13, 13, 14 + size, 14 + size), outline=(190, 182, 160, 255), width=1)
    d.text((card.width // 2, size + 33), caption, font=font("georgiai.ttf", 22), fill=(110, 96, 80, 255), anchor="mm")
    card = card.rotate(angle, resample=Image.BICUBIC, expand=True)
    img.alpha_composite(shadow_of(card), (ox + 8, oy + 12))
    img.alpha_composite(card, (ox, oy))
    tape = Image.new("RGBA", (120, 34), (226, 214, 180, 175)).rotate(7, resample=Image.BICUBIC, expand=True)
    img.alpha_composite(tape, (ox + card.width // 2 - 62, oy - 12))


def badge(img, ox, oy, size=300, ring=ACCENT):
    """The logo in a rounded frame with a terracotta ring (like Buff-o-Matic's)."""
    pad = 12
    full = size + pad * 2
    layer = Image.new("RGBA", (full, full), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    d.rounded_rectangle((0, 0, full - 1, full - 1), 46, fill=ring + (255,))
    d.rounded_rectangle((5, 5, full - 6, full - 6), 42, fill=INK + (255,))
    mask = Image.new("L", (size, size), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, size - 1, size - 1), 36, fill=255)
    lg = logo(size)
    lg.putalpha(mask)
    layer.alpha_composite(lg, (pad, pad))
    img.alpha_composite(shadow_of(layer, 14, 170), (ox + 6, oy + 10))
    img.alpha_composite(layer, (ox, oy))


def stamp(img, cx, cy, r, lines, color=ACCENT, angle=14, seed=3, alpha=215, size_top=25):
    size = r * 2 + 40
    layer = Image.new("RGBA", (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)
    c = size / 2
    d.ellipse((c - r, c - r, c + r, c + r), outline=color + (255,), width=max(4, r // 10))
    d.ellipse((c - r + 13, c - r + 13, c + r - 13, c + r - 13), outline=color + (255,), width=2)
    fs = [font("georgiab.ttf", size_top), font("georgiab.ttf", size_top), font("georgia.ttf", max(12, size_top * 3 // 5))]
    ys = {1: [0], 2: [-14, 16], 3: [-20, 8, 32]}[len(lines)]
    for i, (t, y) in enumerate(zip(lines, ys)):
        d.text((c, c + y), t, font=fs[min(i, 2)], fill=color + (255,), anchor="mm")
    if len(lines) >= 2:
        d.line((c - r * 0.58, c + ys[0] + 15, c + r * 0.58, c + ys[0] + 15), fill=color + (255,), width=2)
    random.seed(seed)
    speck = Image.effect_noise((size, size), 60).filter(ImageFilter.GaussianBlur(1.2)).point(lambda v: 255 if v > 92 else 120)
    a = Image.composite(layer.getchannel("A"), Image.new("L", (size, size), 0), speck)
    layer.putalpha(a.point(lambda v: v * alpha // 255))
    layer = layer.rotate(angle, resample=Image.BICUBIC)
    img.alpha_composite(layer, (int(cx - c), int(cy - c)))


def title(img, x, y, text, size, fill, shadow=(8, 14, 12, 200), anchor="la"):
    sh = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    ImageDraw.Draw(sh).text((x + 4, y + 5), text, font=font("georgiab.ttf", size), fill=shadow, anchor=anchor)
    img.alpha_composite(sh.filter(ImageFilter.GaussianBlur(3)))
    d = ImageDraw.Draw(img)
    d.text((x, y), text, font=font("georgiab.ttf", size), fill=fill + (255,), anchor=anchor)
    return d.textbbox((x, y), text, font=font("georgiab.ttf", size), anchor=anchor)


# Variants ------------------------------------------------------------------------------------------------------------

def v1_journal():
    """The journal: the logo as a taped photo, a dashed route, an EVERY QUEST stamp."""
    random.seed(11)
    img = ink_page()
    ImageDraw.Draw(img).line((386, 0, 386, H), fill=ACCENT + (110,), width=2)
    route(img, curve(330, 1260, 352, 40, 1.6, 18), ACCENT + (150,), stops=(0.08, 0.36, 0.62))
    photo(img, 44, 36)
    b = title(img, 410, 70, "BB's Tour Guide", 96, CREAM)
    d = ImageDraw.Draw(img)
    dashed(d, [(412, b[3] + 18), (b[2], b[3] + 18)], BORDER + (255,), width=2, dash=9, gap=7)
    d.text((412, b[3] + 34), "A quest completionist guide for WoW Forever", font=font("georgiab.ttf", 34), fill=ACCENT + (255,))
    d.text((412, b[3] + 84), "Do all the things. We'll show you where.", font=font("georgiai.ttf", 30), fill=MUTED + (255,))
    stamp(img, 1150, 300, 66, ["EVERY", "QUEST"])
    frame(img)
    return img


def v2_passport():
    """A passport page: cream paper, ink-green title, zone stamps scattered around."""
    random.seed(21)
    img = paper_page()
    stamp(img, 985, 318, 58, ["DUROTAR", "DONE"], color=DARK_TERRA, angle=-12, seed=4, alpha=160, size_top=15)
    stamp(img, 1105, 300, 54, ["BARRENS", "DONE"], color=(70, 100, 88), angle=16, seed=5, alpha=160, size_top=14)
    stamp(img, 1205, 322, 48, ["TIRISFAL"], color=(120, 90, 140), angle=-22, seed=6, alpha=140, size_top=13)
    photo(img, 50, 36, angle=3)
    d = ImageDraw.Draw(img)
    b = title(img, 410, 62, "BB's Tour Guide", 96, INK, shadow=(120, 100, 70, 90))
    dashed(d, [(412, b[3] + 18), (b[2], b[3] + 18)], DARK_TERRA + (255,), width=2, dash=9, gap=7)
    d.text((412, b[3] + 34), "A quest completionist guide for WoW Forever", font=font("georgiab.ttf", 34), fill=DARK_TERRA + (255,))
    d.text((412, b[3] + 84), "Every quest. Every zone. Stamped.", font=font("georgiai.ttf", 30), fill=(70, 88, 80, 255))
    frame(img, outer=INK, inner=(190, 176, 140))
    return img


def v3_map():
    """The map: the title in the middle, a long route from the logo to the X, stops along it."""
    random.seed(31)
    img = ink_page(light_at=(640, 200))
    pts = curve(190, 1210, 330, 28, 3, 0, 200)
    route(img, pts, ACCENT + (170,), stops=(0.18, 0.4, 0.6, 0.8))
    badge(img, 40, 70, size=236)
    d = ImageDraw.Draw(img)
    b = title(img, 770, 120, "BB's Tour Guide", 92, CREAM, anchor="mm")
    d.text((770, 196), "Quest completionist guide for WoW Forever", font=font("georgiab.ttf", 32), fill=ACCENT + (255,), anchor="mm")
    d.text((770, 246), "The scenic route to every quest.", font=font("georgiai.ttf", 30), fill=MUTED + (255,), anchor="mm")
    frame(img)
    return img


def v4_badge():
    """Closest to Buff-o-Matic's layout: a framed logo, a big name, a line and a slogan, a sunburst behind."""
    random.seed(41)
    img = ink_page(light_at=(210, 200), contours=False)
    rays = Image.new("RGBA", (W, H), (0, 0, 0, 0))
    d = ImageDraw.Draw(rays)
    cx, cy = 200, 200
    for k in range(24):
        a0, a1 = k * 15, k * 15 + 7
        p = [(cx, cy)] + [(cx + 1600 * math.cos(math.radians(a)), cy + 1600 * math.sin(math.radians(a))) for a in (a0, a1)]
        d.polygon(p, fill=(60, 84, 75, 70))
    img.alpha_composite(rays)
    badge(img, 40, 40)
    d = ImageDraw.Draw(img)
    b = title(img, 400, 84, "BB'S TOUR GUIDE", 80, (241, 196, 120), shadow=(40, 20, 8, 230))
    d.text((404, b[3] + 26), "The completionist's guide to WoW Forever", font=font("georgiab.ttf", 34), fill=CREAM + (255,))
    d.text((404, b[3] + 76), "See it all. Do it all. One step at a time.", font=font("georgia.ttf", 28), fill=MUTED + (255,))
    frame(img, outer=(241, 196, 120))
    return img


CHOSEN = "3-map"
VARIANTS = {"1-journal": v1_journal, "2-passport": v2_passport, "3-map": v3_map, "4-badge": v4_badge}


def main():
    os.makedirs(OUT, exist_ok=True)
    for name, make in VARIANTS.items():
        path = os.path.join(OUT, "banner-" + name + ".png")
        make().convert("RGB").save(path)
        print("wrote", os.path.normpath(path))
    # the one on the CurseForge page (the tester picked the map, 2026-11-30)
    chosen = os.path.join(ROOT, "media", "banner_1280x400.png")
    VARIANTS[CHOSEN]().convert("RGB").save(chosen)
    print("wrote", os.path.normpath(chosen))
    # CurseForge's description editor takes images under 850 px wide
    small = os.path.join(ROOT, "media", "banner_840x263.png")
    Image.open(chosen).resize((840, 263), Image.LANCZOS).save(small, optimize=True)
    print("wrote", os.path.normpath(small))


if __name__ == "__main__":
    main()
