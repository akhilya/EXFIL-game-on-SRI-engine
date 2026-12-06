#!/usr/bin/env python3
# genicons.py — реальный 3D software-рендерер PS1-иконок для EXFIL.
# Рендерит все 17 предметов как настоящие low-poly 3D-модели с Z-буфером,
# освещением, Bayer 4x4 PS1-дизерингом и 8 реальными кадрами вращения на 360°.
import json
import math
import os
import uuid
import numpy as np
from PIL import Image

OUT = os.path.join('exfil', 'content', 'ui', 'icons')
BIG = os.path.join(OUT, 'big')

BAYER4 = np.array([
    [0, 8, 2, 10],
    [12, 4, 14, 6],
    [3, 11, 1, 9],
    [15, 7, 13, 5],
], dtype=np.float32) / 16.0 - 0.5


def meta_for(path, kind='texture'):
    rel = os.path.relpath(path, 'exfil/content').replace('\\', '/')
    asset_id = str(uuid.uuid5(uuid.NAMESPACE_URL, 'exfil-ui/' + rel))
    meta = {'version': 1, 'id': asset_id, 'kind': kind}
    with open(path + '.meta', 'w', encoding='utf-8') as f:
        json.dump(meta, f, indent=2)
        f.write('\n')


# ---------------- 3D примитивы (меши из треугольников) ----------------

class MeshBuilder:
    def __init__(self):
        self.tris = []  # (v0, v1, v2, color_rgb)

    def add_quad(self, a, b, c, d, col):
        self.tris.append((a, b, c, col))
        self.tris.append((a, c, d, col))

    def add_box(self, cx, cy, cz, sx, sy, sz, col, rot_z=0.0, rot_x=0.0):
        hx, hy, hz = sx * 0.5, sy * 0.5, sz * 0.5
        verts = np.array([
            [-hx, -hy, -hz], [hx, -hy, -hz], [hx, hy, -hz], [-hx, hy, -hz],
            [-hx, -hy,  hz], [hx, -hy,  hz], [hx, hy,  hz], [-hx, hy,  hz],
        ], dtype=np.float32)
        if rot_z != 0.0:
            c, s = math.cos(rot_z), math.sin(rot_z)
            rz = np.array([[c, -s, 0], [s, c, 0], [0, 0, 1]], dtype=np.float32)
            verts = verts @ rz.T
        if rot_x != 0.0:
            c, s = math.cos(rot_x), math.sin(rot_x)
            rx = np.array([[1, 0, 0], [0, c, -s], [0, s, c]], dtype=np.float32)
            verts = verts @ rx.T
        verts = verts + np.array([cx, cy, cz], dtype=np.float32)
        faces = [
            (0, 3, 2, 1), (4, 5, 6, 7),
            (0, 1, 5, 4), (2, 3, 7, 6),
            (0, 4, 7, 3), (1, 2, 6, 5),
        ]
        for i0, i1, i2, i3 in faces:
            self.add_quad(verts[i0], verts[i1], verts[i2], verts[i3], col)

    def add_cyl(self, cx, cy, cz, r, h, col, axis='y', segs=10, r_top=None):
        rt = r if r_top is None else r_top
        hh = h * 0.5
        ang = [2.0 * math.pi * i / segs for i in range(segs)]
        bot, top = [], []
        for a in ang:
            ca, sa = math.cos(a), math.sin(a)
            if axis == 'y':
                bot.append(np.array([cx + r * ca, cy - hh, cz + r * sa], dtype=np.float32))
                top.append(np.array([cx + rt * ca, cy + hh, cz + rt * sa], dtype=np.float32))
            elif axis == 'x':
                bot.append(np.array([cx - hh, cy + r * ca, cz + r * sa], dtype=np.float32))
                top.append(np.array([cx + hh, cy + rt * ca, cz + rt * sa], dtype=np.float32))
            else:
                bot.append(np.array([cx + r * ca, cy + r * sa, cz - hh], dtype=np.float32))
                top.append(np.array([cx + rt * ca, cy + rt * sa, cz + hh], dtype=np.float32))
        cbot = np.mean(bot, axis=0)
        ctop = np.mean(top, axis=0)
        for i in range(segs):
            j = (i + 1) % segs
            self.add_quad(bot[i], bot[j], top[j], top[i], col)
            self.tris.append((cbot, bot[j], bot[i], col))
            self.tris.append((ctop, top[i], top[j], col))

    def add_torus_ring(self, cx, cy, cz, R, r, col, segs=10, tilt_x=0.0):
        c_t, s_t = math.cos(tilt_x), math.sin(tilt_x)
        rx = np.array([[1, 0, 0], [0, c_t, -s_t], [0, s_t, c_t]], dtype=np.float32)
        for i in range(segs):
            a0 = 2.0 * math.pi * i / segs
            a1 = 2.0 * math.pi * ((i + 1) % segs) / segs
            p0 = np.array([R * math.cos(a0), R * math.sin(a0), 0.0], dtype=np.float32) @ rx.T
            p1 = np.array([R * math.cos(a1), R * math.sin(a1), 0.0], dtype=np.float32) @ rx.T
            mid = (p0 + p1) * 0.5
            seg_len = float(np.linalg.norm(p1 - p0)) * 1.15
            ang = math.atan2(p1[1] - p0[1], p1[0] - p0[0])
            self.add_box(cx + mid[0], cy + mid[1], cz + mid[2], seg_len, r * 2.0, r * 2.0, col, rot_z=ang)


