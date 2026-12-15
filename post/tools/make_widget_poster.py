# -*- coding: utf-8 -*-
"""
Night Sea · desktop widget family poster (1080x1920).

Uses real card assets cropped from the app's home-screen captures:
  4x4 large / 2x4 playback / 2x4 lyrics / 2x2 / 1x2 controls / 1x2 compact

Run:
  python tools/make_widget_poster.py
"""

from __future__ import annotations

from pathlib import Path

from PIL import Image, ImageDraw, ImageFilter, ImageFont

ROOT = Path(__file__).resolve().parent.parent
CARDS = ROOT / "assets" / "cards-real"
OUT = ROOT / "out" / "widget-poster"
ICON = ROOT.parent / "post3" / "assets" / "icon.png"

W, H = 1080, 1920
S = 2

FONT_SANS = r"C:\Windows\Fonts\HarmonyOS_Sans_SC_Regular.ttf"
FONT_MED = r"C:\Windows\Fonts\HarmonyOS_Sans_SC_Medium.ttf"
FONT_BOLD = r"C:\Windows\Fonts\HarmonyOS_Sans_SC_Bold.ttf"
FONT_MONO = r"C:\Windows\Fonts\consola.ttf"
FONT_MONO_B = r"C:\Windows\Fonts\consolab.ttf"

BG = (10, 12, 14)
WHITE = (238, 243, 239)
GRAY = (132, 143, 136)
DIM = (72, 82, 76)
LIME = (198, 255, 74)
GRID = (120, 150, 132)


def px(v: float) -> int:
    return int(round(v * S))


def font(path: str, size: float) -> ImageFont.FreeTypeFont:
    return ImageFont.truetype(path, px(size))


def text_w(d: ImageDraw.ImageDraw, text: str, fnt) -> float:
    return d.textlength(text, font=fnt) / S


def wrap(d, text, fnt, max_w):
    lines, cur = [], ""
    for word in text.split(" "):
        cand = word if not cur else cur + " " + word
        if text_w(d, cand, fnt) <= max_w or not cur:
            cur = cand
        else:
            lines.append(cur)
            cur = word
    if cur:
        lines.append(cur)
    return lines


def draw_tracked(d, xy, text, fnt, fill, tracking=0.0):
    x, y = px(xy[0]), px(xy[1])
    for ch in text:
        d.text((x, y), ch, font=fnt, fill=fill)
        x += d.textlength(ch, font=fnt) + px(tracking)


def background() -> Image.Image:
    sw, sh = px(W), px(H)
    img = Image.new("RGB", (sw, sh), BG).convert("RGBA")
    layer = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    d = ImageDraw.Draw(layer)

    for x in range(0, W + 1, 60):
        a = 16 if x % 300 == 0 else 9
        d.line((px(x), 0, px(x), sh), fill=(*GRID, a), width=px(0.6))
    for y in range(0, H + 1, 60):
        a = 14 if y % 300 == 0 else 8
        d.line((0, px(y), sw, px(y)), fill=(*GRID, a), width=px(0.6))
    for x in (90, 990):
        d.line((px(x), 0, px(x), sh), fill=(*LIME, 26), width=px(0.8))
    for y in range(0, H, 60):
        d.line((0, px(y), px(8), px(y)), fill=(*LIME, 70), width=px(0.8))
        d.line((sw - px(8), px(y), sw, px(y)), fill=(*GRID, 55), width=px(0.8))

    img = Image.alpha_composite(img, layer)
    # subtle green glow behind the card cluster
    glow = Image.new("RGBA", (sw, sh), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glow)
    gd.ellipse((px(60), px(300), px(1020), px(1120)), fill=(37, 106, 60, 28))
    glow = glow.filter(ImageFilter.GaussianBlur(px(120)))
    return Image.alpha_composite(img, glow)


def card(name: str, x: int, y: int, w: int, h: int, label: str, note: str | None = None):
    im = Image.open(CARDS / f"{name}.png").convert("RGBA")
    tw, th = px(w), px(h)
    im = im.resize((tw, th), Image.LANCZOS)
    # soft shadow
    sh = Image.new("RGBA", (px(W), px(H)), (0, 0, 0, 0))
    sd = ImageDraw.Draw(sh)
    sd.rounded_rectangle((px(x), px(y) + px(10), px(x + w), px(y + h) + px(10)),
                         radius=px(24), fill=(0, 0, 0, 190))
    sh = sh.filter(ImageFilter.GaussianBlur(px(18)))
    # caller composites the returned layers
    return im, sh, (x, y, w, h, label, note)


def bracket(d, x, y, w, h, length=16):
    for cx, cy, sx, sy in ((x, y, 1, 1), (x + w, y, -1, 1), (x, y + h, 1, -1), (x + w, y + h, -1, -1)):
        d.line((px(cx), px(cy), px(cx + sx * length), px(cy)), fill=(*LIME, 210), width=px(1.1))
        d.line((px(cx), px(cy), px(cx), px(cy + sy * length)), fill=(*LIME, 210), width=px(1.1))


