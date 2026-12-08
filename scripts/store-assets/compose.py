"""Composed App Store screenshots for RAID Calculator.

Each image is one short headline and the device on a flat background, nothing
else. Rendered natively at the exact Apple size (never stretched from a
master), saved as PNG with no alpha channel.

Backgrounds (and the only headline colors allowed on them):
  orange  #FF9500 with near-black #1C1917 text (8:1)
  indigo  #5856D6 with white text (5.6:1)
Typeface: SF Pro Display (the variable /System/Library/Fonts/SFNS.ttf at a
display optical size, Bold).

Usage:
  python compose.py --headers --contact  render everything, plus contact sheets
  python compose.py --only iphone        shots whose set or name contains this
  python compose.py --raw shot.png --out out.png --size 1320x2868 \
      --bg orange --device iphone --headline "See what your next drive adds"

Paths in SHOTS are relative to the repo root.
"""
import argparse
import re
import os
import sys

from PIL import Image, ImageDraw, ImageFont, ImageChops

REPO = os.path.abspath(os.path.join(os.path.dirname(__file__), "..", ".."))
RAW = os.path.join(REPO, "marketing/screenshots/1.7.0/raw")
OUT = os.path.join(REPO, "marketing/screenshots/1.7.0/store")
SF = "/System/Library/Fonts/SFNS.ttf"

BACKGROUNDS = {
    "orange": {"bg": (0xFF, 0x95, 0x00), "ink": (0x1C, 0x19, 0x17)},
    "indigo": {"bg": (0x58, 0x56, 0xD6), "ink": (0xFF, 0xFF, 0xFF)},
    # 2.0, the Datasheet look: paper with ink type, and the accent with paper type.
    "paper": {"bg": (0xF7, 0xF3, 0xEA), "ink": (0x0B, 0x0B, 0x0B)},
    "accent": {"bg": (0xC2, 0x25, 0x00), "ink": (0xF7, 0xF3, 0xEA)},
}
# From 2.0 the sets keep their alternation but wear the Datasheet colours.
DATASHEET_BG = {"orange": "paper", "indigo": "accent"}
DATASHEET = False  # set by --version 2.0 and later
ARCHIVO = os.path.join(REPO, "RaidCalculator2/Datasheet/Archivo.ttf")
NO_ARCHIVO = {"ru"}  # Archivo has no Cyrillic; those headlines stay in SF Pro

# Screen corner radius and bezel, as fractions of the screen's short side.
# iPhone 17 Pro Max: about 62 pt corners on a 440 pt wide screen.
DEVICES = {
    "iphone": {"radius": 0.141, "bezel": 0.024, "island": True},
    "ipad": {"radius": 0.035, "bezel": 0.030, "island": False},
    # The closed Duo: the hinge runs down the left, so those two corners are all but square.
    # Both radii are measured from the Simulator's own mask for this display
    # (iPhone Duo.simdevicetype, framebufferMask: 5 and 59 px on a 466 px side).
    "duo-outer": {"radius": 0.127, "bezel": 0.024, "island": False, "hinge_radius": 0.011},
    "duo-inner": {"radius": 0.060, "bezel": 0.020, "island": False},
}
BEZEL = (0x0A, 0x0A, 0x0B)
SS = 4  # supersampling for anti-aliased rounded corners


def luminance(rgb):
    def ch(c):
        c /= 255
        return c / 12.92 if c <= 0.03928 else ((c + 0.055) / 1.055) ** 2.4
    r, g, b = (ch(c) for c in rgb)
    return 0.2126 * r + 0.7152 * g + 0.0722 * b


def contrast(a, b):
    la, lb = sorted((luminance(a), luminance(b)), reverse=True)
    return (la + 0.05) / (lb + 0.05)


for name, pair in BACKGROUNDS.items():
    assert contrast(pair["bg"], pair["ink"]) >= 4.5, f"{name}: headline contrast below 4.5:1"


# Headline faces for scripts SF Pro doesn't cover (1.7.1 localized sets):
# (file, index in the collection). PingFang ships as a mobile asset, so look
# it up rather than hard-coding the asset hash.
def _pingfang():
    import glob
    found = glob.glob("/System/Library/AssetsV2/com_apple_MobileAsset_Font*/*/AssetData/PingFang.ttc")
    return found[0] if found else None