# ---------------- Палитра реалистичных PS1-материалов ----------------
GUN_METAL = (128, 122, 114)
GUN_DARK = (78, 72, 68)
GUN_RUST = (138, 94, 68)
WOOD = (152, 92, 52)
WOOD_DARK = (108, 64, 36)
BRASS = (196, 154, 68)
COPPER = (176, 108, 56)
SHELL_RED = (168, 42, 34)
CLOTH = (204, 194, 174)
CLOTH_DIRTY = (164, 152, 130)
MED_CASE = (182, 176, 156)
MED_CROSS = (178, 34, 30)
OLIVE = (102, 114, 76)
OLIVE_DARK = (74, 82, 56)
GOLD = (214, 172, 54)
PCB = (46, 92, 56)
GLASS = (146, 174, 176)
LABEL_W = (212, 202, 182)
LABEL_R = (162, 46, 36)
TIN = (146, 138, 126)
LEATHER = (88, 54, 34)
PAPER = (196, 182, 148)
STAMP = (158, 38, 32)


# ---------------- 17 реальных 3D-моделей предметов ----------------

def build_pm():
    m = MeshBuilder()
    # Затвор и ствол ПМ
    m.add_box(0.08, 0.24, 0.0, 1.15, 0.24, 0.22, GUN_METAL)
    m.add_box(0.18, 0.14, 0.0, 0.92, 0.12, 0.19, GUN_DARK)
    m.add_cyl(0.68, 0.24, 0.0, 0.055, 0.16, GUN_DARK, axis='x', segs=8)
    # Рукоятка бакелитовая
    m.add_box(-0.34, -0.20, 0.0, 0.30, 0.62, 0.23, WOOD, rot_z=0.24)
    # Спусковая скоба
    m.add_box(0.05, -0.02, 0.0, 0.30, 0.06, 0.08, GUN_DARK)
    m.add_box(0.19, 0.05, 0.0, 0.06, 0.16, 0.08, GUN_DARK)
    return m


def build_ak():
    m = MeshBuilder()
    # Ствольная коробка
    m.add_box(-0.08, 0.14, 0.0, 0.72, 0.24, 0.18, GUN_DARK)
    # Ствол и газовая трубка
    m.add_cyl(0.68, 0.14, 0.0, 0.042, 0.88, GUN_METAL, axis='x', segs=8)
    m.add_cyl(0.46, 0.25, 0.0, 0.036, 0.42, GUN_DARK, axis='x', segs=8)
    m.add_box(0.96, 0.24, 0.0, 0.06, 0.16, 0.06, GUN_DARK)  # мушка
    # Деревянное цевьё
    m.add_box(0.44, 0.14, 0.0, 0.42, 0.17, 0.19, WOOD)
    # Деревянный приклад
    m.add_box(-0.74, 0.04, 0.0, 0.66, 0.24, 0.16, WOOD_DARK, rot_z=-0.15)
    # Пистолетная рукоять
    m.add_box(-0.28, -0.14, 0.0, 0.16, 0.36, 0.14, WOOD, rot_z=0.25)
    # Изогнутый магазин АК
    m.add_box(0.12, -0.16, 0.0, 0.18, 0.36, 0.13, GUN_RUST, rot_z=-0.22)
    m.add_box(0.20, -0.44, 0.0, 0.17, 0.32, 0.13, GUN_RUST, rot_z=-0.42)
    return m


