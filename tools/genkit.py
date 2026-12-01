# genkit.py — единая постапокалиптическая библиотека ассетов EXFIL.
# Все меши в реальных метрах (человек 1.8м), UV в ячейки одного атласа — единый стиль и тексельная плотность.
# Запуск: python tools/genkit.py — пишет в exfil/content/models/postapoc/ + текстуру атласа.
import os, math, random
from PIL import Image

random.seed(11)
ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
OUT_MODELS = os.path.join(ROOT, 'exfil', 'content', 'models', 'postapoc')
OUT_TEX = os.path.join(ROOT, 'exfil', 'content', 'textures')
os.makedirs(OUT_MODELS, exist_ok=True)
os.makedirs(OUT_TEX, exist_ok=True)

# ============================== АТЛАС 256x256, ячейки 32px ==============================
CELL = 32
ATLAS_SIZE = 256

def noise_patch(im, x0, y0, size, base, vary, blotches=4, lines=None):
    px = im.load()
    for y in range(size):
        for x in range(size):
            v = random.uniform(-vary, vary)
            px[x0 + x, y0 + y] = tuple(max(0, min(255, int(b + v))) for b in base) + (255,)
    for _ in range(blotches):
        cx, cy = random.randint(0, size - 1), random.randint(0, size - 1)
        r = random.randint(2, 6)
        dv = random.uniform(-vary * 1.6, vary * 1.6)
        for dy in range(-r, r + 1):
            for dx in range(-r, r + 1):
                if dx * dx + dy * dy <= r * r:
                    x, y = (cx + dx) % size, (cy + dy) % size
                    c = px[x0 + x, y0 + y]
                    px[x0 + x, y0 + y] = tuple(max(0, min(255, int(cc + dv))) for cc in c[:3]) + (c[3],)
    if lines:
        step, dark, horizontal = lines
        for i in range(size):
            for j in range(size):
                hit = (j % step == 0) if horizontal else (i % step == 0)
                if hit:
                    c = px[x0 + i, y0 + j]
                    px[x0 + i, y0 + j] = tuple(max(0, int(cc * dark)) for cc in c[:3]) + (c[3],)

def make_atlas():
    im = Image.new('RGBA', (ATLAS_SIZE, ATLAS_SIZE), (0, 0, 0, 255))
    def cell(col, row):
        return col * CELL, row * CELL
    def put(col, row, base, vary, blotches=4, lines=None, deco=None):
        x0, y0 = cell(col, row)
        noise_patch(im, x0, y0, CELL, base, vary, blotches, lines)
        if deco:
            deco(im, x0, y0)
    # ряд 0: стеновые
    put(0, 0, (118, 116, 110), 10, lines=(8, 0.8, True))          # concrete — панель с швами
    put(1, 0, (84, 84, 86), 9)                                    # concrete dark
    put(2, 0, (128, 118, 100), 12)                                # plaster грязная
    put(3, 0, (116, 72, 56), 12, lines=(4, 0.75, True))           # brick red
    put(4, 0, (140, 136, 126), 8, lines=(4, 0.82, True))          # brick white силикат
    put(5, 0, (96, 76, 52), 12, lines=(5, 0.72, True))            # wood planks
    put(6, 0, (88, 96, 104), 9, lines=(8, 0.85, False))           # metal sheet
    put(7, 0, (104, 64, 40), 16, blotches=9)                      # rust heavy
    # ряд 1: проёмы и покрытия
    put(0, 1, (16, 20, 28), 5, blotches=1)                        # window dark
    put(1, 1, (255, 190, 110), 18, blotches=1)                    # window lit тёплое
    def boarded(im, x0, y0):
        px = im.load()
        for i in range(CELL):  # перекрестные доски поверх тёмного окна
            for t in range(4, 9):
                if 0 <= i < CELL and 0 <= t < CELL:
                    px[x0 + i, y0 + t] = (96, 76, 52, 255)
                    px[x0 + t, y0 + i] = (88, 70, 48, 255)
        noise_frame = None
    put(2, 1, (20, 22, 26), 4, blotches=1, deco=boarded)          # window boarded
    put(3, 1, (64, 70, 78), 8, lines=(16, 0.7, False))            # door metal
    put(4, 1, (78, 84, 90), 10, lines=(6, 0.8, False))            # roof metal шифер волна
    put(5, 1, (72, 92, 60), 12)                                   # tarp green
    put(6, 1, (52, 72, 108), 12)                                  # tarp blue
    put(7, 1, (88, 74, 58), 14)                                   # dirt
    # ряд 2: индастриал
    put(0, 2, (58, 58, 62), 8)                                    # asphalt
    def hazard(im, x0, y0):
        px = im.load()
        for i in range(CELL):
            for j in range(CELL):
                if (i + j) % 12 < 6:
                    px[x0 + i, y0 + j] = (150, 128, 40, 255)
    put(1, 2, (40, 40, 42), 4, blotches=1, deco=hazard)           # hazard stripes
    put(2, 2, (70, 96, 62), 10, lines=(4, 0.8, False))            # container green рёбра
    put(3, 2, (112, 58, 44), 12, lines=(4, 0.8, False))           # container red rust
    put(4, 2, (52, 80, 110), 10, lines=(4, 0.8, False))           # container blue
    put(5, 2, (30, 30, 32), 5)                                    # tire rubber
    put(6, 2, (72, 58, 44), 12, lines=(3, 0.78, False))           # bark
    def leafy(im, x0, y0):
        px = im.load()
        # дыры в листве: ~45% пикселей прозрачные кляксами — силуэт рваный
        for _ in range(40):
            cx, cy = random.randint(0, CELL - 1), random.randint(0, CELL - 1)
            r = random.randint(2, 6)
            for dy in range(-r, r + 1):
                for dx in range(-r, r + 1):
                    if dx * dx + dy * dy <= r * r:
                        x, y = cx + dx, cy + dy
                        if 0 <= x < CELL and 0 <= y < CELL:
                            px[x0 + x, y0 + y] = (0, 0, 0, 0)
    put(7, 2, (66, 74, 48), 14, blotches=8, deco=leafy)               # foliage dead хвоя с альфа-дырами
    # ряд 3: руины/прочее
    put(0, 3, (98, 96, 92), 14, blotches=9)                       # rubble щебень
    put(1, 3, (86, 96, 74), 11, blotches=7)                       # mossy concrete
    put(2, 3, (108, 88, 60), 12)                                  # sandbags мешковина
    put(3, 3, (52, 54, 58), 7)                                    # gunmetal тёмный
    put(4, 3, (130, 122, 108), 10)                                # bone/faded paint
    def pineleaf(im, x0, y0):
        px = im.load()
        # рваная хвоя: сначала всё прозрачно, иголки мазками плотнее к низу-центру
        for i in range(CELL):
            for j in range(CELL):
                px[x0 + i, y0 + j] = (0, 0, 0, 0)
        for _ in range(240):
            # мазок-веточка: короткий штрих под случайным углом
            cx = random.randint(2, CELL - 3)
            # смещение к низу: y тяжелее внизу
            cy = min(CELL - 1, int(random.betavariate(1.6, 1.1) * CELL))
            ln = random.randint(2, 5)
            ang = random.uniform(-0.9, 0.9)
            g = random.randint(52, 92)
            col = (30 + random.randint(0, 18), g, 34 + random.randint(0, 14), 255)
            for t in range(ln):
                x = int(cx + math.cos(ang) * t)
                y = int(cy + math.sin(ang) * t * 0.6)
                if 0 <= x < CELL and 0 <= y < CELL:
                    px[x0 + x, y0 + y] = col
                    if y + 1 < CELL and random.random() < 0.5:
                        px[x0 + x, y0 + y + 1] = col
    put(5, 3, (40, 68, 44), 12, blotches=6, deco=pineleaf)            # pine needles evergreen

    def grassblades(base_g, dry=False):
        def deco(im, x0, y0):
            px = im.load()
            for i in range(CELL):
                for j in range(CELL):
                    px[x0 + i, y0 + j] = (0, 0, 0, 0)
            # пучки отдельных заострённых стеблей с чистым отступом от краёв ячейки (без обрезания).
            # ВНИМАНИЕ: assimp флипает V — в image-space y=0 = низ карточки в мире (корни у земли)
            rng_g = random.Random(717 if not dry else 829)
            for _ in range(30):
                bx = rng_g.randint(4, CELL - 5)
                h = rng_g.randint(14, CELL - 5)
                lean = rng_g.uniform(-0.32, 0.32)
                curve = rng_g.uniform(-0.025, 0.025)
                g_tip = base_g + rng_g.randint(4, 24)
                for t in range(h):
                    frac = t / max(1, h - 1)
                    x = int(round(bx + lean * t + curve * t * t))
                    y = t
                    if not (3 <= x <= CELL - 4 and 0 <= y <= CELL - 4):
                        continue
                    g = int(base_g * (0.62 + 0.48 * frac) + (g_tip - base_g) * frac)
                    if dry:
                        col = (min(255, g + 34), min(255, g + 10), max(18, g - 28), 255)
                    else:
                        col = (22 + int(16 * frac), max(28, min(255, g)), 20 + int(12 * frac), 255)
                    px[x0 + x, y0 + y] = col
                    # у корней (нижние 5px) стебель чуть шире, к кончику сужается в 1px
                    if t < 5 and x + 1 <= CELL - 4:
                        px[x0 + x + 1, y0 + y] = col
        return deco
    grassblades(74, dry=False)(im, 6 * CELL, 3 * CELL)   # пучок зелёной травы с альфой
    grassblades(62, dry=True)(im, 7 * CELL, 3 * CELL)    # пучок сухой соломенной травы
    im.save(os.path.join(OUT_TEX, 'postapoc_atlas.png'))
    print('postapoc_atlas.png')

