# gen_packs_jobs.py — генерирует packs_jobs.json для integrate_packs
import json, os, glob

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
EP = os.path.join(ROOT, 'assets_src', 'env_packs')
jobs = []

def add(src, pack, name, cutout=False, emissive_boost=1.0):
    jobs.append({'src': src.replace('\\', '/'), 'pack': pack, 'name': name,
                 'cutout': cutout, 'emissive_boost': emissive_boost})

# gas station: все кроме GAS_All и Road_Tile
for f in sorted(glob.glob(os.path.join(EP, 'psx-gas-station', 'PSX_Gas_Station', 'Models', 'GLB', 'GAS_*.glb'))):
    n = os.path.splitext(os.path.basename(f))[0]
    if n in ('GAS_All', 'GAS_Road_Tile'):
        continue
    add(f, 'gas', n.replace('GAS_', '').lower())

# fences: все
for f in sorted(glob.glob(os.path.join(EP, 'all_fences', 'Fences', '**', '*.glb'), recursive=True)):
    n = os.path.splitext(os.path.basename(f))[0]
    add(f, 'fence', n.lower())

# graveyard: cemetery + nature
for sub in ('cemetery', 'nature'):
    for f in sorted(glob.glob(os.path.join(EP, 'psx-horror-vol-1-starter', 'PSXHorrorVol1Starter', 'glb_embedded', sub, '*.glb'))):
        n = os.path.splitext(os.path.basename(f))[0]
        cut = 'grass' in n or 'tree' in n
        add(f, 'grave', n.lower(), cutout=cut)

# trees: конвертированные Blender'ом (cutout — листва)
tmp = os.path.expandvars('%LOCALAPPDATA%') + '\\Temp\\convtest'
for f in sorted(glob.glob(tmp + '\\*.glb')):
    n = os.path.splitext(os.path.basename(f))[0]
    add(f, 'tree', n.lower(), cutout=True)

# cars: конвертированные
tmpc = os.path.expandvars('%LOCALAPPDATA%') + '\\Temp\\convcars'
for f in sorted(glob.glob(tmpc + '\\*.glb')):
    n = os.path.splitext(os.path.basename(f))[0]
    add(f, 'car', n.lower())

# street furniture: конвертированные
tmps = os.path.expandvars('%LOCALAPPDATA%') + '\\Temp\\convstreet'
for f in sorted(glob.glob(tmps + '\\*.glb')):
    n = os.path.splitext(os.path.basename(f))[0]
    add(f, 'street', n.lower())

out = os.path.join(ROOT, 'tools', 'packs_jobs.json')
json.dump(jobs, open(out, 'w', encoding='utf-8'), indent=1)
print('jobs:', len(jobs))
from collections import Counter
print(Counter(j['pack'] for j in jobs))
missing = [j['src'] for j in jobs if not os.path.exists(j['src'])]
print('missing srcs:', len(missing))
for m in missing[:5]:
    print(' ', m)
