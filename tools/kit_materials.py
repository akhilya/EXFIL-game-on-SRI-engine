#!/usr/bin/env python3
"""Wire kit textures into material instances and mesh metas.
usage: kit_materials.py <kit-content-dir> <logical-prefix> <texture-filename>
Creates shared material instance in kit root, adds materials[] to every model.gltf.meta."""
import json, os, sys, uuid

def main():
    kitdir, logical, texname = sys.argv[1], sys.argv[2], sys.argv[3]
    # 1. найти каноническую текстуру (первая попавшаяся копия) и прочитать её meta id
    texpath = None
    for root, dirs, files in os.walk(kitdir):
        if texname in files:
            texpath = os.path.join(root, texname)
            break
    if not texpath:
        raise SystemExit(f'texture {texname} not found under {kitdir}')
    texmeta = json.load(open(texpath + '.meta'))
    texid = texmeta['id']
    # логический путь текстуры — от content root
    rel = os.path.relpath(texpath, 'exfil/content').replace(chr(92), '/')
    texlogical = 'game/' + rel

    # 2. общий material instance в корне кита
    inst_name = 'kit.material-instance.json'
    inst_id = str(uuid.uuid4())
    inst = {
        'version': 2,
        'material': {'id': '37ed2583-96ec-4820-b86c-281450224e4d', 'path': 'engine/primitives/default.material.json'},
        'parameters': {'albedoTexture': {'id': texid, 'path': texlogical}}
    }
    with open(os.path.join(kitdir, inst_name), 'w') as f:
        json.dump(inst, f, indent=1)
    with open(os.path.join(kitdir, inst_name + '.meta'), 'w') as f:
        json.dump({'version': 1, 'kind': 'materialInstance', 'id': inst_id}, f, indent=1)
    instlogical = logical + '/' + inst_name

    # 3. прописать materials[] в каждом mesh meta по числу слотов из gltf
    count = 0
    for root, dirs, files in os.walk(kitdir):
        if 'model.gltf.meta' not in files or 'model.gltf' not in files:
            continue
        g = json.load(open(os.path.join(root, 'model.gltf'), encoding='utf-8'))
        slots = max(1, len(g.get('materials', [])))
        metapath = os.path.join(root, 'model.gltf.meta')
        meta = json.load(open(metapath))
        meta['materials'] = [{'id': inst_id, 'path': instlogical} for _ in range(slots)]
        with open(metapath, 'w') as f:
            json.dump(meta, f, indent=1)
        count += 1
    print(f'{count} mesh metas wired to {instlogical}')

if __name__ == '__main__':
    main()