# ячейки атласа (col, row)
CONC, CONCD, PLAST, BRICK, BRICKW, WOOD, METAL, RUST = (0,0),(1,0),(2,0),(3,0),(4,0),(5,0),(6,0),(7,0)
WIN, WINLIT, WINB, DOOR, ROOF, TARPG, TARPB, DIRT = (0,1),(1,1),(2,1),(3,1),(4,1),(5,1),(6,1),(7,1)
ASPH, HAZ, CONG, CONR, CONB, TIRE, BARK, FOL = (0,2),(1,2),(2,2),(3,2),(4,2),(5,2),(6,2),(7,2)
RUB, MOSS, SAND, GUN, BONE = (0,3),(1,3),(2,3),(3,3),(4,3)
PINE = (5,3)
GRASSU, GRASSD = (6,3),(7,3)

# ============================== MESH BUILDER ==============================
MARGIN = 2.0 / ATLAS_SIZE  # отступ от краёв ячейки против bleeding

def cell_uv(cell, u, v):
    """u,v в 0..1 внутри ячейки атласа → текстурные координаты с inset-отступом."""
    col, row = cell
    cs = CELL / ATLAS_SIZE
    u0 = col * cs + MARGIN
    v0 = row * cs + MARGIN
    inner = cs - 2 * MARGIN
    # assimp импортирует с FlipUVs (v_dx = 1 - v_obj): пишем v в OBJ-конвенции,
    # где низ картинки v=0 — значит верхние ячейки атласа это v ближе к 1
    return (u0 + u * inner, 1.0 - (v0 + v * inner))