def build_shotgun():
    m = MeshBuilder()
    # Двуствольный обрез
    m.add_cyl(0.32, 0.18, -0.055, 0.055, 1.05, GUN_METAL, axis='x', segs=8)
    m.add_cyl(0.32, 0.18,  0.055, 0.055, 1.05, GUN_METAL, axis='x', segs=8)
    # Колодка
    m.add_box(-0.24, 0.14, 0.0, 0.26, 0.20, 0.21, GUN_DARK)
    # Цевьё деревянное
    m.add_box(0.22, 0.08, 0.0, 0.48, 0.12, 0.19, WOOD)
    # Обрезанная рукоять-приклад
    m.add_box(-0.56, -0.08, 0.0, 0.52, 0.21, 0.17, WOOD_DARK, rot_z=0.45)
    return m


def build_ammo_918():
    m = MeshBuilder()
    # Картонная пачка + 3 латунных патрона рядом
    m.add_box(-0.20, -0.05, 0.0, 0.64, 0.72, 0.44, (132, 110, 78))
    m.add_box(-0.20, 0.10, 0.23, 0.56, 0.24, 0.03, LABEL_R)
    for idx, zoff in enumerate((-0.14, 0.0, 0.14)):
        m.add_cyl(0.32 + idx * 0.12, -0.14, zoff, 0.075, 0.44, BRASS, axis='y', segs=8)
        m.add_cyl(0.32 + idx * 0.12, 0.16, zoff, 0.070, 0.18, COPPER, axis='y', segs=8, r_top=0.02)
    return m


def build_ammo_545():
    m = MeshBuilder()
    # Армейская пачка 5.45 + длинные патроны
    m.add_box(-0.18, -0.06, 0.0, 0.66, 0.78, 0.42, OLIVE)
    m.add_box(-0.18, 0.04, 0.22, 0.58, 0.20, 0.03, CLOTH_DIRTY)
    for idx, zoff in enumerate((-0.13, 0.0, 0.13)):
        m.add_cyl(0.32 + idx * 0.11, -0.14, zoff, 0.055, 0.56, (108, 114, 86), axis='y', segs=8)
        m.add_cyl(0.32 + idx * 0.11, 0.24, zoff, 0.052, 0.24, COPPER, axis='y', segs=8, r_top=0.01)
    return m


def build_ammo_12k():
    m = MeshBuilder()
    # 3 красных гильзы 12 калибра с латунной юбкой
    for dx, dz in ((-0.28, -0.10), (0.04, 0.16), (0.30, -0.08)):
        m.add_cyl(dx, 0.08, dz, 0.15, 0.68, SHELL_RED, axis='y', segs=10)
        m.add_cyl(dx, -0.34, dz, 0.155, 0.22, BRASS, axis='y', segs=10)
    return m


def build_bandage():
    m = MeshBuilder()
    # Рулон бинта + свисающий край
    m.add_cyl(-0.08, 0.0, 0.0, 0.42, 0.56, CLOTH, axis='y', segs=12)
    m.add_cyl(-0.08, 0.0, 0.0, 0.15, 0.58, CLOTH_DIRTY, axis='y', segs=8)
    m.add_box(0.32, -0.06, 0.18, 0.34, 0.54, 0.06, CLOTH, rot_z=-0.08)
    return m


def build_medkit():
    m = MeshBuilder()
    # Советская/армейская аптечка-чемоданчик с красным крестом
    m.add_box(0.0, -0.06, 0.0, 1.05, 0.80, 0.36, MED_CASE)
    m.add_box(0.0, 0.42, 0.0, 0.42, 0.14, 0.12, GUN_DARK)  # ручка
    # Красный крест спереди и сзади
    for z in (0.19, -0.19):
        m.add_box(0.0, -0.06, z, 0.18, 0.52, 0.03, MED_CROSS)
        m.add_box(0.0, -0.06, z, 0.52, 0.18, 0.03, MED_CROSS)
    # Застёжки
    m.add_box(-0.34, 0.35, 0.0, 0.12, 0.08, 0.39, GUN_METAL)
    m.add_box( 0.34, 0.35, 0.0, 0.12, 0.08, 0.39, GUN_METAL)
    return m


def build_armor_light():
    m = MeshBuilder()
    # Лёгкий тактический жилет (передняя/задняя плиты + лямки)
    m.add_box(0.0, -0.06, 0.0, 0.88, 0.96, 0.34, OLIVE)
    m.add_box(-0.30, 0.54, 0.0, 0.22, 0.28, 0.30, OLIVE_DARK)
    m.add_box( 0.30, 0.54, 0.0, 0.22, 0.28, 0.30, OLIVE_DARK)
    # Подсумки спереди
    for dx in (-0.24, 0.0, 0.24):
        m.add_box(dx, -0.20, 0.21, 0.20, 0.34, 0.12, OLIVE_DARK)
    return m