# macOS 27 ships PingFang only in Apple's hvgl variable format, which FreeType (so Pillow)
# cannot read; without the static asset the headlines fall back to Heiti TC Medium and
# Hiragino Sans GB W6.
_STATIC_PINGFANG = _pingfang()
CJK_FACES = {
    "ja": ("/System/Library/Fonts/ヒラギノ角ゴシック W7.ttc", 0),   # Hiragino Sans W7
    # PingFang TC / SC Semibold when the static faces exist.
    "zh-Hant": (_STATIC_PINGFANG, 10) if _STATIC_PINGFANG else ("/System/Library/Fonts/STHeiti Medium.ttc", 0),
    "zh-Hans": (_STATIC_PINGFANG, 11) if _STATIC_PINGFANG else ("/System/Library/Fonts/Hiragino Sans GB.ttc", 2),
    "ko": ("/System/Library/Fonts/AppleSDGothicNeo.ttc", 6),      # Apple SD Gothic Neo Bold
}
# Languages written without spaces between words, wrapped by character.
NO_SPACES = {"ja", "zh-Hant", "zh-Hans"}
LANG = None  # set by --lang


def font(px, weight=700):
    if LANG in CJK_FACES:
        path, index = CJK_FACES[LANG]
        return ImageFont.truetype(path, max(8, round(px)), index=index)
    if DATASHEET and LANG not in NO_ARCHIVO:
        f = ImageFont.truetype(ARCHIVO, max(8, round(px)))
        # Axes: Weight, Width. Headlines (700) are set in ExtraBold.
        f.set_variation_by_axes([800 if weight >= 700 else weight, 100])
        return f
    f = ImageFont.truetype(SF, max(8, round(px)))
    # Axes: Width, Optical Size, GRAD, Weight. 96 is the display cut.
    f.set_variation_by_axes([100, 96, 400, weight])
    return f


def check_copy(text):
    """The store copy rules that a machine can check."""
    problems = []
    if "—" in text:
        problems.append("em dash")
    if '"' in text or "'" in text:
        problems.append("straight quote (use curly)")
    for bad in ("IPHONE", "IPAD", "iPhones", "iPads", "Iphone", "Ipad"):
        if bad in text:
            problems.append(f"Apple mark misspelled: {bad}")
    if problems:
        raise SystemExit(f"copy rule broken in {text!r}: {', '.join(problems)}")


def tokens(text):
    """The units a headline may break between, and the string that joins
    them. Chinese and Japanese have no spaces, so their headlines mark the
    places a line may break with |, between phrases, never inside a word."""
    if LANG in NO_SPACES:
        return [t for t in text.split("|") if t], ""
    return text.split(), " "


def wrap(d, text, f, max_w):
    """Greedy wrap, then rebalance two lines so neither is a lone word."""
    (words, sep), lines, line = tokens(text), [], ""
    for w in words:
        trial = f"{line}{sep}{w}".strip() if sep else line + w
        if d.textlength(trial, font=f) <= max_w or not line:
            line = trial
        else:
            lines.append(line)
            line = w
    lines.append(line)
    if len(lines) == 2:
        best = None
        for i in range(1, len(words)):
            a, b = sep.join(words[:i]), sep.join(words[i:])
            wa, wb = d.textlength(a, font=f), d.textlength(b, font=f)
            if max(wa, wb) <= max_w and (best is None or abs(wa - wb) < best[0]):
                best = (abs(wa - wb), [a, b])
        if best:
            lines = best[1]
    return lines


def fit_headline(d, text, max_w, size, max_lines=2, floor=0.7):
    """Largest size (down to `floor` of `size`) at which the headline fits max_lines."""
    s = size
    while s > size * floor:
        f = font(s)
        lines = wrap(d, text, f, max_w)
        if len(lines) <= max_lines and all(d.textlength(l, font=f) <= max_w for l in lines):
            return f, lines
        s *= 0.96
    f = font(s)
    return f, wrap(d, text, f, max_w)


def draw_lines(d, lines, f, ink, box_x, box_w, top, align, leading=1.08):
    asc, desc = f.getmetrics()
    # CJK faces carry tall ascent and descent; space their lines by size.
    step = round(f.size * 1.22) if LANG in CJK_FACES else round((asc + desc) * leading)
    for i, line in enumerate(lines):
        w = d.textlength(line, font=f)
        x = box_x + (box_w - w) / 2 if align == "center" else box_x
        d.text((x, top + i * step), line, font=f, fill=ink)
    return step * len(lines) - (step - asc - desc)


def draw_corners(d, box, radii, fill=255):
    """A rectangle with its own radius at each corner: (top left, top right,
    bottom right, bottom left). Drawn as the overlap of one rounded rect per
    distinct radius, each rounding only the corners that have it."""
    x0, y0, x1, y1 = box
    m = None
    for r in set(radii):
        layer = Image.new("L", d.im.size, 0)
        ImageDraw.Draw(layer).rounded_rectangle(
            [x0, y0, x1, y1], radius=r, fill=255, corners=tuple(c == r for c in radii))
        m = layer if m is None else ImageChops.darker(m, layer)
    d.bitmap((0, 0), m, fill=fill)