class MB:
    def __init__(self):
        self.v, self.vt, self.vn, self.f = [], [], [], []

    def _quad(self, p, uvs, n):
        bi = len(self.v) + 1
        self.v.extend(p)
        self.vt.extend(uvs)
        self.vn.append(n)
        ni = len(self.vn)
        self.f.append([(bi, bi, ni), (bi + 1, bi + 1, ni), (bi + 2, bi + 2, ni), (bi + 3, bi + 3, ni)])

    def _tri(self, p, uvs, n):
        bi = len(self.v) + 1
        self.v.extend(p)
        self.vt.extend(uvs)
        self.vn.append(n)
        ni = len(self.vn)
        self.f.append([(bi, bi, ni), (bi + 1, bi + 1, ni), (bi + 2, bi + 2, ni)])

    def quad(self, pts, cell, tiled=True):
        """прямоугольный квад из 4 точек (против часовой снаружи). tiled — растянуть ячейку на всю грань."""
        uvs = [cell_uv(cell, 0, 0), cell_uv(cell, 1, 0), cell_uv(cell, 1, 1), cell_uv(cell, 0, 1)]
        # нормаль из первых трёх точек
        ax = [pts[1][k] - pts[0][k] for k in range(3)]
        bx = [pts[2][k] - pts[0][k] for k in range(3)]
        n = [ax[1]*bx[2]-ax[2]*bx[1], ax[2]*bx[0]-ax[0]*bx[2], ax[0]*bx[1]-ax[1]*bx[0]]
        ln = math.sqrt(sum(c*c for c in n)) or 1
        n = [c/ln for c in n]
        self._quad(list(pts), uvs, n)

    def tri(self, pts, cell):
        uvs = [cell_uv(cell, 0, 0), cell_uv(cell, 1, 0), cell_uv(cell, 0.5, 1)]
        ax = [pts[1][k] - pts[0][k] for k in range(3)]
        bx = [pts[2][k] - pts[0][k] for k in range(3)]
        n = [ax[1]*bx[2]-ax[2]*bx[1], ax[2]*bx[0]-ax[0]*bx[2], ax[0]*bx[1]-ax[1]*bx[0]]
        ln = math.sqrt(sum(c*c for c in n)) or 1
        self._tri(list(pts), uvs, [c/ln for c in n])

    def box(self, x0, y0, z0, x1, y1, z1, cell, cap_top=None, cap_bottom=None):
        """ось-выровненный бокс. cap_top/cap_bottom — ячейки крышек, иначе основная."""
        t = cap_top or cell
        b = cap_bottom or cell
        self.quad([(x0,y0,z1),(x1,y0,z1),(x1,y1,z1),(x0,y1,z1)], cell)   # front +z
        self.quad([(x1,y0,z0),(x0,y0,z0),(x0,y1,z0),(x1,y1,z0)], cell)   # back -z
        self.quad([(x0,y0,z0),(x0,y0,z1),(x0,y1,z1),(x0,y1,z0)], cell)   # left -x
        self.quad([(x1,y0,z1),(x1,y0,z0),(x1,y1,z0),(x1,y1,z1)], cell)   # right +x
        self.quad([(x0,y1,z1),(x1,y1,z1),(x1,y1,z0),(x0,y1,z0)], t)      # top +y
        self.quad([(x0,y0,z0),(x1,y0,z0),(x1,y0,z1),(x0,y0,z1)], b)      # bottom -y

    def prism_roof(self, x0, y0, z0, x1, y1, z1, ridge_h, cell):
        """двускатная крыша: конёк вдоль X. стены треугольники на торцах."""
        cx0, cx1 = x0, x1
        zc = (z0 + z1) / 2
        ry = y1 + ridge_h
        # скаты
        self.quad([(x0,y1,z1),(x1,y1,z1),(x1,ry,zc),(x0,ry,zc)], cell)
        self.quad([(x1,y1,z0),(x0,y1,z0),(x0,ry,zc),(x1,ry,zc)], cell)
        # фронтоны
        self.tri([(x0,y1,z0),(x0,y1,z1),(x0,ry,zc)], cell)
        self.tri([(x1,y1,z1),(x1,y1,z0),(x1,ry,zc)], cell)

    def seg(self, a, b, r0, r1, cell, sides=5):
        """ориентированный конический сегмент от точки a к b — стволы и ветви без лесенок."""
        import math as _m
        ax, ay, az = a; bx, by, bz = b
        dx, dy, dz = bx - ax, by - ay, bz - az
        ln = _m.sqrt(dx*dx + dy*dy + dz*dz) or 1e-5
        dx, dy, dz = dx/ln, dy/ln, dz/ln
        # перпендикулярный базис
        up = (0, 1, 0) if abs(dy) < 0.9 else (1, 0, 0)
        ux = up[1]*dz - up[2]*dy, up[2]*dx - up[0]*dz, up[0]*dy - up[1]*dx
        ul = _m.sqrt(sum(c*c for c in ux)) or 1e-5
        ux = tuple(c/ul for c in ux)
        uy = (dy*ux[2] - dz*ux[1], dz*ux[0] - dx*ux[2], dx*ux[1] - dy*ux[0])
        ring = []
        for k in range(sides):
            ang = 2 * _m.pi * k / sides
            ca, sa = _m.cos(ang), _m.sin(ang)
            ring.append((ca, sa))
        for k in range(sides):
            ca0, sa0 = ring[k]
            ca1, sa1 = ring[(k+1) % sides]
            def pt(base, r, ca, sa):
                return (base[0] + (ux[0]*ca + uy[0]*sa)*r,
                        base[1] + (ux[1]*ca + uy[1]*sa)*r,
                        base[2] + (ux[2]*ca + uy[2]*sa)*r)
            p00 = pt(a, r0, ca0, sa0); p01 = pt(a, r0, ca1, sa1)
            p10 = pt(b, r1, ca0, sa0); p11 = pt(b, r1, ca1, sa1)
            self.quad([p00, p01, p11, p10], cell)

    def cyl(self, cx, y0, cz, r, h, cell, sides=8, rx=None):
        """цилиндр вертикальный."""
        rx = rx or r
        pts = []
        for i in range(sides):
            a = i / sides * math.pi * 2
            pts.append((cx + math.cos(a) * rx, cz + math.sin(a) * r))
        for i in range(sides):
            p0 = pts[i]
            p1 = pts[(i + 1) % sides]
            self.quad([(p0[0], y0, p0[1]), (p1[0], y0, p1[1]), (p1[0], y0 + h, p1[1]), (p0[0], y0 + h, p0[1])], cell)
        # крышка веером — треугольники
        for i in range(sides):
            p0 = pts[i]
            p1 = pts[(i + 1) % sides]
            self.tri([(cx, y0 + h, cz), (p0[0], y0 + h, p0[1]), (p1[0], y0 + h, p1[1])], cell)

    def save(self, path):
        with open(path, 'w') as fh:
            for v in self.v:
                fh.write('v %.4f %.4f %.4f\n' % v)
            for vt in self.vt:
                fh.write('vt %.5f %.5f\n' % vt)
            for vn in self.vn:
                fh.write('vn %.4f %.4f %.4f\n' % tuple(vn))
            for f in self.f:
                fh.write('f ' + ' '.join('%d/%d/%d' % t for t in f) + '\n')

