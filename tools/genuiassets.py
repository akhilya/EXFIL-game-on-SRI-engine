#!/usr/bin/env python3
# genuiassets.py — процедурные UI-ассеты EXFIL в стиле Resident Evil / Rusty PS1:
# ржавое железо, старый пергамент, потёртые тонкие рамки без sci-fi,
# алый уголковый курсор RE, виньетка осмотра 3D-предметов и 24 кадра ЭКГ.
import json
import math
import os
import random
import uuid
from PIL import Image, ImageDraw, ImageFilter

OUT = os.path.join('exfil', 'content', 'ui')
ICON = os.path.join(OUT, 'icons')
GRUNGE = os.path.join(OUT, 'grunge')
ECG = os.path.join(OUT, 'ecg')
os.makedirs(ICON, exist_ok=True)
os.makedirs(GRUNGE, exist_ok=True)
os.makedirs(ECG, exist_ok=True)

# Тёплая ржавая палитра Resident Evil / Silent Hill PS1 (никакого синего металла и sci-fi)
BONE = (218, 204, 182, 255)
RUST = (138, 76, 46, 255)
RUST_DARK = (74, 42, 26, 255)
OXIDE = (88, 198, 96, 255)
AMBER = (214, 156, 54, 255)
RED = (184, 38, 30, 255)
S = 32

BAYER4 = (
    (0, 8, 2, 10),
    (12, 4, 14, 6),
    (3, 11, 1, 9),
    (15, 7, 13, 5),
)


def meta_for(path, kind='texture'):
    rel = os.path.relpath(path, 'exfil/content').replace(chr(92), '/')
    asset_id = str(uuid.uuid5(uuid.NAMESPACE_URL, 'exfil-ui/' + rel))
    meta = {'version': 1, 'id': asset_id, 'kind': kind}
    with open(path + '.meta', 'w', encoding='utf-8') as f:
        json.dump(meta, f, indent=2)
        f.write('\n')


def save(img, name, subdir='icons'):
    path = os.path.join(OUT, subdir, name + '.png')
    img.save(path)
    meta_for(path)
    return path


def canvas(size=S):
    return Image.new('RGBA', (size, size), (0, 0, 0, 0))


def finish(img):
    alpha = img.getchannel('A')
    shadow_alpha = alpha.point(lambda a: int(a * 0.9))
    shadow = Image.new('RGBA', img.size, (6, 4, 3, 255))
    shadow.putalpha(shadow_alpha)
    out = Image.new('RGBA', img.size, (0, 0, 0, 0))
    out.alpha_composite(shadow, (2, 2))
    out.alpha_composite(shadow, (1, 1))
    out.alpha_composite(img)
    return out


def rust_noise(x, y, seed=17):
    v = math.sin(x * 0.19 + seed) * math.cos(y * 0.23 - seed * 0.7)
    v += 0.5 * math.sin((x + y) * 0.11 + seed * 1.9)
    return v  # roughly [-1.5, 1.5]


# ---------------- 9-slice ржавые / потёртые рамки Resident Evil ----------------

def psx_panel(w=64, h=64, accent='rust'):
    """Безрамочная дымчатая ржавая подложка с мягким размытым краем."""
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    rng = random.Random(1996 if accent == 'rust' else (1998 if accent == 'red' else 1999))
    if accent == 'red':
        base = (28, 9, 8)
        rust_c = (64, 18, 14)
    elif accent == 'green':
        base = (12, 20, 12)
        rust_c = (28, 44, 26)
    else:
        base = (16, 11, 9)
        rust_c = (48, 24, 15)

    for y in range(h):
        for x in range(w):
            rn = max(0.0, rust_noise(x, y, 7) * 0.35 + 0.15)
            grain = rng.randint(-2, 2)
            r = max(0, min(255, int(base[0] * (1 - rn) + rust_c[0] * rn + grain)))
            g = max(0, min(255, int(base[1] * (1 - rn) + rust_c[1] * rn + grain)))
            b = max(0, min(255, int(base[2] * (1 - rn) + rust_c[2] * rn + grain)))
            px[x, y] = (r, g, b, 255)

    mask = Image.new('L', (w, h), 0)
    md = ImageDraw.Draw(mask)
    md.rectangle([6, 6, w - 7, h - 7], fill=228)
    mask = mask.filter(ImageFilter.GaussianBlur(5))
    img.putalpha(mask)
    return img