def rounded_mask(size, radius):
    """`radius` is one number, or four: (top left, top right, bottom right, bottom left)."""
    w, h = size
    radii = radius if isinstance(radius, tuple) else (radius,) * 4
    big = Image.new("L", (w * SS, h * SS), 0)
    draw_corners(ImageDraw.Draw(big), [0, 0, w * SS - 1, h * SS - 1], tuple(r * SS for r in radii))
    return big.resize(size, Image.LANCZOS)


def device(shot, screen_w, kind):
    """The capture as a device: a slim near-black bezel following the screen's
    real corner radius, plus the Dynamic Island on iPhone (simulator captures
    leave it out). Returns an RGBA image."""
    spec = DEVICES[kind]
    shot = shot.convert("RGB")
    scale = screen_w / shot.width
    screen = shot.resize((screen_w, round(shot.height * scale)), Image.LANCZOS)
    short = min(screen.size)
    r = round(short * spec["radius"])
    bezel = max(4, round(short * spec["bezel"]))
    W, H = screen.width + 2 * bezel, screen.height + 2 * bezel
    body = Image.new("RGBA", (W, H), BEZEL + (0,))
    inner = outer = None
    if "hinge_radius" in spec:
        # The hinge side: the left in portrait; the bottom once rotated left into landscape.
        hr = round(short * spec["hinge_radius"])
        portrait = screen.height > screen.width
        inner = (hr, r, r, hr) if portrait else (r, r, hr, hr)
        outer = tuple(c if c == hr else c + bezel for c in inner)
    body.putalpha(rounded_mask((W, H), outer or r + bezel))
    body.paste(screen, (bezel, bezel), rounded_mask(screen.size, inner or r))
    if spec["island"] and screen.height > screen.width:
        iw, ih = screen.width * 0.286, screen.width * 0.084
        top = bezel + screen.width * 0.025
        x0 = (W - iw) / 2
        isl = Image.new("L", (W * SS, H * SS), 0)
        ImageDraw.Draw(isl).rounded_rectangle(
            [x0 * SS, top * SS, (x0 + iw) * SS, (top + ih) * SS], radius=ih / 2 * SS, fill=255)
        isl = isl.resize((W, H), Image.LANCZOS)
        body.paste(Image.new("RGBA", (W, H), (0, 0, 0, 255)), (0, 0), isl)
    body.info["radius"] = outer or r + bezel
    return body


# Flat long shadow: the device silhouette swept 45 degrees down and to the
# right, hard-edged, black at SHADOW_ALPHA. Length is a fraction of the
# device's short side, the same on every image.
SHADOW_ALPHA = 0.20
SHADOW_LENGTH = 0.45
SHADOW_SS = 2  # supersampling for anti-aliased edges


def long_shadow(canvas, x, y, w, h, radius):
    """Draw the swept silhouette of the rounded rect (x, y, w, h). A convex
    shape swept along a line is the hull of its two end copies, so it's two
    rounded rects plus the band joining their 45-degree tangent points."""
    W, H = canvas.size
    k = SHADOW_SS
    L = SHADOW_LENGTH * min(w, h) * k
    x0, y0, x1, y1 = x * k, y * k, (x + w) * k, (y + h) * k
    radii = tuple(r * k for r in (radius if isinstance(radius, tuple) else (radius,) * 4))
    m = Image.new("L", (W * k, H * k), 0)
    d = ImageDraw.Draw(m)
    for t in (0, L):
        draw_corners(d, [x0 + t, y0 + t, x1 + t, y1 + t], radii)
    ctr, cbl = (r * (1 - 2 ** -0.5) for r in (radii[1], radii[3]))
    tr, bl = (x1 - ctr, y0 + ctr), (x0 + cbl, y1 - cbl)
    d.polygon([tr, (tr[0] + L, tr[1] + L), (bl[0] + L, bl[1] + L), bl], fill=255)
    m = m.resize((W, H), Image.LANCZOS).point(lambda a: round(a * SHADOW_ALPHA))
    shade = Image.new("RGBA", (W, H), (0, 0, 0, 255))
    shade.putalpha(m)
    canvas.alpha_composite(shade)


def place(canvas, body, x, y):
    """Shadow first, then the device, both clipped to the canvas."""
    x, y = round(x), round(y)
    long_shadow(canvas, x, y, body.width, body.height, body.info.get("radius", 0))
    W, H = canvas.size
    visible = body.crop((max(0, -x), max(0, -y), min(body.width, W - x), min(body.height, H - y)))
    canvas.alpha_composite(visible, (max(0, x), max(0, y)))