# окно как отдельный квад на фасаде (plane z=const или x=const)
def window_z(mb, x, y, z, w, h, cell, outward=1):
    zo = z + 0.02 * outward
    if outward > 0:
        mb.quad([(x, y, zo), (x + w, y, zo), (x + w, y + h, zo), (x, y + h, zo)], cell)
    else:
        mb.quad([(x + w, y, zo), (x, y, zo), (x, y + h, zo), (x + w, y + h, zo)], cell)

def window_x(mb, x, y, z, w, h, cell, outward=1):
    xo = x + 0.02 * outward
    if outward > 0:
        mb.quad([(xo, y, z + w), (xo, y, z), (xo, y + h, z), (xo, y + h, z + w)], cell)
    else:
        mb.quad([(xo, y, z), (xo, y, z + w), (xo, y + h, z + w), (xo, y + h, z)], cell)

def lit_pick(seed):
    """случайный тип окна: 18% светлое, 22% заколоченное, остальное тёмное."""
    r = random.Random(seed).random()
    if r < 0.18: return WINLIT
    if r < 0.40: return WINB
    return WIN

# ============================== АССЕТЫ ==============================
ASSETS = {}

def asset(name):
    def deco(fn):
        ASSETS[name] = fn
        return fn
    return deco

@asset('bldg_panel5')
def bldg_panel5():
    """5-этажная панелька 18×15×10. окна сеткой, подъезд, карниз."""
    mb = MB()
    W, H, D = 18.0, 15.0, 10.0
    x0, z0 = -W/2, -D/2
    x1, z1 = W/2, D/2
    mb.box(x0, 0, z0, x1, H, z1, CONC, cap_top=CONCD)
    # карниз
    mb.box(x0 - 0.15, H, z0 - 0.15, x1 + 0.15, H + 0.35, z1 + 0.15, CONCD)
    floors, cols = 5, 6
    for face, (fx0, fx1, zz, out) in {'front': (x0, x1, z1, 1), 'back': (x0, x1, z0, -1)}.items():
        for fl in range(floors):
            for c in range(cols):
                wx = fx0 + 1.4 + c * (W - 2.8) / (cols - 1) - 0.55
                wy = 0.9 + fl * 2.95
                window_z(mb, wx, wy, zz, 1.1, 1.4, lit_pick(fl * 31 + c * 7 + (0 if face == 'front' else 100)), out)
        # балконные блоки центральные — выступы
    # торцевые окна по 2 на этаж
    for face, (xx, out) in {'L': (x0, -1), 'R': (x1, 1)}.items():
        for fl in range(floors):
            for c in range(2):
                wz = z0 + 2.0 + c * (D - 4.0) - 0.55
                wy = 0.9 + fl * 2.95
                window_x(mb, xx, wy, wz, 1.1, 1.4, lit_pick(fl * 13 + c * 5 + (200 if face == 'L' else 300)), out)
    # подъезд — дверь + козырёк на front
    door_x = -1.0
    window_z(mb, door_x, 0.05, z1, 1.6, 2.3, DOOR, 1)
    mb.box(door_x - 0.3, 2.4, z1, door_x + 1.9, 2.65, z1 + 0.9, CONCD)
    return mb

@asset('bldg_panel3')
def bldg_panel3():
    """3-этажная хрущёвка 12×9×8 кирпичная."""
    mb = MB()
    W, H, D = 12.0, 9.0, 8.0
    x0, z0 = -W/2, -D/2
    x1, z1 = W/2, D/2
    mb.box(x0, 0, z0, x1, H, z1, BRICKW, cap_top=CONCD)
    mb.box(x0 - 0.12, H, z0 - 0.12, x1 + 0.12, H + 0.3, z1 + 0.12, CONCD)
    for fl in range(3):
        for c in range(4):
            wx = x0 + 1.2 + c * (W - 2.4) / 3 - 0.5
            wy = 0.8 + fl * 2.9
            window_z(mb, wx, wy, z1, 1.0, 1.3, lit_pick(fl * 17 + c * 11), 1)
            window_z(mb, wx, wy, z0, 1.0, 1.3, lit_pick(fl * 17 + c * 11 + 50), -1)
    window_z(mb, -0.8, 0.05, z1, 1.5, 2.2, DOOR, 1)
    return mb

@asset('house')
def house():
    """деревенский дом 7×5×6 с двускатной крышей, дерево/штукатурка."""
    mb = MB()
    W, D, H = 7.0, 6.0, 2.9
    x0, z0 = -W/2, -D/2
    x1, z1 = W/2, D/2
    mb.box(x0, 0, z0, x1, H, z1, PLAST)
    mb.prism_roof(x0 - 0.3, H, z0 - 0.3, x1 + 0.3, H, z1 + 0.3, 1.9, ROOF)
    # окна по фасадам
    window_z(mb, x0 + 0.9, 0.9, z1, 1.1, 1.2, lit_pick(1), 1)
    window_z(mb, x1 - 2.0, 0.9, z1, 1.1, 1.2, lit_pick(2), 1)
    window_z(mb, x0 + 1.4, 0.9, z0, 1.1, 1.2, lit_pick(3), -1)
    window_x(mb, x0, 0.9, -0.6, 1.1, 1.2, lit_pick(4), -1)
    window_x(mb, x1, 0.9, -0.6, 1.1, 1.2, lit_pick(5), 1)
    # дверь с торца front правее центра + козырёк
    window_z(mb, 0.5, 0.05, z1, 1.0, 2.1, DOOR, 1)
    mb.box(0.3, 2.2, z1, 1.7, 2.4, z1 + 0.6, WOOD)
    # труба
    mb.box(1.4, H + 1.0, -0.4, 1.9, H + 2.2, 0.1, BRICK)
    return mb