def build_armor_heavy():
    m = MeshBuilder()
    # Тяжёлый бронежилет с бронепластиной и наплечниками
    m.add_box(0.0, -0.06, 0.0, 0.96, 1.02, 0.42, OLIVE_DARK)
    m.add_box(0.0, 0.02, 0.23, 0.66, 0.72, 0.10, GUN_DARK)
    m.add_box(0.0, 0.02, -0.23, 0.66, 0.72, 0.10, GUN_DARK)
    m.add_box(-0.48, 0.38, 0.0, 0.28, 0.38, 0.36, GUN_METAL, rot_z=0.22)
    m.add_box( 0.48, 0.38, 0.0, 0.28, 0.38, 0.36, GUN_METAL, rot_z=-0.22)
    m.add_box(0.0, 0.54, 0.0, 0.48, 0.18, 0.34, GUN_DARK)  # воротник
    return m


def build_val_chain():
    m = MeshBuilder()
    # Золотая цепь из крупных звеньев + кулон
    m.add_torus_ring(0.0, 0.08, 0.0, 0.48, 0.08, GOLD, segs=12, tilt_x=0.35)
    m.add_torus_ring(0.0, -0.44, 0.12, 0.18, 0.07, (238, 198, 76), segs=8, tilt_x=0.1)
    return m


def build_val_electronics():
    m = MeshBuilder()
    # Военная плата/блок с микросхемами и антенной
    m.add_box(0.0, -0.05, 0.0, 1.04, 0.74, 0.16, PCB)
    m.add_box(-0.24, 0.04, 0.11, 0.32, 0.30, 0.08, GUN_DARK)
    m.add_box( 0.22, 0.10, 0.11, 0.26, 0.24, 0.08, GUN_DARK)
    m.add_box( 0.18, -0.22, 0.11, 0.36, 0.14, 0.07, GUN_METAL)
    m.add_box(-0.48, -0.05, 0.0, 0.08, 0.54, 0.18, GOLD)
    m.add_cyl(0.38, 0.50, 0.0, 0.035, 0.42, GUN_METAL, axis='y', segs=6)
    return m


def build_val_meds():
    m = MeshBuilder()
    # Коробка медикаментов + флакон
    m.add_box(-0.18, -0.06, 0.0, 0.68, 0.82, 0.34, LABEL_W)
    m.add_box(-0.18, 0.10, 0.18, 0.60, 0.22, 0.03, (46, 128, 78))
    m.add_cyl(0.38, -0.14, 0.06, 0.18, 0.56, (158, 92, 42), axis='y', segs=10)
    m.add_cyl(0.38, 0.20, 0.06, 0.14, 0.16, LABEL_W, axis='y', segs=10)
    return m


def build_val_food():
    m = MeshBuilder()
    # Жестяная банка тушёнки
    m.add_cyl(0.0, 0.0, 0.0, 0.44, 0.78, TIN, axis='y', segs=12)
    m.add_cyl(0.0, 0.0, 0.0, 0.455, 0.48, LABEL_R, axis='y', segs=12)
    m.add_cyl(0.0, 0.04, 0.0, 0.462, 0.18, LABEL_W, axis='y', segs=12)
    return m


def build_val_vodka():
    m = MeshBuilder()
    # Бутылка водки
    m.add_cyl(0.0, -0.18, 0.0, 0.30, 0.76, GLASS, axis='y', segs=10)
    m.add_cyl(0.0, 0.28, 0.0, 0.30, 0.18, GLASS, axis='y', segs=10, r_top=0.11)
    m.add_cyl(0.0, 0.48, 0.0, 0.11, 0.28, GLASS, axis='y', segs=8)
    m.add_cyl(0.0, 0.64, 0.0, 0.12, 0.10, GUN_METAL, axis='y', segs=8)
    m.add_cyl(0.0, -0.14, 0.0, 0.312, 0.34, LABEL_W, axis='y', segs=10)
    m.add_cyl(0.0, -0.06, 0.0, 0.318, 0.10, (54, 84, 140), axis='y', segs=10)
    return m


def build_val_watch():
    m = MeshBuilder()
    # Наручные часы с кожаным ремешком и золотым корпусом
    m.add_box(0.0, 0.0, 0.0, 0.30, 1.24, 0.12, LEATHER)
    m.add_cyl(0.0, 0.0, 0.04, 0.36, 0.18, GOLD, axis='z', segs=12)
    m.add_cyl(0.0, 0.0, 0.10, 0.28, 0.08, LABEL_W, axis='z', segs=12)
    m.add_box(0.0, 0.08, 0.15, 0.04, 0.18, 0.03, GUN_DARK)
    m.add_box(0.08, 0.0, 0.15, 0.16, 0.04, 0.03, STAMP)
    return m


