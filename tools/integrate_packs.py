# integrate_packs.py — интеграция itch-паков в контент EXFIL.
# GLB -> content/models/packs/<pack>/<model>.glb + meta
# embedded текстуры -> content/textures/packs/<texname>.png + meta
# material-instance на слот -> content/materials/packs/<model>_<slot>.material-instance.json + meta
# манифест tools/packs_manifest.json: model -> slots(порядок!), bounds, теги
import json, os, struct, sys, uuid, hashlib, shutil

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONTENT = os.path.join(ROOT, 'exfil', 'content')

def uid5(key):
    return str(uuid.uuid5(uuid.NAMESPACE_URL, 'exfilpack/' + key))

def write_meta(path, kind, fixed_id=None):
    meta_path = path + '.meta'
    data = {'id': fixed_id or uid5(os.path.basename(path)), 'kind': kind, 'version': 1}
    if kind == 'mesh':
        data['centerOnLoad'] = False
    with open(meta_path, 'w', encoding='utf-8') as fh:
        json.dump(data, fh, indent=1)
        fh.write('\n')
    return data['id']

def parse_glb(path):
    with open(path, 'rb') as fh:
        data = fh.read()
    if data[:4] != b'glTF':
        raise ValueError('not glb')
    ln = struct.unpack('<I', data[12:16])[0]
    js = json.loads(data[20:20 + ln])
    off = 20 + ln
    binbuf = b''
    if off < len(data):
        blen = struct.unpack('<I', data[off:off + 4])[0]
        binbuf = data[off + 8:off + 8 + blen]
    return js, binbuf

def img_bytes(js, binbuf, img):
    if 'bufferView' in img:
        bv = js['bufferViews'][img['bufferView']]
        s = bv.get('byteOffset', 0)
        return binbuf[s:s + bv['byteLength']], img.get('mimeType', 'image/png')
    return None, None

def mesh_bounds(js):
    mn = [1e9] * 3
    mx = [-1e9] * 3
    for mesh in js.get('meshes', []):
        for prim in mesh.get('primitives', []):
            ai = prim.get('attributes', {}).get('POSITION')
            if ai is None:
                continue
            acc = js['accessors'][ai]
            if 'min' in acc and 'max' in acc:
                for k in range(3):
                    mn[k] = min(mn[k], acc['min'][k])
                    mx[k] = max(mx[k], acc['max'][k])
    return mn, mx

BASE_OPAQUE = {'id': '37ed2583-96ec-4820-b86c-281450224e4d', 'path': 'engine/primitives/default.material.json'}

def base_cutout():
    meta = json.load(open(os.path.join(CONTENT, 'materials', 'postapoc.material.json.meta'), encoding='utf-8'))
    return {'id': meta['id'], 'path': 'game/materials/postapoc.material.json'}

def integrate(glb_path, pack, model_name, cutout=False, emissive_boost=1.0):
    """один GLB -> контент. возвращает запись манифеста."""
    js, binbuf = parse_glb(glb_path)
    dst_model = os.path.join(CONTENT, 'models', 'packs', pack, model_name + '.glb')
    os.makedirs(os.path.dirname(dst_model), exist_ok=True)
    if not os.path.exists(dst_model):
        shutil.copyfile(glb_path, dst_model)
    if not os.path.exists(dst_model + '.meta'):
        write_meta(dst_model, 'mesh')

    tex_entries = {}
    texdir = os.path.join(CONTENT, 'textures', 'packs')
    os.makedirs(texdir, exist_ok=True)
    for i, img in enumerate(js.get('images', [])):
        raw, mime = img_bytes(js, binbuf, img)
        if raw is None:
            continue
        h = hashlib.sha1(raw).hexdigest()[:12]
        ext = '.png' if 'png' in mime else '.jpg'
        tname = '%s_%s%s' % (pack, h, ext)
        tpath = os.path.join(texdir, tname)
        if not os.path.exists(tpath):
            with open(tpath, 'wb') as fh:
                fh.write(raw)
        tid = uid5('tex/' + tname)
        if not os.path.exists(tpath + '.meta'):
            write_meta(tpath, 'texture', fixed_id=tid)
        tex_entries[i] = {'id': tid, 'path': 'game/textures/packs/' + tname}

    matdir = os.path.join(CONTENT, 'materials', 'packs')
    os.makedirs(matdir, exist_ok=True)
    slots = []
    cutbase = base_cutout()
    for si, mat in enumerate(js.get('materials', [])):
        pbr = mat.get('pbrMetallicRoughness', {})
        params = {}
        bt = pbr.get('baseColorTexture')
        if bt is not None:
            img_i = js['textures'][bt['index']].get('source')
            if img_i in tex_entries:
                params['albedoTexture'] = tex_entries[img_i]
        et = mat.get('emissiveTexture')
        ef = mat.get('emissiveFactor')
        if et is not None:
            img_i = js['textures'][et['index']].get('source')
            if img_i in tex_entries:
                params['emissionTexture'] = tex_entries[img_i]
        if ef:
            params['emission'] = [min(1.0, c * emissive_boost) for c in ef]
        if 'roughnessFactor' in pbr:
            r = float(pbr['roughnessFactor'])
            if r <= 0.3:
                params['specularColor'] = [0.16, 0.16, 0.16]
                params['shininess'] = 96.0
            else:
                params['specularColor'] = [0.03, 0.03, 0.03]
                params['shininess'] = round(max(8.0, 256.0 * (1.0 - r)), 1)
        amode = mat.get('alphaMode', 'OPAQUE')
        use_cutout = cutout or amode in ('MASK', 'BLEND')
        mname = '%s_%s_%d' % (pack, model_name, si)
        instance = {'version': 2, 'material': cutbase if use_cutout else BASE_OPAQUE, 'parameters': params}
        mpath = os.path.join(matdir, mname + '.material-instance.json')
        if not os.path.exists(mpath):
            with open(mpath, 'w', encoding='utf-8') as fh:
                json.dump(instance, fh, indent=1)
                fh.write('\n')
        mid = uid5('mat/' + mname)
        if not os.path.exists(mpath + '.meta'):
            write_meta(mpath, 'materialInstance', fixed_id=mid)
        slots.append({'id': mid, 'path': 'game/materials/packs/%s.material-instance.json' % mname,
                      'cutout': use_cutout, 'name': mat.get('name', 'slot%d' % si)})

    mn, mx = mesh_bounds(js)
    return {'pack': pack, 'model': 'models/packs/%s/%s.glb' % (pack, model_name),
            'slots': slots, 'min': mn, 'max': mx}

def main():
    manifest_path = os.path.join(ROOT, 'tools', 'packs_manifest.json')
    manifest = {}
    if os.path.exists(manifest_path):
        manifest = json.load(open(manifest_path, encoding='utf-8'))
    jobs = json.load(open(os.path.join(ROOT, 'tools', 'packs_jobs.json'), encoding='utf-8'))
    for job in jobs:
        key = job['pack'] + '/' + job['name']
        try:
            rec = integrate(job['src'], job['pack'], job['name'],
                            cutout=job.get('cutout', False),
                            emissive_boost=job.get('emissive_boost', 1.0))
            manifest[key] = rec
            print('OK %s slots=%d' % (key, len(rec['slots'])))
        except Exception as ex:
            print('FAIL %s: %s' % (key, ex))
    json.dump(manifest, open(manifest_path, 'w', encoding='utf-8'), indent=1)
    print('manifest: %d models' % len(manifest))

if __name__ == '__main__':
    main()