@asset('house_ruin')
def house_ruin():
    """полуразрушенный дом: стены с проломами, обвалившаяся крыша, щебень."""
    mb = MB()
    W, D, H = 7.0, 6.0, 2.9
    x0, z0 = -W/2, -D/2
    x1, z1 = W/2, D/2
    # уцелевшие простенки вместо целых стен: сегменты с разной высотой
    segs_front = [(x0, x0 + 2.2, H), (x0 + 3.4, x0 + 4.4, H * 0.6), (x1 - 1.6, x1, H)]
    for a, b, h in segs_front:
        mb.box(a, 0, z1 - 0.25, b, h, z1, BRICK)
    segs_back = [(x0, x0 + 1.5, H * 0.8), (x0 + 2.8, x1 - 0.8, H), (x1 - 0.8, x1, H * 0.5)]
    for a, b, h in segs_back:
        mb.box(a, 0, z0, b, h, z0 + 0.25, BRICK)
    mb.box(x0, 0, z0, x0 + 0.25, H, z1, BRICK)          # левый торец цел
    mb.box(x1 - 0.25, 0, z0, x1, H * 0.55, z1, BRICK)   # правый обвален
    # остаток крыши над левой половиной
    mb.prism_roof(x0 - 0.2, H, z0 - 0.2, x0 + W * 0.45, H, z1 + 0.2, 1.7, ROOF)
    # щебень внутри и у обвала
    mb.cyl(0.8, 0, 0.5, 1.6, 0.5, RUB, sides=7)
    mb.cyl(x1 - 1.2, 0, z1 - 1.0, 1.3, 0.42, RUB, sides=6)
    # заколоченное окно в уцелевшем простенке
    window_z(mb, x0 + 0.6, 0.9, z1, 1.0, 1.2, WINB, 1)
    return mb

@asset('warehouse')
def warehouse():
    """ангар 16×6.5×10, ворота, ржавая кровля."""
    mb = MB()
    W, H, D = 16.0, 6.5, 10.0
    x0, z0 = -W/2, -D/2
    x1, z1 = W/2, D/2
    mb.box(x0, 0, z0, x1, H, z1, METAL, cap_top=RUST)
    # приподнятая кровля-скат
    mb.prism_roof(x0 - 0.2, H, z0 - 0.2, x1 + 0.2, H, z1 + 0.2, 1.4, RUST)
    # ворота 4×4.2 на front
    window_z(mb, -2.0, 0.05, z1, 4.0, 4.2, DOOR, 1)
    # маленькие окна под потолком
    for c in range(5):
        wx = x0 + 1.5 + c * 3.0
        window_z(mb, wx, H - 1.3, z1, 1.0, 0.8, lit_pick(c * 3), 1)
        window_z(mb, wx, H - 1.3, z0, 1.0, 0.8, WIN, -1)
    return mb

@asset('ruin_wall')
def ruin_wall():
    """обломок стены 4м с рваным верхом и щебнем."""
    mb = MB()
    # три простенка разной высоты — зубчатый силуэт
    mb.box(-2.0, 0, -0.15, -0.8, 2.6, 0.15, BRICK)
    mb.box(-0.7, 0, -0.15, 0.5, 1.7, 0.15, BRICK)
    mb.box(0.6, 0, -0.15, 2.0, 2.2, 0.15, BRICK)
    mb.cyl(0.2, 0, 0.9, 1.1, 0.4, RUB, sides=6)
    window_z(mb, -1.9, 0.9, 0.15, 0.9, 1.2, WIN, 1)
    return mb

@asset('container')
def container():
    """морской контейнер 6.1×2.9×2.4 реальные размеры."""
    mb = MB()
    mb.box(-3.05, 0, -1.2, 3.05, 2.6, 1.2, CONG)
    # угловые фитинги
    for sx in (-1, 1):
        for sz in (-1, 1):
            mb.box(sx * 3.05 - 0.18 * sx - 0.09, 0, sz * 1.2 - 0.18 * sz - 0.09,
                   sx * 3.05 + 0.09 - 0.18 * sx + 0.09 * sx, 2.6, sz * 1.2 + 0.09 - 0.18 * sz + 0.09 * sz, RUST)
    return mb

@asset('container_red')
def container_red():
    mb = MB()
    mb.box(-3.05, 0, -1.2, 3.05, 2.6, 1.2, CONR)
    # дверные створки торца
    window_x(mb, 3.05, 0.3, -0.9, 1.0, 2.0, RUST, 1)
    return mb

@asset('container_blue')
def container_blue():
    mb = MB()
    mb.box(-3.05, 0, -1.2, 3.05, 2.6, 1.2, CONB)
    return mb

@asset('barrier')
def barrier():
    """jersey barrier 2×0.9×0.55 — профиль из двух боксов."""
    mb = MB()
    mb.box(-1.0, 0, -0.28, 1.0, 0.35, 0.28, CONC)
    mb.box(-1.0, 0.35, -0.16, 1.0, 0.9, 0.16, CONC)
    return mb

@asset('wreck_car')
def wreck_car():
    """ржавый седан-оболочка 4.4×1.45×1.75 без колёс, просевший."""
    mb = MB()
    W, H, L = 1.75, 0.62, 4.4
    x0, z0 = -W/2, -L/2
    x1, z1 = W/2, L/2
    mb.box(x0, 0.15, z0, x1, 0.15 + H, z1, RUST)                  # кузов
    mb.box(x0 + 0.08, 0.77, z0 + 1.1, x1 - 0.08, 1.32, z0 + 2.7, RUST)  # кабина
    # тёмные проёмы окон кабины
    for zz, out in ((z0 + 2.7, 1),):
        pass
    window_x(mb, x1 - 0.08, 0.85, z0 + 1.25, 1.2, 0.4, WIN, 1)
    window_x(mb, x0 + 0.08, 0.85, z0 + 1.25, 1.2, 0.4, WIN, -1)
    window_z(mb, x0 + 0.2, 0.85, z0 + 2.7, W - 0.4, 0.4, WIN, 1)
    # колёса — спущенные тёмные цилиндры
    for sx in (-1, 1):
        for zz in (z0 + 0.8, z1 - 0.8):
            mb.box(sx * (W/2) - 0.12, 0, zz - 0.3, sx * (W/2) + 0.12, 0.42, zz + 0.3, TIRE)
    return mb