def compose(raw, out, size, bg, headline, kind, text_frac=0.20, bleed=False, eyebrow=None):
    """Portrait canvases: headline on top, device beneath. Landscape canvases:
    headline in a left column `text_frac` of the width, device on the right.
    With `bleed` (headers: a portrait phone on a wide canvas) the phone runs
    off the bottom edge so it can be large while its top stays in the safe area.
    `eyebrow` (landscape only) is a secondary line above the headline, in
    Medium at 45% of the headline's size."""
    check_copy(headline)
    if eyebrow:
        check_copy(eyebrow)
    W, H = size
    if DATASHEET:
        bg = DATASHEET_BG.get(bg, bg)
    pal = BACKGROUNDS[bg]
    canvas = Image.new("RGBA", size, pal["bg"] + (255,))
    d = ImageDraw.Draw(canvas)
    shot = Image.open(raw)
    spec = DEVICES[kind]
    b = spec["bezel"]
    ratio = shot.height / shot.width
    short = min(1, ratio)
    if H >= W:
        # Headline across the top, device centred beneath it, inside the
        # middle ~84% width.
        margin_top = H * 0.05
        f, lines = fit_headline(d, headline, W * 0.84, min(W, H / 2.17) * 0.088)
        text_h = draw_lines(d, lines, f, pal["ink"], 0, W, margin_top, "center")
        gap, bottom = H * 0.03, H * 0.03
        avail_h = H - (margin_top + text_h + gap) - bottom
        sw = min(W * 0.84 / (1 + 2 * b * short), avail_h / (ratio + 2 * b * short))
        body = device(shot, round(sw), kind)
        x = (W - body.width) / 2
        y = margin_top + text_h + gap + (avail_h - body.height) / 2
        draw_text = None
    else:
        # Landscape: headline left, device right, the pair centred as one
        # group inside the middle ~88% width.
        if bleed or eyebrow:
            f, lines = fit_headline(d, headline, W * text_frac, H * 0.09, max_lines=2, floor=0.6)
        else:
            # Prefer three lines unless that costs more than 20% in size
            # over four (a lone short word on its own line reads badly).
            f, lines = fit_headline(d, headline, W * text_frac, H * 0.09, max_lines=4, floor=0.6)
            f3, lines3 = fit_headline(d, headline, W * text_frac * 1.15, H * 0.09, max_lines=3, floor=0.6)
            if len(lines3) <= 3 and f3.size >= f.size * 0.8:
                f, lines = f3, lines3
        asc, desc = f.getmetrics()
        text_h = round((asc + desc) * 1.08) * len(lines) - round((asc + desc) * 0.08)
        text_w = max(d.textlength(l, font=f) for l in lines)
        eb = None
        if eyebrow:
            ef = font(f.size * 0.45, weight=510)
            e_asc, e_desc = ef.getmetrics()
            e_gap = round(f.size * 0.30)
            text_w = max(text_w, d.textlength(eyebrow, font=ef))
            eb = (ef, e_asc + e_desc + e_gap)
            text_h += eb[1]
        gap = W * 0.04
        if bleed:
            # Phone 1.1x the canvas height, top at 12.5%, bottom cropped.
            sw = H * 1.10 / (ratio + 2 * b)
        else:
            room_w = W * 0.88 - text_w - gap
            sw = min(room_w / (1 + 2 * b * short), H * 0.80 / (ratio + 2 * b * short))
        body = device(shot, round(sw), kind)
        x0 = (W - (text_w + gap + body.width)) / 2
        x = x0 + text_w + gap
        y = H * 0.125 if bleed else (H - body.height) / 2
        text_y = (H - text_h) / 2 - desc / 2
        if bleed:
            # Centre the headline on the visible part of the phone.
            text_y = (y + H) / 2 - text_h / 2 - desc / 2
        draw_text = (lines, f, x0, text_w, text_y, eyebrow, eb)
    place(canvas, body, x, y)
    if draw_text:
        lines, f, tx, tw, ty, eyebrow, eb = draw_text
        if eyebrow:
            d.text((tx, ty), eyebrow, font=eb[0], fill=pal["ink"])
            ty += eb[1]
        draw_lines(d, lines, f, pal["ink"], tx, tw, ty, "left")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    canvas.convert("RGB").save(out, "PNG", optimize=True)
    return out


def latest(path):
    """A raw is never overwritten; a re-capture is saved as -v2, -v3... Use the newest."""
    base, ext = os.path.splitext(path)
    n, best = 2, path
    while os.path.exists(f"{base}-v{n}{ext}"):
        best = f"{base}-v{n}{ext}"
        n += 1
    return best


def contact_sheet(folder):
    """One row of every image in a set, on neutral grey, beside the set."""
    files = sorted(f for f in os.listdir(folder) if f.endswith(".png"))
    if not files:
        return None
    ims = [Image.open(os.path.join(folder, f)).convert("RGB") for f in files]
    h = 900 if ims[0].height >= ims[0].width else 560
    thumbs = [im.resize((round(im.width * h / im.height), h), Image.LANCZOS) for im in ims]
    gap = 24
    sheet = Image.new("RGB", (sum(t.width for t in thumbs) + gap * (len(thumbs) + 1), h + 2 * gap), (236, 236, 238))
    x = gap
    for t in thumbs:
        sheet.paste(t, (x, gap))
        x += t.width + gap
    out = os.path.join(os.path.dirname(folder.rstrip("/")), f"contact-{os.path.basename(folder.rstrip('/'))}.png")
    sheet.save(out, "PNG", optimize=True)
    return out