def build_val_docs():
    m = MeshBuilder()
    # Папка с секретными документами и красной печатью
    m.add_box(0.0, 0.0, 0.0, 0.86, 1.06, 0.12, (124, 96, 62))
    m.add_box(0.04, 0.02, 0.08, 0.76, 0.94, 0.04, PAPER)
    for dy in (0.28, 0.14, 0.0, -0.14):
        m.add_box(0.04, dy, 0.11, 0.56, 0.04, 0.02, (82, 72, 58))
    m.add_box(-0.14, -0.32, 0.11, 0.24, 0.14, 0.02, STAMP)
    return m


def build_smg():
    m = MeshBuilder()
    m.add_box(0.05, 0.16, 0.0, 1.05, 0.24, 0.22, GUN_DARK)
    m.add_cyl(0.68, 0.18, 0.0, 0.055, 0.34, GUN_METAL, axis='x', segs=8)
    m.add_box(-0.22, -0.26, 0.0, 0.24, 0.54, 0.20, GUN_METAL, rot_z=0.14)
    m.add_box(0.22, -0.34, 0.0, 0.16, 0.62, 0.14, GUN_DARK, rot_z=-0.08)
    m.add_box(-0.56, 0.20, 0.0, 0.42, 0.08, 0.12, GUN_METAL)
    return m


def build_carbine():
    m = MeshBuilder()
    m.add_box(-0.18, 0.02, 0.0, 1.45, 0.20, 0.20, WOOD)
    m.add_box(-0.98, -0.10, 0.0, 0.44, 0.34, 0.20, WOOD, rot_z=0.12)
    m.add_box(0.20, 0.16, 0.0, 1.05, 0.14, 0.16, GUN_METAL)
    m.add_cyl(0.88, 0.18, 0.0, 0.045, 0.72, GUN_DARK, axis='x', segs=8)
    m.add_box(0.18, -0.14, 0.0, 0.28, 0.24, 0.14, GUN_DARK)
    return m


def build_tourniquet():
    m = MeshBuilder()
    m.add_torus_ring(0.0, 0.0, 0.0, 0.44, 0.11, (162, 44, 34), segs=12, tilt_x=0.45)
    m.add_box(0.0, 0.36, 0.08, 0.56, 0.14, 0.12, GUN_DARK, rot_z=0.25)
    return m


def build_painkillers():
    m = MeshBuilder()
    m.add_box(0.0, 0.0, 0.0, 0.88, 0.54, 0.16, TIN)
    for px in (-0.24, 0.0, 0.24):
        for py in (-0.12, 0.12):
            m.add_cyl(px, py, 0.09, 0.09, 0.08, LABEL_W, axis='z', segs=8)
    return m


def build_ai2():
    m = MeshBuilder()
    m.add_box(0.0, 0.0, 0.0, 0.84, 0.76, 0.28, (216, 128, 42))
    m.add_box(0.0, 0.0, 0.15, 0.42, 0.12, 0.02, LABEL_W)
    m.add_box(0.0, 0.0, 0.15, 0.12, 0.42, 0.02, LABEL_W)
    return m


def build_morphine():
    m = MeshBuilder()
    m.add_cyl(0.0, -0.05, 0.0, 0.12, 0.72, GLASS, axis='y', segs=10)
    m.add_cyl(0.0, -0.15, 0.0, 0.09, 0.34, (196, 178, 86), axis='y', segs=8)
    m.add_cyl(0.0, 0.42, 0.0, 0.03, 0.36, TIN, axis='y', segs=6)
    m.add_box(0.0, -0.44, 0.0, 0.30, 0.08, 0.20, LABEL_R)
    return m


def build_water_flask():
    m = MeshBuilder()
    m.add_cyl(0.0, -0.06, 0.0, 0.44, 0.72, OLIVE, axis='y', segs=10)
    m.add_cyl(0.0, 0.38, 0.0, 0.12, 0.18, GUN_DARK, axis='y', segs=8)
    m.add_box(0.0, -0.06, 0.0, 0.92, 0.16, 0.22, OLIVE_DARK)
    return m


def build_energy_drink():
    m = MeshBuilder()
    m.add_cyl(0.0, 0.0, 0.0, 0.26, 0.86, (38, 92, 134), axis='y', segs=10)
    m.add_cyl(0.0, 0.42, 0.0, 0.24, 0.06, TIN, axis='y', segs=10)
    m.add_box(0.0, 0.04, 0.24, 0.18, 0.42, 0.05, AMBER_C if False else GOLD, rot_z=0.35)
    return m