def psx_slot(w=64, h=64):
    """Безрамочная тёплая тёмная ячейка сетки инвентаря (явно читается на фоне)."""
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    rng = random.Random(404)
    cx, cy = w * 0.5, h * 0.5
    for y in range(h):
        for x in range(w):
            dx = (x - cx) / cx
            dy = (y - cy) / cy
            dist = min(1.0, math.sqrt(dx * dx + dy * dy))
            g = rng.randint(-2, 2)
            r = max(0, int(20 + 12 * dist + g))
            gr = max(0, int(14 + 9 * dist + g))
            b = max(0, int(11 + 6 * dist + g))
            px[x, y] = (r, gr, b, 255)
    mask = Image.new('L', (w, h), 0)
    md = ImageDraw.Draw(mask)
    md.rectangle([2, 2, w - 3, h - 3], fill=215)
    mask = mask.filter(ImageFilter.GaussianBlur(2))
    img.putalpha(mask)
    return img


def psx_slot_empty(w=64, h=64):
    """Плейсхолдер пустого слота: тёплая подложка + мягкий крестик и угловые точки без обводок."""
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    rng = random.Random(405)
    cx, cy = w * 0.5, h * 0.5
    for y in range(h):
        for x in range(w):
            dx = (x - cx) / cx
            dy = (y - cy) / cy
            dist = min(1.0, math.sqrt(dx * dx + dy * dy))
            g = rng.randint(-2, 2)
            r = max(0, int(18 + 10 * dist + g))
            gr = max(0, int(13 + 7 * dist + g))
            b = max(0, int(10 + 5 * dist + g))
            px[x, y] = (r, gr, b, 255)
    mask = Image.new('L', (w, h), 0)
    md = ImageDraw.Draw(mask)
    md.rectangle([2, 2, w - 3, h - 3], fill=195)
    mask = mask.filter(ImageFilter.GaussianBlur(2))
    img.putalpha(mask)

    glyph = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    gd = ImageDraw.Draw(glyph)
    icx, icy = w // 2, h // 2
    gd.line([(icx - 5, icy), (icx + 5, icy)], fill=(92, 68, 52, 115), width=2)
    gd.line([(icx, icy - 5), (icx, icy + 5)], fill=(92, 68, 52, 115), width=2)
    for px_c, py_c in ((8, 8), (w - 9, 8), (8, h - 9), (w - 9, h - 9)):
        gd.rectangle([px_c, py_c, px_c + 1, py_c + 1], fill=(104, 74, 54, 110))
    glyph = glyph.filter(ImageFilter.GaussianBlur(0.8))
    return Image.alpha_composite(img, glyph)


def psx_btn(w=64, h=32, hover=False):
    """Безрамочная дымчатая кнопка действий с мягким размытием."""
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    rng = random.Random(77 if hover else 33)
    if hover:
        top_c, bot_c = (92, 24, 18), (48, 12, 9)
        max_a = 185
        blur_r = 4
    else:
        top_c, bot_c = (28, 19, 14), (16, 11, 8)
        max_a = 120
        blur_r = 3
    for y in range(h):
        t = y / max(1, h - 1)
        for x in range(w):
            g = rng.randint(-2, 2)
            r = max(0, min(255, int(top_c[0] * (1 - t) + bot_c[0] * t + g)))
            gr = max(0, min(255, int(top_c[1] * (1 - t) + bot_c[1] * t + g)))
            b = max(0, min(255, int(top_c[2] * (1 - t) + bot_c[2] * t + g)))
            px[x, y] = (r, gr, b, 255)
    mask = Image.new('L', (w, h), 0)
    md = ImageDraw.Draw(mask)
    md.rectangle([4, 3, w - 5, h - 4], fill=max_a)
    mask = mask.filter(ImageFilter.GaussianBlur(blur_r))
    img.putalpha(mask)
    return img


def psx_header(w=64, h=32):
    img = Image.new('RGBA', (w, h), (16, 11, 9, 180))
    mask = Image.new('L', (w, h), 0)
    md = ImageDraw.Draw(mask)
    md.rectangle([2, 2, w - 3, h - 3], fill=180)
    mask = mask.filter(ImageFilter.GaussianBlur(3))
    img.putalpha(mask)
    return img