# Raw captures live in raw/<set>/<NN-scene>-<light|dark>.png.
IPHONE, IPAD = (1320, 2868), (2064, 2752)
DUO_OP, DUO_OL, DUO_IP, DUO_IL = (1398, 2034), (2034, 1398), (2007, 2853), (2853, 2007)
USABLE = "Know your real usable space"
COMPARE = "Every system, same drives"
SAVED = "See what your next drive adds"
REBUILD = "Warns you before a risky rebuild"
DUO = "Built for iPhone Duo"

# (store set, file name, raw path under RAW, size, background, device, headline)
SHOTS = [
    ("iphone-1320x2868", "01-usable-space", "iphone-1320x2868/01-usable-space-light.png", IPHONE, "orange", "iphone", USABLE),
    ("iphone-1320x2868", "02-compare-systems", "iphone-1320x2868/02-compare-systems-light.png", IPHONE, "indigo", "iphone", COMPARE),
    ("iphone-1320x2868", "03-saved-setup", "iphone-1320x2868/03-saved-setup-light.png", IPHONE, "orange", "iphone", SAVED),
    ("iphone-1320x2868", "04-rebuild-caution", "iphone-1320x2868/04-rebuild-caution-dark.png", IPHONE, "indigo", "iphone", REBUILD),
    ("iphone-1320x2868", "05-invalid-fix", "iphone-1320x2868/05-invalid-fix-light.png", IPHONE, "orange", "iphone", "One tap to a valid setup"),
    ("iphone-1320x2868", "06-thirty-bays", "iphone-1320x2868/06-thirty-bays-light.png", IPHONE, "indigo", "iphone", "Up to 30 bays, drawn to scale"),
    ("ipad-2064x2752", "01-usable-space", "ipad-2064x2752/01-usable-space-light.png", IPAD, "orange", "ipad", USABLE),
    ("ipad-2064x2752", "02-rebuild-caution", "ipad-2064x2752/02-rebuild-caution-dark.png", IPAD, "indigo", "ipad", REBUILD),
    ("ipad-2064x2752", "03-thirty-bays", "ipad-2064x2752/06-thirty-bays-light.png", IPAD, "orange", "ipad", "Up to 30 bays, drawn to scale"),
    ("duo-inner-2853x2007", "01-built-for-duo", "duo-inner-2853x2007/01-usable-space-light.png", DUO_IL, "orange", "duo-inner", DUO),
    ("duo-inner-2853x2007", "02-rebuild-caution", "duo-inner-2853x2007/02-rebuild-caution-dark.png", DUO_IL, "indigo", "duo-inner", REBUILD),
    ("duo-inner-2007x2853", "01-built-for-duo", "duo-inner-2007x2853/01-usable-space-light.png", DUO_IP, "orange", "duo-inner", DUO),
    ("duo-inner-2007x2853", "02-rebuild-caution", "duo-inner-2007x2853/02-rebuild-caution-dark.png", DUO_IP, "indigo", "duo-inner", REBUILD),
    ("duo-outer-1398x2034", "01-usable-space", "duo-outer-1398x2034/01-usable-space-light.png", DUO_OP, "orange", "duo-outer", USABLE),
    ("duo-outer-1398x2034", "02-rebuild-caution", "duo-outer-1398x2034/02-rebuild-caution-dark.png", DUO_OP, "indigo", "duo-outer", REBUILD),
    ("duo-outer-2034x1398", "01-usable-space", "duo-outer-2034x1398/01-usable-space-light.png", DUO_OL, "orange", "duo-outer", USABLE),
    ("duo-outer-2034x1398", "02-rebuild-caution", "duo-outer-2034x1398/02-rebuild-caution-dark.png", DUO_OL, "indigo", "duo-outer", REBUILD),
]

# App Store Connect also takes 1206x2622 and 1179x2556 for iPhone. Same six
# images, laid out natively from the Pro Max raws (aspect ratios match to 0.2%).
for _size in ((1206, 2622), (1179, 2556)):
    SHOTS += [(f"iphone-{_size[0]}x{_size[1]}",) + shot[1:3] + (_size,) + shot[4:]
              for shot in SHOTS if shot[0] == "iphone-1320x2868"]