def build(lang: str):
    img = background()
    d = ImageDraw.Draw(img)

    # ---------------------------------------------------------------- header
    icon_px = px(44)
    icon = Image.open(ICON).convert("RGB").resize((icon_px, icon_px), Image.LANCZOS)
    mask = Image.new("L", (icon_px, icon_px), 0)
    ImageDraw.Draw(mask).rounded_rectangle((0, 0, icon_px - 1, icon_px - 1), radius=px(10), fill=255)
    icon = icon.convert("RGBA")
    icon.putalpha(mask)
    img.alpha_composite(icon, (px(64), px(52)))
    overlay = Image.new("RGBA", img.size, (0, 0, 0, 0))
    d = ImageDraw.Draw(overlay)

    brand = "夜海音乐" if lang == "zh" else "NIGHT SEA"
    d.text((px(120), px(50)), brand, font=font(FONT_BOLD, 26), fill=WHITE)
    d.text((px(120), px(82)), "DESKTOP WIDGETS", font=font(FONT_MONO, 12), fill=(*LIME, 210))
    d.text((px(900), px(52)), "05 / 06", font=font(FONT_MONO_B, 13), fill=(*LIME, 220))
    d.text((px(900), px(76)), "APPGALLERY · 1080×1920", font=font(FONT_MONO, 10), fill=(*GRAY, 210))

    if lang == "zh":
        head = "桌面上的六块小屏幕"
        sub = "从 1×2 到 4×4，播放、暂停、看歌词，不用打开 App。"
    else:
        head = "SIX WIDGETS, ONE TAP AWAY"
        sub = "From 1×2 controls to a 4×4 now-playing board — no need to open the app."

    hf = font(FONT_BOLD, 62 if lang == "zh" else 54)
    d.text((px(64), px(136)), head, font=hf, fill=WHITE)

    sf = font(FONT_MED, 25 if lang == "zh" else 22)
    sy = 224
    for line in wrap(d, sub, sf, 900):
        d.text((px(64), px(sy)), line, font=sf, fill=(200, 211, 204, 220))
        sy += 36

    d.text((px(64), px(272)), "BLACK SHEEP · GIN WIGMORE · 01:08 / 03:03",
           font=font(FONT_MONO_B, 11), fill=(*LIME, 225))

    d.line((px(64), px(300), px(1016), px(300)), fill=(*LIME, 120), width=px(1))

    # ---------------------------------------------------------------- cards
    entries = [
        ("4x4-large", 64, 350, 420, 416, "4×4 / LARGE" if lang == "zh" else "4×4 / LARGE", None),
        ("2x4-control", 530, 350, 460, 211, "2×4 / PLAYBACK" if lang == "zh" else "2×4 / PLAYBACK", None),
        ("2x4-lyric", 530, 600, 460, 211, "2×4 / LYRICS" if lang == "zh" else "2×4 / LYRICS", None),
        ("2x2", 530, 850, 220, 218, "2×2 / NOW PLAYING" if lang == "zh" else "2×2 / NOW PLAYING", None),
        ("1x2-controls", 790, 855, 230, 75, "1×2 / CONTROLS" if lang == "zh" else "1×2 / CONTROLS", None),
        ("1x2-compact", 790, 965, 230, 69, "1×2 / COMPACT" if lang == "zh" else "1×2 / COMPACT", None),
    ]

    layers = []
    for name, x, y, w, h, label, note in entries:
        im, sh, meta = card(name, x, y, w, h, label, note)
        layers.append((im, sh, meta))

    for im, sh, meta in layers:
        img.alpha_composite(sh)
    for im, sh, meta in layers:
        img.alpha_composite(im, (px(meta[0]), px(meta[1])))

    for name, x, y, w, h, label, note in entries:
        bracket(d, x - 6, y - 6, w + 12, h + 12, 12)
        d.text((px(x), px(y - 24)), label, font=font(FONT_MONO_B, 12), fill=(*LIME, 225))

    # hero annotation under 4x4
    ann_font = font(FONT_SANS, 12) if lang == "zh" else font(FONT_MONO, 11)
    ann_bold = font(FONT_MED, 13) if lang == "zh" else font(FONT_MONO_B, 12)
    d.text((px(64), px(820)), "封面 + 歌名 + 歌词 + 5 个控制键"
           if lang == "zh" else "COVER + TITLE + LYRICS + 5 CONTROLS",
           font=ann_font, fill=(*GRAY, 230))
    d.text((px(64), px(846)), "完整播放板" if lang == "zh" else "THE FULL BOARD",
           font=ann_bold, fill=(*LIME, 210))

    # ---------------------------------------------------------------- note
    note_y = 1100
    d.line((px(64), px(note_y), px(64), px(note_y + 80)), fill=(*LIME, 220), width=px(4))
    qf = font(FONT_BOLD, 30 if lang == "zh" else 27)
    q = "不打开 App，也能控制播放。" if lang == "zh" else "CONTROL PLAYBACK WITHOUT OPENING THE APP."
    d.text((px(88), px(note_y + 2)), q, font=qf, fill=WHITE)
    qsub = "锁屏、桌面、耳机线控，状态始终同步。" if lang == "zh" else "Home screen, lock screen and headset controls stay in sync."
    d.text((px(88), px(note_y + 46)), qsub, font=font(FONT_MED, 20 if lang == "zh" else 17),
           fill=(*GRAY, 225))

    # ---------------------------------------------------------------- table
    table_y = 1210
    table_head_font = font(FONT_MED, 14) if lang == "zh" else font(FONT_MONO_B, 13)
    d.text((px(64), px(table_y)), "六种尺寸 / 抬手即控" if lang == "zh" else "SIX SIZES / ONE TAP",
           font=table_head_font, fill=(*LIME, 220))
    d.line((px(64), px(table_y + 28), px(1016), px(table_y + 28)), fill=(*GRID, 90), width=px(0.8))

    rows = [
        ("4×4", "LARGE BOARD" if lang == "en" else "大播放板", "Cover, title, lyrics, five controls" if lang == "en" else "封面、歌名、歌词、五个控制键"),
        ("2×4", "PLAYBACK" if lang == "en" else "播放", "Cover, title, transport" if lang == "en" else "封面、歌名、播放控制"),
        ("2×4", "LYRICS" if lang == "en" else "歌词", "Current line + next line + five controls" if lang == "en" else "当前句、下一句、五个控制键"),
        ("2×2", "NOW PLAYING" if lang == "en" else "正在播放", "Cover, title, transport" if lang == "en" else "封面、歌名、播放控制"),
        ("1×2", "CONTROLS" if lang == "en" else "控制", "Previous, play, next" if lang == "en" else "上一首、播放、下一首"),
        ("1×2", "COMPACT" if lang == "en" else "紧凑", "Cover, play, next" if lang == "en" else "封面、播放、下一首"),
    ]
    y = table_y + 52
    for size, name, desc in rows:
        d.text((px(64), px(y)), size, font=font(FONT_MONO_B, 18), fill=(*LIME, 230))
        d.text((px(150), px(y - 2)), name, font=font(FONT_MED, 21), fill=WHITE)
        d.text((px(430), px(y + 1)), desc, font=font(FONT_SANS, 17), fill=(*GRAY, 225))
        d.line((px(64), px(y + 38), px(1016), px(y + 38)), fill=(*GRID, 55), width=px(0.7))
        y += 58

    d.line((px(64), px(1628), px(1016), px(1628)), fill=(*GRID, 80), width=px(0.8))
    d.text((px(64), px(1648)), "HOW TO ADD / 添加到桌面" if lang == "zh" else "HOW TO ADD",
           font=font(FONT_MED, 14) if lang == "zh" else font(FONT_MONO_B, 12),
           fill=(*LIME, 220))

    steps = [
        ("01", "长按桌面空白处" if lang == "zh" else "Long-press home screen"),
        ("02", "选择“服务卡片”" if lang == "zh" else "Choose Service widgets"),
        ("03", "找到“夜海音乐”" if lang == "zh" else "Pick Night Sea"),
    ]
    sx = [64, 380, 696]
    for i, (num, txt) in enumerate(steps):
        x = sx[i]
        d.text((px(x), px(1692)), num, font=font(FONT_MONO_B, 18), fill=(*LIME, 230))
        d.text((px(x + 36), px(1692)), txt, font=font(FONT_MED, 20 if lang == "zh" else 17),
               fill=WHITE)
        if i < 2:
            d.line((px(x + 286), px(1686), px(x + 286), px(1740)), fill=(*GRID, 70), width=px(0.7))

    # ---------------------------------------------------------------- footer
    d.line((px(64), px(1830), px(1016), px(1830)), fill=(*GRID, 80), width=px(0.8))
    d.text((px(64), px(1850)), "NIGHT SEA · HARMONYOS · 6 WIDGET SIZES",
           font=font(FONT_MONO, 10), fill=(*GRAY, 220))
    d.text((px(900), px(1850)), "05 / 06", font=font(FONT_MONO_B, 10), fill=(*LIME, 180))

    img.alpha_composite(overlay)

    out_dir = OUT / lang
    out_dir.mkdir(parents=True, exist_ok=True)
    p = out_dir / "05-widgets-1080x1920.png"
    if p.exists():
        p.unlink()
    img.convert("RGB").resize((W, H), Image.LANCZOS).save(p, optimize=True)
    print("wrote", p)


if __name__ == "__main__":
    build("zh")
    build("en")