def psx_select():
    """Мягкое размытое багрово-ржавое свечение выделенной ячейки (без резких линий)."""
    w, h = 64, 64
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.rectangle([6, 6, w - 7, h - 7], fill=(156, 36, 26, 118))
    for cx, cy in ((8, 8), (w - 9, 8), (8, h - 9), (w - 9, h - 9)):
        d.ellipse([cx - 5, cy - 5, cx + 5, cy + 5], fill=(212, 64, 44, 150))
    return img.filter(ImageFilter.GaussianBlur(6))


def psx_stage():
    """Тёплое ламповое пятно осмотра 3D-предмета, плавно тающее к краям без рамок."""
    w, h = 128, 128
    img = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    px = img.load()
    cx, cy = w * 0.5, h * 0.5
    rng = random.Random(512)
    for y in range(h):
        for x in range(w):
            dx = (x - cx) / cx
            dy = (y - cy) / cy
            dist = math.sqrt(dx * dx + dy * dy)
            lamp = max(0.0, 1.0 - dist) ** 1.8
            g = rng.randint(-1, 1)
            r = int(22 + lamp * 38 + g)
            gr = int(14 + lamp * 24 + g)
            b = int(10 + lamp * 16 + g)
            a = int(max(0.0, min(255.0, lamp * 225)))
            px[x, y] = (max(0, min(255, r)), max(0, min(255, gr)), max(0, min(255, b)), a)
    return img


# ---------------- 8-кадровый ЭКГ-монитор Resident Evil (тёмное старое стекло) ----------------

def ecg_wave_y(u, mode):
    if mode == 'fine':
        p = u % 1.0
        if 0.18 <= p < 0.24:
            return -0.18 * math.sin((p - 0.18) / 0.06 * math.pi)
        if 0.28 <= p < 0.31:
            return 0.22 * math.sin((p - 0.28) / 0.03 * math.pi)
        if 0.31 <= p < 0.36:
            return -0.92 * math.sin((p - 0.31) / 0.05 * math.pi)
        if 0.36 <= p < 0.40:
            return 0.42 * math.sin((p - 0.36) / 0.04 * math.pi)
        if 0.48 <= p < 0.58:
            return -0.26 * math.sin((p - 0.48) / 0.10 * math.pi)
        return 0.0
    elif mode == 'caution':
        p = (u * 1.45) % 1.0
        if 0.20 <= p < 0.25:
            return 0.25 * math.sin((p - 0.20) / 0.05 * math.pi)
        if 0.25 <= p < 0.31:
            return -0.85 * math.sin((p - 0.25) / 0.06 * math.pi)
        if 0.31 <= p < 0.36:
            return 0.48 * math.sin((p - 0.31) / 0.05 * math.pi)
        if 0.45 <= p < 0.56:
            return -0.32 * math.sin((p - 0.45) / 0.11 * math.pi)
        return 0.04 * math.sin(u * 28.0)
    else:
        p = (u * 2.1) % 1.0
        if 0.15 <= p < 0.21:
            return -0.95 * math.sin((p - 0.15) / 0.06 * math.pi)
        if 0.21 <= p < 0.27:
            return 0.62 * math.sin((p - 0.21) / 0.06 * math.pi)
        if 0.36 <= p < 0.44:
            return -0.45 * math.sin((p - 0.36) / 0.08 * math.pi)
        return 0.09 * math.sin(u * 45.0)