@asset('wreck_truck')
def wreck_truck():
    """грузовик с тентовой будкой 6.8×2.8×2.3."""
    mb = MB()
    # кабина
    mb.box(-1.1, 0.3, -3.4, 1.1, 2.5, -1.6, RUST)
    window_z(mb, -0.9, 1.6, -1.6, 1.8, 0.7, WIN, 1)
    # будка тент
    mb.box(-1.15, 0.5, -1.5, 1.15, 2.8, 3.3, TARPG)
    # колёса
    for sx in (-1, 1):
        for zz in (-2.7, 0.2, 2.6):
            mb.box(sx * 1.1 - 0.15, 0, zz - 0.35, sx * 1.1 + 0.15, 0.5, zz + 0.35, TIRE)
    return mb

@asset('dumpster')
def dumpster():
    """мусорный контейнер 1.9×1.3×1.1 с крышкой."""
    mb = MB()
    mb.box(-0.95, 0.1, -0.55, 0.95, 1.2, 0.55, CONG)
    mb.box(-0.98, 1.2, -0.58, 0.98, 1.32, 0.58, RUST)
    return mb

@asset('streetlight')
def streetlight():
    """фонарь 5м с консолью. свет вешается скриптом на верхушку."""
    mb = MB()
    mb.box(-0.09, 0, -0.09, 0.09, 5.0, 0.09, GUN)
    mb.box(-0.09, 4.85, -0.09, 0.09, 5.05, 1.1, GUN)     # консоль вперёд +z
    mb.box(-0.16, 4.75, 0.9, 0.16, 4.95, 1.35, BONE)     # плафон
    return mb

@asset('watchtower')
def watchtower():
    """караульная вышка 6м: 4 ноги, будка, лестница-силуэт."""
    mb = MB()
    for sx in (-1, 1):
        for sz in (-1, 1):
            mb.box(sx * 0.9 - 0.09, 0, sz * 0.9 - 0.09, sx * 0.9 + 0.09, 4.6, sz * 0.9 + 0.09, WOOD)
    # раскосы
    mb.box(-0.9, 1.8, -0.06, 0.9, 2.1, 0.06, WOOD)
    mb.box(-0.06, 1.8, -0.9, 0.06, 2.1, 0.9, WOOD)
    # площадка и будка
    mb.box(-1.2, 4.6, -1.2, 1.2, 4.85, 1.2, WOOD)
    mb.box(-1.0, 4.85, -1.0, 1.0, 6.6, 1.0, WOOD, cap_top=ROOF)
    window_z(mb, -0.6, 5.3, 1.0, 1.2, 0.7, WIN, 1)
    window_x(mb, 1.0, 5.3, -0.6, 1.2, 0.7, WIN, 1)
    mb.prism_roof(-1.15, 6.6, -1.15, 1.15, 6.6, 1.15, 0.5, ROOF)
    return mb

@asset('sandbags')
def sandbags():
    """мешки 2.2×1.0×0.7 — три ряда со сдвигом."""
    mb = MB()
    for row, (y, w) in enumerate(((0, 1.1), (0.32, 0.95), (0.62, 0.75))):
        mb.box(-w, y, -0.35 + row * 0.05, w, y + 0.34, 0.35 - row * 0.05, SAND)
    return mb

@asset('tanktrap')
def tanktrap():
    """противотанковый еж 1.3м — три скрещенных бруса."""
    mb = MB()
    for ang in (0, 60, -60):
        a = math.radians(ang)
        dx, dz = math.cos(a) * 0.75, math.sin(a) * 0.75
        mb.box(-0.07 + dx * 0 - 0.07, 0, -0.07, 0.07, 1.3, 0.07, RUST) if ang == 0 else None
    # проще: крестовина из трёх боксов под углами — визуально еж
    mb = MB()
    mb.box(-0.08, 0, -0.08, 0.08, 1.3, 0.08, RUST)
    # два наклонных через rotate-less trick: боксы со смещением верха не умеем — берём цилиндры-ноги
    for a in (0, 2.09, 4.18):
        x1 = math.cos(a) * 0.65
        z1 = math.sin(a) * 0.65
        # наклонная нога как тонкий бокс от центра к земле — аппроксимация ступенчатая
        steps = 4
        for s in range(steps):
            t0 = s / steps
            t1 = (s + 1) / steps
            xa, za = x1 * t0, z1 * t0
            xb, zb = x1 * t1, z1 * t1
            ya = 0.9 - 0.9 * t0 + 0.4
            yb = 0.9 - 0.9 * t1 + 0.4
            mb.box(min(xa, xb) - 0.06, min(ya, yb) - 0.15, min(za, zb) - 0.06,
                   max(xa, xb) + 0.06, max(ya, yb) + 0.15, max(za, zb) + 0.06, RUST)
    return mb

@asset('crate_big')
def crate_big():
    mb = MB()
    mb.box(-0.6, 0, -0.6, 0.6, 1.2, 0.6, WOOD)
    return mb

@asset('crate_small')
def crate_small():
    mb = MB()
    mb.box(-0.4, 0, -0.4, 0.4, 0.8, 0.4, WOOD)
    return mb

@asset('pallet')
def pallet():
    mb = MB()
    mb.box(-0.6, 0, -0.5, 0.6, 0.14, 0.5, WOOD)
    return mb

@asset('tire_pile')
def tire_pile():
    mb = MB()
    mb.cyl(0, 0, 0, 0.38, 0.2, TIRE, sides=8)
    mb.cyl(0.15, 0.2, 0.05, 0.38, 0.2, TIRE, sides=8)
    mb.cyl(-0.05, 0.4, -0.03, 0.38, 0.2, TIRE, sides=8)
    return mb