def build_armor_kevlar():
    m = MeshBuilder()
    m.add_box(0.0, -0.04, 0.0, 0.96, 1.06, 0.44, (44, 62, 84))
    m.add_box(-0.34, 0.56, 0.0, 0.22, 0.22, 0.36, (32, 46, 64))
    m.add_box(0.34, 0.56, 0.0, 0.22, 0.22, 0.36, (32, 46, 64))
    m.add_box(0.0, 0.06, 0.23, 0.58, 0.56, 0.06, GUN_DARK)
    return m


def build_bolts():
    m = MeshBuilder()
    for bx, bz in ((-0.24, -0.10), (0.20, 0.12)):
        m.add_cyl(bx, 0.0, bz, 0.08, 0.56, TIN, axis='y', segs=6)
        m.add_cyl(bx, 0.28, bz, 0.16, 0.10, GUN_METAL, axis='y', segs=6)
    m.add_cyl(0.0, -0.22, 0.24, 0.18, 0.12, GUN_RUST, axis='y', segs=6)
    return m


def build_duct_tape():
    m = MeshBuilder()
    m.add_cyl(0.0, 0.0, 0.0, 0.46, 0.34, (36, 94, 178), axis='y', segs=12)
    m.add_cyl(0.0, 0.0, 0.0, 0.22, 0.36, PAPER, axis='y', segs=10)
    return m


def build_batteries():
    m = MeshBuilder()
    for bx, col in ((-0.20, (42, 118, 62)), (0.20, (168, 52, 36))):
        m.add_cyl(bx, 0.0, 0.0, 0.17, 0.68, col, axis='y', segs=10)
        m.add_cyl(bx, 0.36, 0.0, 0.07, 0.08, COPPER, axis='y', segs=8)
    return m


def build_spark_plug():
    m = MeshBuilder()
    m.add_cyl(0.0, 0.18, 0.0, 0.14, 0.44, LABEL_W, axis='y', segs=8)
    m.add_cyl(0.0, -0.10, 0.0, 0.20, 0.18, TIN, axis='y', segs=6)
    m.add_cyl(0.0, -0.30, 0.0, 0.12, 0.24, GUN_DARK, axis='y', segs=8)
    return m


def build_wrench():
    m = MeshBuilder()
    m.add_box(0.0, 0.0, 0.0, 0.18, 1.05, 0.10, TIN, rot_z=0.35)
    m.add_box(-0.22, 0.48, 0.0, 0.34, 0.28, 0.14, GUN_METAL, rot_z=0.35)
    return m


def build_copper_wire():
    m = MeshBuilder()
    m.add_torus_ring(0.0, 0.0, 0.0, 0.42, 0.10, COPPER, segs=12, tilt_x=0.35)
    m.add_torus_ring(0.05, 0.08, 0.06, 0.36, 0.09, COPPER, segs=12, tilt_x=0.55)
    return m


def build_matches():
    m = MeshBuilder()
    m.add_box(0.0, 0.0, 0.0, 0.68, 0.44, 0.22, WOOD)
    m.add_box(0.0, 0.02, 0.12, 0.54, 0.32, 0.02, LABEL_R)
    return m


def build_cigarettes():
    m = MeshBuilder()
    m.add_box(0.0, 0.0, 0.0, 0.56, 0.82, 0.24, LABEL_R)
    m.add_box(0.0, 0.26, 0.02, 0.54, 0.24, 0.24, LABEL_W)
    return m


def build_compass():
    m = MeshBuilder()
    m.add_cyl(0.0, 0.0, 0.0, 0.46, 0.18, OLIVE_DARK, axis='z', segs=12)
    m.add_cyl(0.0, 0.0, 0.10, 0.36, 0.04, LABEL_W, axis='z', segs=12)
    m.add_box(0.0, 0.08, 0.13, 0.06, 0.28, 0.03, MED_CROSS, rot_z=0.4)
    return m


def build_gas_filter():
    m = MeshBuilder()
    m.add_cyl(0.0, 0.0, 0.0, 0.46, 0.52, OLIVE, axis='y', segs=12)
    m.add_cyl(0.0, 0.30, 0.0, 0.18, 0.12, GUN_DARK, axis='y', segs=10)
    return m


def build_usb_drive():
    m = MeshBuilder()
    m.add_box(0.0, -0.10, 0.0, 0.32, 0.68, 0.14, GUN_DARK)
    m.add_box(0.0, 0.34, 0.0, 0.24, 0.22, 0.10, TIN)
    m.add_box(0.0, -0.24, 0.08, 0.10, 0.08, 0.02, PCB)
    return m


