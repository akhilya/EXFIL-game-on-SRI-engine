#!/usr/bin/env python3
"""Import static kit pieces into content, preserving gltf+bin+texture layout.
usage: import_kit.py <src-gltf-dir> <content-dest> <logical-prefix> [texture-src-dir]
Each .gltf becomes <dest>/<name>/ with its .bin and referenced textures copied.
Generates .meta via sidecar format directly (kind mesh)."""
import json, os, shutil, sys, uuid

def main():
    src, dest, logical = sys.argv[1], sys.argv[2], sys.argv[3]
    texsrc = sys.argv[4] if len(sys.argv) > 4 else None
    os.makedirs(dest, exist_ok=True)
    count = 0
    for f in sorted(os.listdir(src)):
        if not f.endswith('.gltf'):
            continue
        name = f[:-5]
        # пропускаем явно неподходящие
        folder = os.path.join(dest, name)
        os.makedirs(folder, exist_ok=True)
        g = json.load(open(os.path.join(src, f), encoding='utf-8'))
        # копируем gltf и его буферы
        shutil.copy(os.path.join(src, f), os.path.join(folder, 'model.gltf'))
        copied = set()
        for buf in g.get('buffers', []):
            uri = buf.get('uri', '')
            if uri and not uri.startswith('data:') and uri not in copied:
                p = os.path.join(src, uri)
                if os.path.exists(p):
                    shutil.copy(p, os.path.join(folder, os.path.basename(uri)))
                    copied.add(uri)
        # текстуры: из gltf images или общая папка
        for img in g.get('images', []):
            uri = img.get('uri', '')
            if uri and not uri.startswith('data:'):
                for cand in [os.path.join(src, uri), os.path.join(texsrc or src, os.path.basename(uri))]:
                    if os.path.exists(cand):
                        shutil.copy(cand, os.path.join(folder, os.path.basename(uri)))
                        break
        # если текстур нет рядом, но есть общая — копим все png из texsrc один раз в первую папку? нет — в каждую свою по референсу
        with open(os.path.join(folder, 'model.gltf.meta'), 'w') as mf:
            json.dump({'version': 1, 'id': str(uuid.uuid4()), 'kind': 'mesh', 'centerOnLoad': False}, mf, indent=1)
        count += 1
    print(f'{count} models imported to {dest}')

if __name__ == '__main__':
    main()