def _deadtree(mb, x, y, z, seed, h=5.5):
    rng = random.Random(seed)
    def branch(a, direction, length, r, depth):
        """рекурсивная ветвь: сегмент + ответвления, сужение к кончику."""
        dx, dy, dz = direction
        b = (a[0] + dx * length, a[1] + dy * length, a[2] + dz * length)
        mb.seg(a, b, r, r * 0.55, BARK, sides=5)
        if depth <= 0 or r < 0.02:
            return
        # 2-3 ответвления из конца и середины
        n = 2 if depth > 2 else rng.randint(1, 2)
        for i in range(n):
            t = rng.uniform(0.45, 0.95)
            startp = (a[0] + dx * length * t, a[1] + dy * length * t, a[2] + dz * length * t)
            ang = rng.uniform(0, math.pi * 2)
            tilt = rng.uniform(0.4, 1.1)
            ndx = dx + math.cos(ang) * tilt
            ndy = max(0.15, dy + rng.uniform(-0.25, 0.45))
            ndz = dz + math.sin(ang) * tilt
            nl = math.sqrt(ndx*ndx + ndy*ndy + ndz*ndz)
            branch(startp, (ndx/nl, ndy/nl, ndz/nl), length * rng.uniform(0.5, 0.72), r * 0.55, depth - 1)
    # ствол слегка кривой из двух сегментов
    lean = rng.uniform(-0.2, 0.2)
    mid = (x + lean, y + h * 0.5, z + rng.uniform(-0.15, 0.15))
    top = (x + lean * 2, y + h, z + rng.uniform(-0.25, 0.25))
    mb.seg((x, y, z), mid, 0.22, 0.15, BARK, sides=6)
    mb.seg(mid, top, 0.15, 0.07, BARK, sides=5)
    # главные ветви от верхней половины
    for i in range(rng.randint(4, 5)):
        t = rng.uniform(0.45, 0.95)
        sy = y + h * t
        sx = x + lean * 2 * t
        ang = rng.uniform(0, math.pi * 2)
        ndx, ndz = math.cos(ang), math.sin(ang)
        ndy = rng.uniform(0.35, 0.9)
        nl = math.sqrt(ndx*ndx + ndy*ndy + ndz*ndz)
        branch((sx, sy, z), (ndx/nl, ndy/nl, ndz/nl), h * rng.uniform(0.22, 0.34), 0.09, 3)
    return mb

@asset('deadtree')
def deadtree():
    mb = MB()
    _deadtree(mb, 0, 0, 0, 42, h=6.0)
    return mb

@asset('deadtree2')
def deadtree2():
    mb = MB()
    _deadtree(mb, 0, 0, 0, 77, h=4.6)
    return mb

@asset('fence')
def fence():
    """бетонный забор — секция 3×2.3 с столбом."""
    mb = MB()
    mb.box(-1.5, 0.15, -0.06, 1.5, 2.1, 0.06, CONC)
    mb.box(-1.6, 0, -0.12, -1.35, 2.3, 0.12, CONCD)
    return mb

@asset('busstop')
def busstop():
    """автобусная остановка — крыша на столбах, скамейка, объявления."""
    mb = MB()
    for x in (-1.6, 1.6):
        mb.box(x - 0.06, 0, -0.5, x + 0.06, 2.4, -0.38, GUN)
    mb.box(-1.9, 2.4, -1.0, 1.9, 2.55, 0.5, CONCD)
    mb.box(-1.5, 0.5, -0.55, 1.5, 0.65, -0.15, WOOD)  # скамейка
    return mb

@asset('rubble')
def rubble():
    """куча щебня 2м."""
    mb = MB()
    mb.cyl(0, 0, 0, 1.1, 0.45, RUB, sides=7)
    mb.cyl(0.4, 0.3, 0.2, 0.6, 0.25, RUB, sides=6)
    return mb

@asset('watertower')
def watertower():
    """водонапорная башня 11м — лендмарк. бак на 4 ногах с раскосами."""
    mb = MB()
    for sx in (-1, 1):
        for sz in (-1, 1):
            mb.box(sx * 1.3 - 0.1, 0, sz * 1.3 - 0.1, sx * 1.3 + 0.1, 7.0, sz * 1.3 + 0.1, RUST)
    mb.box(-1.3, 3.0, -0.07, 1.3, 3.35, 0.07, RUST)
    mb.box(-0.07, 3.0, -1.3, 0.07, 3.35, 1.3, RUST)
    mb.box(-1.3, 5.6, -0.07, 1.3, 5.95, 0.07, RUST)
    # бак
    mb.cyl(0, 7.0, 0, 2.3, 2.8, METAL, sides=10)
    mb.cyl(0, 9.8, 0, 1.2, 0.8, RUST, sides=10)  # конус-крышка аппроксимация
    return mb

@asset('powerpole')
def powerpole():
    """столб ЛЭП 7м с траверсой."""
    mb = MB()
    mb.box(-0.12, 0, -0.12, 0.12, 7.0, 0.12, WOOD)
    mb.box(-1.2, 6.3, -0.08, 1.2, 6.5, 0.08, WOOD)
    return mb

@asset('billboard')
def billboard():
    """ободранный билборд 4×3 на двух столбах."""
    mb = MB()
    for x in (-1.3, 1.3):
        mb.box(x - 0.1, 0, -0.1, x + 0.1, 3.4, 0.1, RUST)
    mb.box(-2.0, 3.2, -0.08, 2.0, 5.2, 0.08, BONE)
    return mb


@asset('doorpanel')
def doorpanel():
    """интерактивная дверь: полотно + рама, плоская в z, низ на y=0."""
    mb = MB()
    # полотно 0.95×2.05 толщиной 0.07
    mb.box(-0.48, 0.02, -0.035, 0.48, 2.07, 0.035, DOOR)
    # рама по периметру чуть шире
    mb.box(-0.58, 0, -0.05, -0.48, 2.15, 0.05, WOOD)
    mb.box(0.48, 0, -0.05, 0.58, 2.15, 0.05, WOOD)
    mb.box(-0.58, 2.07, -0.05, 0.58, 2.15, 0.05, WOOD)
    return mb

