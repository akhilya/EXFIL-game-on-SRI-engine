# gentextures.py — процедурные пиксель-арт текстуры 64x64 для PS1-эстетики EXFIL.
# Низкое разрешение + шум + point sampling в шейдере = фирменная зернистость эпохи.
import os, random
from PIL import Image

random.seed(7)
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), 'exfil', 'content', 'textures')
os.makedirs(OUT, exist_ok=True)

def make(name, base, vary, size=64, blotches=None, gridlines=None):
    im = Image.new('RGB', (size, size))
    px = im.load()
    for y in range(size):
        for x in range(size):
            v = random.uniform(-vary, vary)
            c = tuple(max(0, min(255, int(b + v))) for b in base)
            px[x, y] = c
    # крупные пятна для разнообразия тайла
    if blotches:
        for _ in range(blotches[0]):
            cx, cy = random.randint(0, size-1), random.randint(0, size-1)
            r = random.randint(3, 9)
            dv = random.uniform(-blotches[1], blotches[1])
            for dy in range(-r, r+1):
                for dx in range(-r, r+1):
                    if dx*dx + dy*dy <= r*r:
                        x, y = (cx+dx) % size, (cy+dy) % size
                        px[x, y] = tuple(max(0, min(255, int(c + dv))) for c in px[x, y])
    if gridlines:
        step, dark = gridlines
        for i in range(size):
            for j in range(size):
                if i % step == 0 or j % step == 0:
                    px[i, j] = tuple(max(0, int(c * dark)) for c in px[i, j])
    im.save(os.path.join(OUT, name))
    print(name)

# трава: приглушённая серо-зелень ночи с пятнами
make('grass.png', (62, 78, 52), 18, blotches=(14, 22))
# грунт/дорога: коричневато-серый
make('dirt.png', (88, 74, 58), 16, blotches=(10, 18))
# бетон завода: холодный серый с сеткой швов
make('concrete.png', (96, 98, 104), 12, blotches=(8, 10), gridlines=(16, 0.72))
# металл периметра: тёмный синевато-серый с полосами проката
make('metal.png', (72, 78, 88), 10, blotches=(6, 8), gridlines=(8, 0.85))
# ящики: дерево тёмное
make('crate.png', (102, 82, 56), 14, blotches=(5, 12))
# камень убежища: нейтральный серый
make('stone.png', (84, 84, 88), 9, blotches=(8, 8))
print('done')

# === ground-вариации для мульти-материального терраина и своих дорог ===
def ruts(im, x0=0, y0=0, size=64):
    """колеи грунтовки: две тёмные выбоины по вертикали + светлый гребень между."""
    px = im.load()
    for y in range(size):
        for x in range(size):
            c = px[x, y]
            for lane in (20, 44):
                d = abs(x - lane)
                if d < 5:
                    f = 1.0 - 0.32 * (1 - d / 5.0)
                    px[x, y] = tuple(max(0, int(cc * f)) for cc in c)
            if abs(x - 32) < 3:  # средний гребень выцветший
                px[x, y] = tuple(min(255, int(cc * 1.08)) for cc in px[x, y])

def make_then(name, base, vary, size=64, blotches=None, gridlines=None, after=None):
    make(name, base, vary, size, blotches, gridlines)
    if after:
        im = Image.open(os.path.join(OUT, name)).convert('RGB')
        after(im, size=size)
        im.save(os.path.join(OUT, name))
        print(name + ' +fx')

# грунтовая дорога с колеями
make_then('dirtroad.png', (86, 70, 52), 16, blotches=(12, 16), after=lambda im, size: ruts(im, size=size))
# асфальт старый: тёмный, трещиноватые пятна, редкие светлые вкрапления
make('asphaltroad.png', (54, 54, 58), 9, blotches=(16, 8))
# гравий/щебёнка: светлее и контрастнее грунта
make('gravel.png', (104, 98, 88), 22, blotches=(18, 20))
# сухая выгоревшая трава — второй биомный цвет для пятен
make('grassdry.png', (94, 88, 52), 16, blotches=(12, 18))
print('ground textures done')

# === структурные вариации: не просто шум, а читаемая фактура ===
def strokes(name, base, nstrokes, ln_lo, ln_hi, bright=16, dark=18, size=64):
    """травяные мазки: короткие штрихи светлее/темнее базы — читаемые травинки."""
    im = Image.open(os.path.join(OUT, name)).convert('RGB')
    px = im.load()
    for _ in range(nstrokes):
        cx, cy = random.randint(0, size-1), random.randint(0, size-1)
        ln = random.randint(ln_lo, ln_hi)
        ang = random.uniform(-0.6, 0.6) + (1.57 if random.random() < 0.7 else 0)
        dv = random.choice((bright, -dark)) + random.randint(-5, 5)
        for t in range(ln):
            x = int(cx + math.sin(ang) * t) % size
            y = int(cy + math.cos(ang) * t) % size
            c = px[x, y]
            px[x, y] = tuple(max(0, min(255, int(cc + dv))) for cc in c)
    im.save(os.path.join(OUT, name))
    print(name + ' strokes')

def pebbles(name, count, rmax, bright=22, dark=20, size=64):
    """камешки: точечные вкрапления с тенью — гравий читается."""
    im = Image.open(os.path.join(OUT, name)).convert('RGB')
    px = im.load()
    for _ in range(count):
        cx, cy = random.randint(1, size-2), random.randint(1, size-2)
        r = random.randint(1, rmax)
        dv = random.choice((bright, bright, -dark))
        for dy in range(-r, r+1):
            for dx in range(-r, r+1):
                if dx*dx+dy*dy <= r*r:
                    x, y = (cx+dx) % size, (cy+dy) % size
                    c = px[x, y]
                    px[x, y] = tuple(max(0, min(255, int(cc + dv))) for cc in c)
        # тень снизу
        c = px[cx % size, (cy+r+1) % size]
        px[cx % size, (cy+r+1) % size] = tuple(max(0, int(cc * 0.7)) for cc in c)
    im.save(os.path.join(OUT, name))
    print(name + ' pebbles')

import math
# травяные мазки на обе травы
strokes('grass.png', None, 700, 2, 5)
strokes('grassdry.png', None, 600, 2, 5, bright=20)
# комья грунта — крупные камешки
pebbles('dirt.png', 240, 2, bright=16, dark=22)
pebbles('dirtroad.png', 200, 2, bright=14, dark=20)
# гравий — мелкие и частые
pebbles('gravel.png', 700, 1, bright=26, dark=24)
print('structured ground done')