# 1.7.1: the iPhone and iPad sets in every other language the app ships in,
# captured by capture_localized.sh, and Duo by capture_duo.sh. Terms follow each
# language's own strings in the app (Bahías, Baies, Alloggiamenti, ベイ…).
FIX = "One tap to a valid setup"
BAYS = "Up to 30 bays, drawn to scale"
HEADLINES = {
    "es": {USABLE: "Conoce tu espacio útil real", COMPARE: "Todos los sistemas, los mismos discos",
           SAVED: "Mira cuánto añade tu próximo disco", REBUILD: "Te avisa antes de una reconstrucción arriesgada",
           FIX: "Un toque para una configuración válida", BAYS: "Hasta 30 bahías, a escala"},
    "fr": {USABLE: "Votre espace utile réel", COMPARE: "Tous les systèmes, mêmes disques",
           SAVED: "Ce qu’apporte votre prochain disque", REBUILD: "Prévenu avant une reconstruction risquée",
           FIX: "Une configuration valide en un geste", BAYS: "Jusqu’à 30 baies, à l’échelle"},
    "it": {USABLE: "Scopri il tuo spazio utile reale", COMPARE: "Tutti i sistemi, stessi dischi",
           SAVED: "Scopri cosa aggiunge il prossimo disco", REBUILD: "Ti avvisa prima di una ricostruzione rischiosa",
           FIX: "Una configurazione valida in un tocco", BAYS: "Fino a 30 alloggiamenti, in scala"},
    "ja": {USABLE: "本当の|使用可能容量が|わかる", COMPARE: "同じドライブで|全システムを|比較",
           SAVED: "次のドライブで|増える容量が|わかる", REBUILD: "危険な|再構築の|前に|警告",
           FIX: "ワンタップで|正しい構成に", BAYS: "最大30ベイを|実寸どおりに|表示"},
    "de": {USABLE: "Dein echter nutzbarer Speicher", COMPARE: "Alle Systeme, dieselben Laufwerke",
           SAVED: "Sieh, was dein nächstes Laufwerk bringt", REBUILD: "Warnt dich vor einem riskanten Rebuild",
           FIX: "Mit einem Tipp zum gültigen Setup", BAYS: "Bis zu 30 Schächte, maßstabsgetreu"},
    "zh-Hant": {USABLE: "掌握|真正的|可用容量", COMPARE: "同樣的硬碟，|比較所有系統",
                SAVED: "看看|下一顆硬碟|能多出多少", REBUILD: "在有風險的|重建前|提醒你",
                FIX: "一點即可|修正配置", BAYS: "最多30個硬碟槽，|依比例繪製"},
    "zh-Hans": {USABLE: "掌握|真正的|可用容量", COMPARE: "同样的硬盘，|比较所有系统",
                SAVED: "看看|下一块硬盘|能多出多少", REBUILD: "在有风险的|重建前|提醒你",
                FIX: "轻点即可|修正配置", BAYS: "最多30个盘位，|按比例绘制"},
    "ko": {USABLE: "실제 사용 가능 용량을 한눈에", COMPARE: "같은 드라이브로 모든 시스템 비교",
           SAVED: "다음 드라이브로 늘어나는 용량 확인", REBUILD: "위험한 재구축 전에 미리 경고",
           FIX: "탭 한 번으로 올바른 구성", BAYS: "최대 30개 베이를 실제 비율로"},
    "pt-BR": {USABLE: "Saiba seu espaço útil real", COMPARE: "Todos os sistemas, os mesmos discos",
              SAVED: "Veja quanto o próximo disco acrescenta", REBUILD: "Avisa antes de uma reconstrução arriscada",
              FIX: "Um toque para uma configuração válida", BAYS: "Até 30 baias, em escala"},
}
HEADLINES["ru"] = {
    USABLE: "Узнайте реальную полезную ёмкость",
    COMPARE: "Все системы на одних и тех же дисках",
    SAVED: "Посмотрите, что даст новый диск",
    REBUILD: "Предупреждает о риске восстановления",
    FIX: "Рабочая конфигурация одним касанием",
    BAYS: "До 30 отсеков в точном масштабе",
}
for _lang, _text in {
    "es": "Hecho para iPhone Duo", "fr": "Conçu pour iPhone Duo", "it": "Progettato per iPhone Duo",
    "ja": "iPhone Duoに|最適化", "de": "Entwickelt für iPhone Duo", "zh-Hant": "專為|iPhone Duo|打造",
    "zh-Hans": "专为|iPhone Duo|打造", "ko": "iPhone Duo에 최적화", "pt-BR": "Feito para iPhone Duo",
    "ru": "Создано для iPhone Duo",
}.items():
    HEADLINES[_lang][DUO] = _text
LOCALIZED_SETS = ("iphone-", "ipad-", "duo-")  # a Duo set is composed once its raws exist
# The localized usable-space capture is unscrolled, with the large title
# showing, so its key content (“16 TB” through “Drive Failures Tolerated”)
# sits lower than in the English one.
LOCALIZED_HEADER_KEY = (0.05, 0.185, 0.95, 0.52)