def build_dogtag():
    m = MeshBuilder()
    m.add_box(0.0, 0.0, 0.0, 0.46, 0.72, 0.06, TIN, rot_z=0.18)
    m.add_torus_ring(0.0, 0.44, 0.0, 0.14, 0.03, GUN_METAL, segs=8, tilt_x=0.2)
    return m


def build_binoculars():
    m = MeshBuilder()
    m.add_cyl(-0.24, 0.0, 0.0, 0.19, 0.72, OLIVE_DARK, axis='z', segs=10, r_top=0.13)
    m.add_cyl(0.24, 0.0, 0.0, 0.19, 0.72, OLIVE_DARK, axis='z', segs=10, r_top=0.13)
    m.add_box(0.0, 0.0, 0.0, 0.34, 0.14, 0.22, GUN_DARK)
    return m


def build_keycard():
    m = MeshBuilder()
    m.add_box(0.0, 0.0, 0.0, 0.88, 0.56, 0.05, (42, 128, 72), rot_z=0.12)
    m.add_box(-0.22, 0.06, 0.04, 0.18, 0.14, 0.02, GOLD, rot_z=0.12)
    m.add_box(0.0, -0.16, 0.04, 0.84, 0.10, 0.02, GUN_DARK, rot_z=0.12)
    return m


ITEMS = {
    'pm': build_pm, 'smg': build_smg, 'shotgun': build_shotgun, 'carbine': build_carbine, 'ak': build_ak,
    'ammo_918': build_ammo_918, 'ammo_545': build_ammo_545, 'ammo_12k': build_ammo_12k,
    'bandage': build_bandage, 'tourniquet': build_tourniquet, 'painkillers': build_painkillers,
    'ai2': build_ai2, 'medkit': build_medkit, 'morphine': build_morphine,
    'water_flask': build_water_flask, 'energy_drink': build_energy_drink,
    'armor_light': build_armor_light, 'armor_kevlar': build_armor_kevlar, 'armor_heavy': build_armor_heavy,
    'val_chain': build_val_chain, 'val_electronics': build_val_electronics,
    'val_meds': build_val_meds, 'val_food': build_val_food,
    'val_vodka': build_val_vodka, 'val_watch': build_val_watch, 'val_docs': build_val_docs,
    'bolts': build_bolts, 'duct_tape': build_duct_tape, 'batteries': build_batteries,
    'spark_plug': build_spark_plug, 'wrench': build_wrench, 'copper_wire': build_copper_wire,
    'matches': build_matches, 'cigarettes': build_cigarettes, 'compass': build_compass,
    'gas_filter': build_gas_filter, 'usb_drive': build_usb_drive, 'dogtag': build_dogtag,
    'binoculars': build_binoculars, 'keycard': build_keycard,
}


# ---------------- PS1 Software 3D Rasterizer (NumPy Z-buffer) ----------------

