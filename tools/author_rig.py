#!/usr/bin/env python3
"""Author engine rig descriptors for a self-contained GLB, following TestBot structure.
usage: author_rig.py <glb-path> <content-dest-dir> <logical-prefix>
example: author_rig.py assets_src/ual.glb exfil/content/models/Soldier game/models/Soldier
Reads animation clip names from the GLB itself."""
import json, struct, sys, uuid, shutil, os

def read_glb_json(path):
    with open(path, 'rb') as f:
        magic, ver, total = struct.unpack('<III', f.read(12))
        assert magic == 0x46546C67, 'not a GLB'
        clen, ctype = struct.unpack('<II', f.read(8))
        return json.loads(f.read(clen))

def main():
    glb_path, dest, logical = sys.argv[1], sys.argv[2], sys.argv[3]
    os.makedirs(dest, exist_ok=True)
    g = read_glb_json(glb_path)
    clips = [a.get('name', f'clip{i}') for i, a in enumerate(g.get('animations', []))]

    ids = {k: str(uuid.uuid4()) for k in ['mesh', 'skeleton', 'skinned']}
    clip_ids = {c: str(uuid.uuid4()) for c in clips}

    shutil.copy(glb_path, os.path.join(dest, 'model.glb'))
    def write(name, obj, meta):
        with open(os.path.join(dest, name), 'w') as f:
            json.dump(obj, f, indent=1)
        with open(os.path.join(dest, name + '.meta'), 'w') as f:
            json.dump(meta, f, indent=1)

    write('model.glb'.replace('model.glb','model.glb'), None, None) if False else None
    # glb meta only
    with open(os.path.join(dest, 'model.glb.meta'), 'w') as f:
        json.dump({'version': 1, 'id': ids['mesh'], 'kind': 'mesh', 'centerOnLoad': False}, f, indent=1)

    write('model.skeleton.json',
          {'version': 1, 'source': {'id': ids['mesh'], 'path': f'{logical}/model.glb'}},
          {'version': 1, 'id': ids['skeleton'], 'kind': 'skeleton'})
    write('model.skinned-mesh.json',
          {'version': 1, 'skeleton': {'id': ids['skeleton'], 'path': f'{logical}/model.skeleton.json'}},
          {'version': 1, 'id': ids['skinned'], 'kind': 'skinnedMesh'})
    for c in clips:
        fn = c.lower().replace(' ', '_') + '.animation.json'
        write(fn,
              {'version': 1, 'skeleton': {'id': ids['skeleton'], 'path': f'{logical}/model.skeleton.json'}, 'clip': c},
              {'version': 1, 'id': clip_ids[c], 'kind': 'animationClip'})

    manifest = {'logical': logical, 'mesh': ids['mesh'], 'skeleton': ids['skeleton'],
                'skinned': ids['skinned'], 'clips': clip_ids}
    with open(os.path.join(dest, 'rig.ids.json'), 'w') as f:
        json.dump(manifest, f, indent=1)
    print(f'{len(clips)} clips authored in {dest}')

if __name__ == '__main__':
    main()
