#!/usr/bin/env python3
"""Prepare a Cransh-style FPS weapon gltf for the engine:
- rename 'Rig|AK_X' clips to clean lowercase names
- remap TEXCOORD_0: arms meshes -> left half, weapon meshes -> right half of a combined atlas
Usage: prep_fpweapon.py input.gltf output.gltf arms_mesh_substr
Then gltf_to_engine_glb.py packs it."""
import json, struct, sys, re

CTYPE_FMT = {5126: 'f'}
NCOMP = {'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}

def main():
    inp, outp, arms_pat = sys.argv[1], sys.argv[2], sys.argv[3]
    g = json.load(open(inp, encoding='utf-8'))
    import os
    base = os.path.dirname(inp)
    bufuri = g['buffers'][0]['uri']
    blob = bytearray(open(os.path.join(base, bufuri), 'rb').read())

    # 1. clean clip names: 'Rig|AK_Reload_full' -> 'reload_full'
    for a in g.get('animations', []):
        name = a.get('name', '')
        tail = name.split('|')[-1]
        tail = re.sub(r'^[A-Za-z0-9]+?_', '', tail) if tail.startswith(('AK_',)) else tail
        a['name'] = tail.lower()
    print('clips:', [a['name'] for a in g.get('animations', [])])

    # 2. uv remap per mesh
    edited = set()
    for m in g['meshes']:
        is_arms = arms_pat.lower() in (m.get('name') or '').lower()
        for p in m['primitives']:
            idx = p['attributes'].get('TEXCOORD_0')
            if idx is None or idx in edited:
                continue
            edited.add(idx)
            acc = g['accessors'][idx]
            bv = g['bufferViews'][acc['bufferView']]
            off = bv.get('byteOffset', 0) + acc.get('byteOffset', 0)
            stride = bv.get('byteStride') or 8
            assert acc['componentType'] == 5126 and acc['type'] == 'VEC2'
            for i in range(acc['count']):
                u, v = struct.unpack_from('<ff', blob, off + i * stride)
                u2 = u * 0.5 if is_arms else u * 0.5 + 0.5
                struct.pack_into('<ff', blob, off + i * stride, u2, v)
        print(('arms ' if is_arms else 'weap ') + (m.get('name') or '?'), 'uv remapped')

    # write patched bin + gltf
    binout = os.path.splitext(outp)[0] + '.bin'
    with open(binout, 'wb') as f:
        f.write(bytes(blob))
    g['buffers'] = [{'byteLength': len(blob), 'uri': os.path.basename(binout)}]
    with open(outp, 'w', encoding='utf-8') as f:
        json.dump(g, f, separators=(',', ':'))
    print('wrote', outp, binout)

if __name__ == '__main__':
    main()