def render_mesh(mesh, size=64, yaw=0.0, pitch=0.34, cam_dist=2.75):
    cy, sy = math.cos(yaw), math.sin(yaw)
    cp, sp = math.cos(pitch), math.sin(pitch)
    ry = np.array([[cy, 0, sy], [0, 1, 0], [-sy, 0, cy]], dtype=np.float32)
    rx = np.array([[1, 0, 0], [0, cp, -sp], [0, sp, cp]], dtype=np.float32)
    rot = rx @ ry

    light_key = np.array([0.55, 0.72, 0.62], dtype=np.float32)
    light_key /= np.linalg.norm(light_key)
    light_rim = np.array([-0.65, 0.25, -0.55], dtype=np.float32)
    light_rim /= np.linalg.norm(light_rim)

    color_buf = np.zeros((size, size, 4), dtype=np.uint8)
    z_buf = np.full((size, size), 1e9, dtype=np.float32)
    fov = size * 1.18
    half = size * 0.5

    for v0, v1, v2, col in mesh.tris:
        p0 = rot @ v0
        p1 = rot @ v1
        p2 = rot @ v2

        n = np.cross(p1 - p0, p2 - p0)
        nlen = float(np.linalg.norm(n))
        if nlen < 1e-6:
            continue
        n /= nlen

        z0, z1, z2 = p0[2] + cam_dist, p1[2] + cam_dist, p2[2] + cam_dist
        if z0 <= 0.2 or z1 <= 0.2 or z2 <= 0.2:
            continue

        sx0, sy0 = p0[0] * fov / z0 + half, -p0[1] * fov / z0 + half
        sx1, sy1 = p1[0] * fov / z1 + half, -p1[1] * fov / z1 + half
        sx2, sy2 = p2[0] * fov / z2 + half, -p2[1] * fov / z2 + half

        # Двусторонний рендер с корректной нормалью к камере
        area = (sx1 - sx0) * (sy2 - sy0) - (sx2 - sx0) * (sy1 - sy0)
        if abs(area) < 0.05:
            continue
        if area < 0:
            n = -n

        # Тёплое освещение PS1 (лампа + блик + контровой свет для читаемости на тёмной сетке)
        diff = max(0.0, float(np.dot(n, light_key)))
        rim = max(0.0, float(np.dot(n, light_rim))) * 0.35
        spec = (max(0.0, float(np.dot(n, np.array([0.35, 0.55, 0.75], dtype=np.float32)))) ** 6) * 0.32
        illum = 0.44 + diff * 0.88 + rim + spec
        r_f = min(255.0, col[0] * illum * 1.03)
        g_f = min(255.0, col[1] * illum * 0.99)
        b_f = min(255.0, col[2] * illum * 0.94)

        minx = max(0, int(math.floor(min(sx0, sx1, sx2))))
        maxx = min(size - 1, int(math.ceil(max(sx0, sx1, sx2))))
        miny = max(0, int(math.floor(min(sy0, sy1, sy2))))
        maxy = min(size - 1, int(math.ceil(max(sy0, sy1, sy2))))
        if minx > maxx or miny > maxy:
            continue

        xs = np.arange(minx, maxx + 1, dtype=np.float32) + 0.5
        ys = np.arange(miny, maxy + 1, dtype=np.float32) + 0.5
        gx, gy = np.meshgrid(xs, ys)

        w0 = (sx2 - sx1) * (gy - sy1) - (sy2 - sy1) * (gx - sx1)
        w1 = (sx0 - sx2) * (gy - sy2) - (sy0 - sy2) * (gx - sx2)
        w2 = (sx1 - sx0) * (gy - sy0) - (sy1 - sy0) * (gx - sx0)
        if area > 0:
            inside = (w0 >= 0) & (w1 >= 0) & (w2 >= 0)
        else:
            inside = (w0 <= 0) & (w1 <= 0) & (w2 <= 0)
        if not np.any(inside):
            continue

        inv_a = 1.0 / area
        b0 = w0 * inv_a
        b1 = w1 * inv_a
        b2 = w2 * inv_a
        zz = b0 * z0 + b1 * z1 + b2 * z2

        sub_z = z_buf[miny:maxy + 1, minx:maxx + 1]
        mask = inside & (zz < sub_z)
        if not np.any(mask):
            continue

        sub_z[mask] = zz[mask]

        # PS1 5-bit квантизация + Bayer 4x4 дизеринг
        bm = BAYER4[np.arange(miny, maxy + 1)[:, None] & 3, np.arange(minx, maxx + 1)[None, :] & 3] * 10.0
        rr = np.clip(((r_f + bm) // 8) * 8, 0, 255).astype(np.uint8)
        gg = np.clip(((g_f + bm) // 8) * 8, 0, 255).astype(np.uint8)
        bb = np.clip(((b_f + bm) // 8) * 8, 0, 255).astype(np.uint8)

        sub_c = color_buf[miny:maxy + 1, minx:maxx + 1]
        sub_c[mask, 0] = rr[mask]
        sub_c[mask, 1] = gg[mask]
        sub_c[mask, 2] = bb[mask]
        sub_c[mask, 3] = 255

    # Без жёсткой обводки — 3D-объекты органично парят в полумраке (RE/SH PS1)
    return Image.fromarray(color_buf, 'RGBA')


def main():
    os.makedirs(OUT, exist_ok=True)
    os.makedirs(BIG, exist_ok=True)
    for iid, fn in ITEMS.items():
        mesh = fn()
        for f in range(8):
            yaw = 0.45 + (f / 8.0) * 2.0 * math.pi
            fr64 = render_mesh(mesh, size=64, yaw=yaw, pitch=0.34, cam_dist=2.75)
            p_small = os.path.join(OUT, f'{iid}_f{f}.png')
            p_big = os.path.join(BIG, f'{iid}_f{f}.png')
            fr64.resize((48, 48), Image.NEAREST).save(p_small)
            fr64.resize((96, 96), Image.NEAREST).save(p_big)
            meta_for(p_small)
            meta_for(p_big)
    print(f'3D PS1 icons rendered: {len(ITEMS)} items x 8 angles -> {BIG}')


if __name__ == '__main__':
    main()