def render_ecg_frame(mode, frame_idx, frames=8):
    w, h = 152, 42
    if mode == 'fine':
        bg = (10, 12, 9)
        grid = (20, 32, 19)
        wave = (78, 214, 96)
        glow = (34, 118, 46)
        head = (212, 246, 210)
    elif mode == 'caution':
        bg = (16, 12, 7)
        grid = (38, 28, 14)
        wave = (224, 166, 46)
        glow = (132, 92, 22)
        head = (250, 232, 180)
    else:
        bg = (18, 8, 7)
        grid = (46, 16, 14)
        wave = (218, 46, 36)
        glow = (132, 22, 18)
        head = (248, 198, 186)

    img = Image.new('RGBA', (w, h), (*bg, 225))
    px = img.load()
    for y in range(h):
        scan = -2 if (y % 2 == 1) else 1
        for x in range(w):
            is_grid = (x % 14 == 0 or y % 14 == 0)
            c = grid if is_grid else bg
            px[x, y] = (max(0, c[0] + scan), max(0, c[1] + scan), max(0, c[2] + scan), 225)

    sweep_x = int(((frame_idx + 0.5) / frames) * w)
    mid_y = h // 2 + 1
    amp = h * 0.38

    pts = []
    for x in range(w):
        u = ((x / float(w)) + frame_idx * 0.06) % 1.0
        yy = max(4, min(h - 5, int(mid_y + ecg_wave_y(u, mode) * amp)))
        pts.append((x, yy))

    overlay = Image.new('RGBA', (w, h), (0, 0, 0, 0))
    od = ImageDraw.Draw(overlay)
    for x in range(1, w):
        dist = (sweep_x - x) % w
        fade = max(0.20, 1.0 - (dist / float(w)) * 0.85)
        od.line([pts[x - 1], pts[x]], fill=(*glow, int(150 * fade)), width=3)
        od.line([pts[x - 1], pts[x]], fill=(*wave, int(255 * fade)), width=1)

    hx, hy = pts[sweep_x % w]
    od.ellipse([hx - 2, hy - 2, hx + 2, hy + 2], fill=(*head, 255))

    img = Image.alpha_composite(img, overlay)
    mask = Image.new('L', (w, h), 0)
    md = ImageDraw.Draw(mask)
    md.rectangle([3, 3, w - 4, h - 4], fill=215)
    mask = mask.filter(ImageFilter.GaussianBlur(3))
    img.putalpha(mask)
    return img


# ---------------- Системные иконки (костяной + ржавый акцент) ----------------

def draw_eye(d, color=BONE):
    d.line([(4, 16), (9, 10), (16, 8), (23, 10), (28, 16)], fill=color, width=2)
    d.line([(4, 16), (9, 22), (16, 24), (23, 22), (28, 16)], fill=color, width=2)
    d.rectangle([14, 13, 18, 18], fill=color)
    d.point([(15, 14)], fill=(8, 6, 5, 255))


def icon_eye(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img); draw_eye(d, color); return finish(img)


def icon_eye_off(color=RUST):
    img = canvas(); d = ImageDraw.Draw(img); draw_eye(d, color)
    d.line([(6, 26), (26, 6)], fill=BONE, width=3); return finish(img)


def icon_hp(color=OXIDE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(13, 4), (19, 4), (19, 12), (27, 12), (27, 19), (19, 19), (19, 28), (13, 28), (13, 19), (5, 19), (5, 12), (13, 12)], fill=color)
    return finish(img)


def icon_armor(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(10, 4), (22, 4), (27, 9), (26, 23), (21, 28), (11, 28), (6, 23), (5, 9)], outline=color, width=2)
    d.line([(9, 15), (23, 15)], fill=RUST, width=2); return finish(img)