# Header / search images. Apple's templates mark an "Art Safe Area": the only
# part every placement shows (the iPhone product page crops a header to its
# centre and covers top and bottom). Rects are (x0, y0, x1, y1) in pixels,
# from the official PSDs; 1920x1280 scales the 3840x2560 rect.
SAFE_HEADER_21x9 = (1097, 493, 2743, 1154)     # 3840x1646
SAFE_UNIVERSAL_16x9 = (1921, 660, 3323, 1622)  # 5244x2950, header and search; sits high
SAFE_SEARCH_3x2 = (836, 765, 3004, 1795)       # 3840x2560
SAFE_RECTS = {
    (3840, 1646): SAFE_HEADER_21x9,
    (5244, 2950): SAFE_UNIVERSAL_16x9,
    (3840, 2560): SAFE_SEARCH_3x2,
    (1920, 1280): tuple(v / 2 for v in SAFE_SEARCH_3x2),
}

# The key content of each header raw, as fractions of the screen: the part
# that must land inside the safe area. iPhone NAS: from “16 TB” through
# “Drive Failures Tolerated”. Duo inner landscape: both columns, from the
# capacity card's top through “Drive Failures Tolerated”.
HEADER_RAW = "iphone-1320x2868/01-usable-space-light.png"
DUO_HEADER_RAW = "duo-inner-2853x2007/01-usable-space-light.png"
KEY_CONTENT = {
    HEADER_RAW: (0.05, 0.115, 0.95, 0.425),
    DUO_HEADER_RAW: (0.02, 0.17, 0.91, 0.665),
}
DEBUG_DIR = "/tmp/raid-assets/debug"