def _pine(mb, seed, h=7.0, spread=1.0):
    """сосна: ствол + ярусы ветвей-карточек под разными углами. рваная альфа делает силуэт."""
    rng = random.Random(seed)
    # ствол тонкий, чуть кривой
    lean = rng.uniform(-0.15, 0.15)
    mb.box(-0.13, 0, -0.13, 0.13, h * 0.32, 0.13, BARK)
    # ярусы: от широких внизу к узким вверху, карточки под случайными углами
    tiers = 5 if h > 6 else 4
    y = h * 0.18
    for t in range(tiers):
        frac = t / tiers
        half_w = (h * 0.30) * (1 - frac * 0.72) * spread
        card_h = h * 0.34 * (1 - frac * 0.35)
        n_cards = 3 if t < 2 else 2
        base_ang = rng.uniform(0, 180)
        for c in range(n_cards):
            ang = math.radians(base_ang + c * (180.0 / n_cards) + rng.uniform(-14, 14))
            dx, dz = math.cos(ang) * half_w, math.sin(ang) * half_w
            # карточка чуть свисает: верх шире низа наружу — эффект лап
            droop = card_h * 0.18
            mb.quad([(-dx, y - droop, -dz), (dx, y - droop, dz), (dx * 0.55, y + card_h, dz * 0.55), (-dx * 0.55, y + card_h, -dz * 0.55)], PINE)
        y += h * 0.62 / tiers
    # вершина — узкая высокая пара крестовин
    for ang in (rng.uniform(0, 90), rng.uniform(90, 180)):
        a = math.radians(ang)
        dx, dz = math.cos(a) * h * 0.06, math.sin(a) * h * 0.06
        mb.quad([(-dx, y - h * 0.05, -dz), (dx, y - h * 0.05, dz), (dx * 0.3, y + h * 0.22, dz * 0.3), (-dx * 0.3, y + h * 0.22, -dz * 0.3)], PINE)
    return mb

@asset('pine')
def pine():
    mb = MB()
    return _pine(mb, 11, h=7.5, spread=1.0)

@asset('pine2')
def pine2():
    mb = MB()
    return _pine(mb, 23, h=5.8, spread=1.15)

@asset('pine3')
def pine3():
    mb = MB()
    return _pine(mb, 37, h=9.0, spread=0.9)

@asset('grasstuft')
def grasstuft():
    """пучок травы 0.5м — три скрещенные альфа-карточки."""
    mb = MB()
    for ang in (0, 60, 120):
        a = math.radians(ang)
        dx, dz = math.cos(a) * 0.30, math.sin(a) * 0.30
        mb.quad([(-dx, 0, -dz), (dx, 0, dz), (dx, 0.52, dz), (-dx, 0.52, -dz)], GRASSU)
    return mb

@asset('grasstuft_dry')
def grasstuft_dry():
    """сухой пучок — чуть выше и реже."""
    mb = MB()
    for ang in (15, 105):
        a = math.radians(ang)
        dx, dz = math.cos(a) * 0.34, math.sin(a) * 0.34
        mb.quad([(-dx, 0, -dz), (dx, 0, dz), (dx, 0.62, dz), (-dx, 0.62, -dz)], GRASSD)
    return mb

@asset('stone1')
def stone1():
    """валун 0.7м — скошенный бокс."""
    mb = MB()
    mb.box(-0.35, 0, -0.3, 0.35, 0.34, 0.3, CONCD)
    mb.box(-0.24, 0.3, -0.2, 0.22, 0.48, 0.22, CONC)
    return mb

@asset('stone2')
def stone2():
    """плоский камень."""
    mb = MB()
    mb.box(-0.45, 0, -0.32, 0.4, 0.2, 0.35, CONC)
    return mb

@asset('stone3')
def stone3():
    """угловатый обломок бетона."""
    mb = MB()
    mb.box(-0.3, 0, -0.28, 0.3, 0.42, 0.28, RUB)
    mb.box(-0.2, 0.4, -0.18, 0.15, 0.55, 0.2, CONCD)
    return mb

@asset('barrel')
def barrel():
    """ржавая бочка 200л."""
    mb = MB()
    mb.cyl(0, 0, 0, 0.30, 0.88, RUST, sides=10)
    mb.cyl(0, 0.88, 0, 0.28, 0.04, GUN, sides=10)
    return mb

@asset('barrel2')
def barrel2():
    """бочка лежащая на боку."""
    mb = MB()
    # лёжа: цилиндр вдоль x — аппроксимация боксом с закруглением
    mb.box(-0.44, 0.06, -0.28, 0.44, 0.60, 0.28, RUST)
    mb.box(-0.48, 0.12, -0.22, -0.44, 0.54, 0.22, GUN)
    mb.box(0.44, 0.12, -0.22, 0.48, 0.54, 0.22, GUN)
    return mb

@asset('stump')
def stump():
    """пень 0.5м."""
    mb = MB()
    mb.cyl(0, 0, 0, 0.30, 0.45, BARK, sides=8)
    return mb

@asset('logfallen')
def logfallen():
    """поваленный ствол 3м."""
    mb = MB()
    mb.box(-1.5, 0, -0.16, 1.5, 0.34, 0.16, BARK)
    mb.box(0.9, 0.1, -0.05, 1.9, 0.28, 0.10, BARK)  # отломившаяся вершина под углом аппроксим.
    return mb

# ============================== СБОРКА ==============================
def main():
    make_atlas()
    for name, fn in sorted(ASSETS.items()):
        mb = fn()
        path = os.path.join(OUT_MODELS, name + '.obj')
        mb.save(path)
        print('%s.obj  v=%d f=%d' % (name, len(mb.v), len(mb.f)))
    print('kit done: %d assets' % len(ASSETS))

if __name__ == '__main__':
    main()