def icon_weight(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.arc([10, 3, 22, 15], 200, 340, fill=color, width=2)
    d.polygon([(8, 13), (24, 13), (27, 27), (5, 27)], outline=color, width=2); return finish(img)


def icon_timer(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.ellipse([5, 6, 27, 28], outline=color, width=2)
    d.rectangle([13, 2, 19, 6], fill=color)
    d.line([(16, 16), (16, 9)], fill=RED, width=2)
    d.line([(16, 16), (21, 18)], fill=color, width=2); return finish(img)


def icon_ammo(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.rectangle([13, 11, 19, 27], fill=color)
    d.polygon([(13, 11), (19, 11), (17, 5), (15, 5)], fill=AMBER); return finish(img)


def icon_skull(color=RED):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(8, 7), (24, 7), (27, 14), (25, 22), (21, 25), (11, 25), (7, 22), (5, 14)], fill=color)
    d.rectangle([10, 13, 13, 17], fill=(10, 4, 4, 255))
    d.rectangle([19, 13, 22, 17], fill=(10, 4, 4, 255))
    d.rectangle([15, 18, 17, 21], fill=(10, 4, 4, 255))
    for x in (11, 15, 19):
        d.rectangle([x, 25, x + 1, 28], fill=color)
    return finish(img)


def icon_extract(color=OXIDE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.rectangle([6, 5, 19, 27], outline=color, width=2)
    d.line([(13, 12), (25, 12)], fill=color, width=3)
    d.polygon([(22, 8), (29, 12), (22, 16)], fill=color); return finish(img)


def icon_money(color=AMBER):
    img = canvas(); d = ImageDraw.Draw(img)
    d.ellipse([5, 7, 21, 23], outline=color, width=2)
    d.ellipse([11, 4, 27, 20], outline=color, width=2)
    d.line([(17, 10), (21, 10)], fill=BONE, width=2)
    d.line([(17, 10), (17, 17)], fill=BONE, width=2)
    d.line([(17, 14), (22, 14)], fill=BONE, width=2); return finish(img)


def icon_loot(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.rectangle([5, 11, 27, 27], outline=color, width=2)
    d.line([(5, 16), (27, 16)], fill=RUST, width=2)
    d.rectangle([13, 7, 19, 11], outline=RUST, width=2); return finish(img)


def icon_trade(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.line([(7, 11), (22, 11)], fill=BONE, width=3)
    d.polygon([(19, 7), (26, 11), (19, 15)], fill=BONE)
    d.line([(25, 21), (10, 21)], fill=RUST, width=3)
    d.polygon([(13, 17), (6, 21), (13, 25)], fill=RUST); return finish(img)


def icon_map(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(5, 8), (12, 5), (20, 8), (27, 5), (27, 24), (20, 27), (12, 24), (5, 27)], outline=color, width=2)
    d.line([(8, 14), (14, 12), (18, 16), (24, 13)], fill=RED, width=2); return finish(img)


def icon_settings(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    for y, x in ((8, 20), (16, 11), (24, 18)):
        d.line([(6, y), (26, y)], fill=RUST, width=2)
        d.rectangle([x - 2, y - 3, x + 2, y + 3], fill=color)
    return finish(img)


def icon_play(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(10, 6), (25, 16), (10, 26)], fill=color); return finish(img)


def icon_home(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(5, 15), (16, 5), (27, 15)], outline=color, width=2)
    d.rectangle([8, 15, 24, 27], outline=color, width=2); return finish(img)


def icon_quit(color=RED):
    img = canvas(); d = ImageDraw.Draw(img)
    d.arc([7, 7, 25, 25], 40, 320, fill=color, width=3)
    d.line([(16, 4), (16, 15)], fill=BONE, width=3); return finish(img)


def icon_close(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.line([(8, 8), (24, 24)], fill=color, width=3)
    d.line([(24, 8), (8, 24)], fill=color, width=3); return finish(img)


def icon_plus(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.line([(16, 7), (16, 25)], fill=color, width=3)
    d.line([(7, 16), (25, 16)], fill=color, width=3); return finish(img)


def icon_minus(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.line([(7, 16), (25, 16)], fill=color, width=3); return finish(img)


def icon_sound(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(5, 13), (11, 13), (18, 7), (18, 25), (11, 19), (5, 19)], fill=color)
    d.arc([17, 10, 26, 22], -55, 55, fill=RUST, width=2); return finish(img)


def icon_mouse(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.rounded_rectangle([10, 4, 22, 28], radius=6, outline=color, width=2)
    d.line([(16, 7), (16, 13)], fill=RED, width=2); return finish(img)


def icon_fov(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.rectangle([4, 10, 10, 22], outline=color, width=2)
    d.line([(10, 12), (27, 6)], fill=color, width=2)
    d.line([(10, 20), (27, 26)], fill=color, width=2); return finish(img)


def icon_hit(color=RED):
    img = canvas(); d = ImageDraw.Draw(img)
    d.line([(6, 6), (12, 12)], fill=color, width=3)
    d.line([(26, 6), (20, 12)], fill=color, width=3)
    d.line([(6, 26), (12, 20)], fill=color, width=3)
    d.line([(26, 26), (20, 20)], fill=color, width=3); return finish(img)


def icon_marker(color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.polygon([(16, 4), (28, 16), (16, 28), (4, 16)], outline=color, width=2)
    d.rectangle([14, 14, 18, 18], fill=RED); return finish(img)


def icon_key(letter, color=BONE):
    img = canvas(); d = ImageDraw.Draw(img)
    d.rectangle([4, 6, 28, 26], fill=(22, 15, 11, 235), outline=RUST, width=2)
    glyphs = {
        'E': ['111', '100', '110', '100', '111'],
        'R': ['110', '101', '110', '101', '101'],
        'F': ['111', '100', '110', '100', '100'],
    }
    pat = glyphs.get(letter.upper(), glyphs['E'])
    ox, oy = 12, 11
    for yy, row in enumerate(pat):
        for xx, bit in enumerate(row):
            if bit == '1':
                d.rectangle([ox + xx * 3, oy + yy * 3, ox + xx * 3 + 1, oy + yy * 3 + 1], fill=color)
    return finish(img)


def emblem():
    """Потёртый ржаво-костяной знак EXFIL (без sci-fi стали)."""
    size = 128
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.polygon([(64, 10), (118, 64), (64, 118), (10, 64)], fill=(20, 13, 10, 215), outline=RUST, width=4)
    d.polygon([(64, 22), (76, 52), (52, 52)], fill=(154, 30, 24, 255))
    d.polygon([(64, 106), (52, 76), (76, 76)], fill=(116, 22, 18, 255))
    d.line([(28, 64), (52, 64)], fill=BONE, width=3)
    d.line([(76, 64), (100, 64)], fill=BONE, width=3)
    d.rectangle([59, 59, 69, 69], fill=BONE)
    return finish(img)


def menu_bg():
    """Глубоко размытый, туманный и неструктурированный фон меню в духе Resident Evil / Silent Hill PS1."""
    w, h = 1024, 576
    img = Image.new('RGB', (w, h), (10, 7, 6))
    d = ImageDraw.Draw(img, 'RGBA')
    rng = random.Random(1996)

    # Органические размытые облака ржавчины, копоти и засохшей крови
    blobs = [
        (360, 210, 260, 170, (68, 22, 14, 150)),
        (680, 290, 290, 210, (54, 28, 16, 130)),
        (220, 420, 240, 150, (44, 16, 12, 130)),
        (820, 140, 210, 140, (62, 34, 20, 110)),
        (510, 180, 180, 260, (32, 18, 14, 120)),
    ]
    for cx, cy, rx, ry, col in blobs:
        d.ellipse([cx - rx, cy - ry, cx + rx, cy + ry], fill=col)

    # Неясные расфокусированные очертания дверного проёма и лучей света в тумане
    d.polygon([(580, 40), (760, 40), (830, 540), (540, 540)], fill=(26, 15, 11, 110))
    d.polygon([(620, 80), (720, 80), (740, 480), (600, 480)], fill=(64, 30, 18, 85))
    d.polygon([(120, 0), (340, 0), (490, h), (190, h)], fill=(48, 19, 13, 70))

    # Многопроходное сильное размытие: никакой резкой геометрии и пиксельной сетки
    img = img.filter(ImageFilter.GaussianBlur(28))
    img = img.filter(ImageFilter.GaussianBlur(10))

    # Лёгкое аналоговое зерно плёнки
    px = img.load()
    for y in range(0, h, 2):
        for x in range(0, w, 2):
            n = rng.randint(-3, 3)
            r, g, b = px[x, y]
            c = (max(0, min(255, r + n)), max(0, min(255, g + n)), max(0, min(255, b + n)))
            px[x, y] = c
            px[x + 1, y] = c
            px[x, y + 1] = c
            px[x + 1, y + 1] = c

    # Глубокая мягкая виньетка по краям
    vig = Image.new('L', (w, h), 0)
    vd = ImageDraw.Draw(vig)
    vd.ellipse([70, 35, w - 70, h - 35], fill=255)
    vig = vig.filter(ImageFilter.GaussianBlur(70))
    black = Image.new('RGB', (w, h), (4, 3, 2))
    img = Image.composite(img, black, vig)
    return img.convert('RGBA')


def noise_texture():
    size = 128
    rng = random.Random(919)
    img = Image.new('RGBA', (size, size), (0, 0, 0, 0))
    p = img.load()
    for y in range(size):
        for x in range(size):
            v = rng.randint(0, 18)
            p[x, y] = (v + 12, v + 8, v + 6, rng.randint(3, 10))
    return img


def scanlines_texture():
    img = Image.new('RGBA', (8, 4), (0, 0, 0, 0))
    d = ImageDraw.Draw(img)
    d.line([(0, 2), (7, 2)], fill=(0, 0, 0, 36), width=1)
    return img.resize((32, 16), Image.NEAREST)


def make_dmg_dir_icons():
    """16 предповёрнутых стрелок-шевронов направления урона (шаг 22.5° по часовой от ВВЕРХ)."""
    sz = 64
    base = Image.new('RGBA', (sz, sz), (0, 0, 0, 0))
    d = ImageDraw.Draw(base)
    # Острый ржаво-алый шеврон в стиле RE/PS1, смотрящий вверх
    outer = [(32, 8), (52, 34), (44, 37), (32, 22), (20, 37), (12, 34)]
    inner = [(32, 12), (48, 33), (43, 35), (32, 20), (21, 35), (16, 33)]
    d.polygon(outer, fill=(115, 22, 16, 235))
    d.polygon(inner, fill=(196, 36, 28, 255))
    for idx in range(16):
        rot = base.rotate(-idx * 22.5, resample=Image.BICUBIC, expand=False)
        small = rot.resize((32, 32), Image.LANCZOS)
        save(finish(small), f'dmg_dir_{idx}', 'icons')


def main():
    icons = {
        'ui_eye': icon_eye(), 'ui_eye_off': icon_eye_off(),
        'ui_eye_alert': icon_eye(RED), 'ui_eye_sus': icon_eye(AMBER),
        'ui_hp': icon_hp(), 'ui_armor': icon_armor(), 'ui_weight': icon_weight(),
        'ui_timer': icon_timer(), 'ui_ammo': icon_ammo(), 'ui_skull': icon_skull(),
        'ui_extract': icon_extract(), 'ui_money': icon_money(), 'ui_loot': icon_loot(),
        'ui_trade': icon_trade(), 'ui_map': icon_map(), 'ui_settings': icon_settings(),
        'ui_play': icon_play(), 'ui_home': icon_home(), 'ui_quit': icon_quit(),
        'ui_close': icon_close(), 'ui_plus': icon_plus(), 'ui_minus': icon_minus(),
        'ui_sound': icon_sound(), 'ui_mouse': icon_mouse(), 'ui_fov': icon_fov(),
        'ui_hit': icon_hit(), 'ui_marker': icon_marker(),
        'ui_key_e': icon_key('E'), 'ui_key_r': icon_key('R'), 'ui_key_f': icon_key('F'),
    }
    for name, img in icons.items():
        save(img, name, 'icons')
    make_dmg_dir_icons()

    save(emblem(), 'ui_emblem', 'grunge')
    save(menu_bg(), 'menu_bg', 'grunge')
    save(noise_texture(), 'ui_noise', 'grunge')
    save(scanlines_texture(), 'ui_scanlines', 'grunge')
    save(psx_panel(64, 64, 'rust'), 'psx_panel', 'grunge')
    save(psx_panel(64, 64, 'red'), 'psx_panel_red', 'grunge')
    save(psx_panel(64, 64, 'green'), 'psx_panel_green', 'grunge')
    save(psx_slot(64, 64), 'psx_slot', 'grunge')
    save(psx_slot_empty(64, 64), 'psx_slot_empty', 'grunge')
    save(psx_btn(64, 32, False), 'psx_btn', 'grunge')
    save(psx_btn(64, 32, True), 'psx_btn_hover', 'grunge')
    save(psx_header(64, 32), 'psx_header', 'grunge')
    save(psx_select(), 'psx_select', 'grunge')
    save(psx_stage(), 'psx_stage', 'grunge')

    ecg_count = 0
    for mode in ('fine', 'caution', 'danger'):
        for f in range(8):
            save(render_ecg_frame(mode, f, 8), f'ecg_{mode}_f{f}', 'ecg')
            ecg_count += 1

    print('rusty RE ui assets:', len(icons) + 13, 'ecg frames:', ecg_count)


if __name__ == '__main__':
    main()