def compose_centered(raw, out, size, kind, headline, key, debug=False):
    """Full-bleed header / search art: the device centred on the safe area,
    sized so its key content fills (but stays inside) the safe rect, free to
    run off the canvas. With `headline`, the line is centred across the top
    of the safe rect and the key content fits beneath it."""
    W, H = size
    sx0, sy0, sx1, sy1 = SAFE_RECTS[size]
    pal = BACKGROUNDS["paper" if DATASHEET else "orange"]
    canvas = Image.new("RGBA", size, pal["bg"] + (255,))
    d = ImageDraw.Draw(canvas)
    shot = Image.open(raw)
    spec = DEVICES[kind]
    ratio = shot.height / shot.width
    kx0, ky0, kx1, ky1 = key
    inset = 0.03  # breathing room inside the safe rect
    bx0, by0, bx1, by1 = sx0 + (sx1 - sx0) * inset, sy0 + (sy1 - sy0) * inset, sx1 - (sx1 - sx0) * inset, sy1 - (sy1 - sy0) * inset
    lines = None
    if headline:
        check_copy(headline)
        f, lines = fit_headline(d, headline, bx1 - bx0, (sy1 - sy0) * 0.16, max_lines=1, floor=0.5)
        asc, desc = f.getmetrics()
        text_top = by0
        by0 = by0 + asc + desc + (sy1 - sy0) * 0.06
        # The whole top of the device sits below the headline, never under it.
        ky0 = -spec["bezel"] * min(1, 1 / ratio) / ratio
    # Screen width so the key band fits the box both ways.
    sw = min((bx1 - bx0) / (kx1 - kx0), (by1 - by0) / ((ky1 - ky0) * ratio))
    body = device(shot, round(sw), kind)
    bezel = (body.width - round(sw)) / 2
    sh = body.height - 2 * bezel
    cx = (sx0 + sx1) / 2
    key_mid = (ky0 + ky1) / 2 * sh
    x = cx - body.width / 2
    y = (by0 + by1) / 2 - key_mid - bezel
    place(canvas, body, x, y)
    if lines:
        draw_lines(d, lines, f, pal["ink"], bx0, bx1 - bx0, text_top - desc / 4, "center")
    os.makedirs(os.path.dirname(out), exist_ok=True)
    canvas.convert("RGB").save(out, "PNG", optimize=True)
    if debug:
        os.makedirs(DEBUG_DIR, exist_ok=True)
        name = os.path.splitext(os.path.basename(out))[0]
        dbg = canvas.convert("RGB")
        dd = ImageDraw.Draw(dbg)
        lw = max(2, W // 640)
        dd.rectangle([sx0, sy0, sx1, sy1], outline=(0, 200, 0), width=lw)
        key = [x + bezel + kx0 * sw, y + bezel + ky0 * sh, x + bezel + kx1 * sw, y + bezel + ky1 * sh]
        dd.rectangle(key, outline=(220, 0, 160), width=lw)
        dbg.save(os.path.join(DEBUG_DIR, f"{name}-safe.png"))
        # Crude iPhone preview: the safe rect plus a 6% margin of the width.
        m = W * 0.06
        dbg_crop = canvas.convert("RGB").crop((max(0, sx0 - m), max(0, sy0 - m * 0.5), min(W, sx1 + m), min(H, sy1 + m * 0.5)))
        dbg_crop.save(os.path.join(DEBUG_DIR, f"{name}-phone-preview.png"))
    return out


# (file name, size, raw, device, headline). 21:9 is the product page header;
# 16:9 is the universal asset (header and search); 3:2 is search only.
HEADERS = [
    ("header-3840x1646", (3840, 1646), HEADER_RAW, "iphone", None),
    ("header-3840x1646-duo", (3840, 1646), DUO_HEADER_RAW, "duo-inner", None),
    ("header-5244x2950", (5244, 2950), HEADER_RAW, "iphone", None),
    ("header-5244x2950-duo", (5244, 2950), DUO_HEADER_RAW, "duo-inner", None),
    ("header-3840x2560", (3840, 2560), HEADER_RAW, "iphone", USABLE),
    ("header-1920x1280", (1920, 1280), HEADER_RAW, "iphone", USABLE),
]


def main():
    p = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    p.add_argument("--only", help="render only shots whose store set or file name contains this")
    p.add_argument("--headers", action="store_true", help="also render the header / search images")
    p.add_argument("--contact", action="store_true", help="also write a contact sheet per set")
    p.add_argument("--debug-safe", action="store_true",
                   help=f"with --headers, also write safe-area overlays and phone-preview crops to {DEBUG_DIR}")
    p.add_argument("--raw")
    p.add_argument("--out")
    p.add_argument("--size", help="WxH, e.g. 1320x2868")
    p.add_argument("--bg", choices=sorted(BACKGROUNDS))
    p.add_argument("--device", choices=sorted(DEVICES), default="iphone")
    p.add_argument("--headline")
    p.add_argument("--lang", choices=sorted(HEADLINES) + ["en"], help="localized iPhone and iPad sets, from marketing/screenshots/<version>/raw/<lang>")
    p.add_argument("--version", default="1.7.1",
                   help="the folder under marketing/screenshots; 2.0 and later use the Datasheet look and keep English under <version>/raw/en too")
    a = p.parse_args()
    global RAW, OUT, LANG, DATASHEET
    DATASHEET = tuple(int(v) for v in a.version.split(".")[:2]) >= (2, 0)
    shots = SHOTS
    if DATASHEET and (a.lang or "en") == "en":
        a.lang = None
        RAW = os.path.join(REPO, "marketing/screenshots", a.version, "raw/en")
        OUT = os.path.join(REPO, "marketing/screenshots", a.version, "store/en")
    if a.lang == "en":
        p.error("English before 2.0 is the 1.7.0 set: run without --lang")
    if a.lang:
        LANG = a.lang
        RAW = os.path.join(REPO, "marketing/screenshots", a.version, "raw", a.lang)
        OUT = os.path.join(REPO, "marketing/screenshots", a.version, "store", a.lang)
        table = HEADLINES[a.lang]
        shots = [s[:6] + (table[s[6]],) for s in SHOTS if s[0].startswith(LOCALIZED_SETS)]
    if a.raw:
        if not (a.out and a.size and a.bg and a.headline):
            p.error("--raw needs --out, --size, --bg and --headline")
        w, h = (int(v) for v in a.size.lower().split("x"))
        print(compose(a.raw, a.out, (w, h), a.bg, a.headline, a.device))
        return
    sets = set()
    for folder, name, raw, size, bg, kind, headline in shots:
        if a.only and a.only not in folder and a.only not in name:
            continue
        src = latest(os.path.join(RAW, raw))
        if not os.path.exists(src):
            print(f"skip {folder}/{name}: missing {src}", file=sys.stderr)
            continue
        print(compose(src, os.path.join(OUT, folder, f"{name}.png"), size, bg, headline, kind))
        sets.add(folder)
    if a.headers:
        headers = HEADERS
        if a.lang:
            # The iPhone headers from this language's own capture; Duo's stay English.
            headers = [(n, size, raw, kind, HEADLINES[a.lang][h] if h else None)
                       for n, size, raw, kind, h in HEADERS if kind == "iphone"]
        for name, size, raw, kind, headline in headers:
            src = latest(os.path.join(RAW, raw))
            if not os.path.exists(src):
                print(f"skip header/{name}: missing {src}", file=sys.stderr)
                continue
            out = os.path.join(OUT, "header", f"{name}.png")
            key = LOCALIZED_HEADER_KEY if a.lang else KEY_CONTENT[raw]
            print(compose_centered(src, out, size, kind, headline, key, debug=a.debug_safe))
        sets.add("header")
    if a.contact:
        for folder in sorted(sets):
            sheet = contact_sheet(os.path.join(OUT, folder))
            if sheet:
                print(sheet)


if __name__ == "__main__":
    main()
