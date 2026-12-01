# mkmips.py — конвертирует png-текстуры в DDS с полной мип-цепочкой (некомпрессed A8R8G8B8)
# DDS-путь лоадера движка сохраняет мипы, в отличие от WIC-пути для png.
import struct, sys, os
from PIL import Image

def write_dds_with_mips(png_path, dds_path):
    im = Image.open(png_path).convert('RGBA')
    w, h = im.size
    # мип-цепочка до 1x1
    levels = [im]
    while levels[-1].size[0] > 1 or levels[-1].size[1] > 1:
        nw, nh = max(1, levels[-1].size[0] // 2), max(1, levels[-1].size[1] // 2)
        levels.append(levels[-1].resize((nw, nh), Image.LANCZOS))
    # alpha-coverage preservation: в низких мипах усреднённая альфа проваливается под
    # порог клипа и листва мерцает. Бустим альфу прогрессивно по уровням.
    if im.mode == 'RGBA':
        has_transparency = any(px[3] < 250 for px in list(levels[0].getdata())[::97])
        if has_transparency:
            import math as _m
            boosted = [levels[0]]
            for li, lvl in enumerate(levels[1:], 1):
                boost = 1.0 + li * 0.45
                px = lvl.load()
                for yy in range(lvl.size[1]):
                    for xx in range(lvl.size[0]):
                        c = px[xx, yy]
                        if 0 < c[3] < 255:
                            px[xx, yy] = (c[0], c[1], c[2], min(255, int(c[3] * boost)))
                boosted.append(lvl)
            levels = boosted
    DDSD_CAPS, DDSD_HEIGHT, DDSD_WIDTH, DDSD_PITCH = 0x1, 0x2, 0x4, 0x8
    DDSD_PIXELFORMAT, DDSD_MIPMAPCOUNT = 0x1000, 0x20000
    DDPF_ALPHAPIXELS, DDPF_RGB = 0x1, 0x40
    DDSCAPS_COMPLEX, DDSCAPS_TEXTURE, DDSCAPS_MIPMAP = 0x8, 0x1000, 0x400000
    flags = DDSD_CAPS | DDSD_HEIGHT | DDSD_WIDTH | DDSD_PITCH | DDSD_PIXELFORMAT | DDSD_MIPMAPCOUNT
    header = b'DDS ' + struct.pack('<I', 124)
    header += struct.pack('<I', flags)
    header += struct.pack('<I', h) + struct.pack('<I', w)
    header += struct.pack('<I', w * 4)  # pitch
    header += struct.pack('<I', 0)      # depth
    header += struct.pack('<I', len(levels))
    header += b'\x00' * (11 * 4)        # reserved
    # pixel format (32 bytes)
    header += struct.pack('<I', 32)
    header += struct.pack('<I', DDPF_RGB | DDPF_ALPHAPIXELS)
    header += struct.pack('<I', 0)      # fourcc=0 (некомпрессed)
    header += struct.pack('<I', 32)     # bitcount
    header += struct.pack('<IIII', 0x00FF0000, 0x0000FF00, 0x000000FF, 0xFF000000)
    # caps
    header += struct.pack('<I', DDSCAPS_TEXTURE | DDSCAPS_MIPMAP | DDSCAPS_COMPLEX)
    header += struct.pack('<IIII', 0, 0, 0, 0)
    body = b''
    for lvl in levels:
        lw, lh = lvl.size
        px = lvl.tobytes()  # RGBA порядок по байтам
        # в A8R8G8B8 память little-endian: B,G,R,A
        out = bytearray(len(px))
        out[0::4] = px[2::4]  # B
        out[1::4] = px[1::4]  # G
        out[2::4] = px[0::4]  # R
        out[3::4] = px[3::4]  # A
        body += bytes(out)
    with open(dds_path, 'wb') as f:
        f.write(header + body)
    print(f'{dds_path}: {w}x{h}, {len(levels)} mips, {len(header)+len(body)} bytes')

count = 0
for name in sorted(os.listdir('exfil/content/textures')):
    if not name.endswith('.png'):
        continue
    write_dds_with_mips(f'exfil/content/textures/{name}', f'exfil/content/textures/{name[:-4]}.dds')
    count += 1
print(f'converted {count} textures')
