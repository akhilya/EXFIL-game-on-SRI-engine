#!/usr/bin/env python3
"""Convert .gltf+bin to self-contained engine-ready GLB.

- packs external buffers into GLB binary chunk
- bakes STEP animation tracks into LINEAR (epsilon-key method)
- usage: gltf_to_engine_glb.py input.gltf output.glb
"""
import json, struct, sys, copy

def load_gltf(path):
    gltf = json.load(open(path, encoding='utf-8'))
    # load external buffer
    import os
    base = os.path.dirname(path)
    bins = []
    for buf in gltf.get('buffers', []):
        uri = buf.get('uri')
        if uri is None:
            raise SystemExit('buffer without uri — already GLB? use a gltf input')
        if uri.startswith('data:'):
            import base64
            bins.append(base64.b64decode(uri.split(',', 1)[1]))
        else:
            bins.append(open(os.path.join(base, uri), 'rb').read())
    return gltf, bins

CTYPE_SIZE = {5120:1, 5121:1, 5122:2, 5123:2, 5125:4, 5126:4}
CTYPE_FMT = {5120:'b', 5121:'B', 5122:'h', 5123:'H', 5125:'I', 5126:'f'}
NCOMP = {'SCALAR':1,'VEC2':2,'VEC3':3,'VEC4':4,'MAT4':16}

def read_accessor(gltf, blob, idx):
    acc = gltf['accessors'][idx]
    view = gltf['bufferViews'][acc['bufferView']]
    off = view.get('byteOffset', 0) + acc.get('byteOffset', 0)
    n = NCOMP[acc['type']]
    fmt = '<' + CTYPE_FMT[acc['componentType']] * n
    size = struct.calcsize(fmt)
    stride = view.get('byteStride') or size
    out = []
    for i in range(acc['count']):
        out.append(struct.unpack_from(fmt, blob, off + i * stride))
    return out

def write_accessor(gltf, blob, views, values, ctype, atype, target=None):
    while len(blob) % 4: blob.append(0)
    off = len(blob)
    fmt = '<' + CTYPE_FMT[ctype] * NCOMP[atype]
    for v in values: blob.extend(struct.pack(fmt, *v))
    views.append({'buffer': 0, 'byteOffset': off, 'byteLength': len(blob) - off})
    gltf['accessors'].append({'bufferView': len(views) - 1, 'componentType': ctype,
                              'count': len(values), 'type': atype})
    return len(gltf['accessors']) - 1

def bake_step_tracks(gltf, binblob):
    """Rewrite every STEP sampler as LINEAR with epsilon keys. Returns count baked."""
    blob = bytearray(binblob)
    views = gltf['bufferViews']  # reuse existing views for reads; new writes append
    baked = 0
    for anim in gltf.get('animations', []):
        for si, samp in enumerate(anim['samplers']):
            if samp.get('interpolation', 'LINEAR') != 'STEP':
                continue
            times = [t[0] for t in read_accessor(gltf, binblob, samp['input'])]
            vals = read_accessor(gltf, binblob, samp['output'])
            acc_out = gltf['accessors'][samp['output']]
            eps = 0.001
            nt, nv = [], []
            for i, (t, v) in enumerate(zip(times, vals)):
                nt.append(t); nv.append(v)
                if i + 1 < len(times):
                    te = times[i + 1] - eps
                    if te > t + 1e-6:
                        nt.append(te); nv.append(v)
            inp_acc = gltf['accessors'][samp['input']]
            # write new accessors
            time_vals = [(x,) for x in nt]
            new_in = write_accessor(gltf, blob, views, time_vals, 5126, 'SCALAR')
            amin = gltf['accessors'][new_in]
            amin['min'] = [min(nt)]; amin['max'] = [max(nt)]
            new_out = write_accessor(gltf, blob, views, nv, acc_out['componentType'], acc_out['type'])
            samp['input'] = new_in
            samp['output'] = new_out
            samp['interpolation'] = 'LINEAR'
            baked += 1
    # repack buffer: original views still point into original offsets — blob grew by appending
    gltf['buffers'] = [{'byteLength': len(blob)}]
    return baked, bytes(blob)

def write_glb(gltf, blob, outpath):
    js = json.dumps(gltf, separators=(',', ':')).encode()
    while len(js) % 4: js += b' '
    bb = bytearray(blob)
    while len(bb) % 4: bb.append(0)
    total = 12 + 8 + len(js) + 8 + len(bb)
    with open(outpath, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, total))
        f.write(struct.pack('<II', len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack('<II', len(bb), 0x004E4942)); f.write(bytes(bb))

def main():
    gltf, bins = load_gltf(sys.argv[1])
    if len(bins) != 1:
        raise SystemExit(f'expected exactly 1 buffer, got {len(bins)}')
    baked, blob = bake_step_tracks(gltf, bins[0])
    write_glb(gltf, blob, sys.argv[2])
    print(f'baked {baked} STEP samplers -> LINEAR; wrote {sys.argv[2]}')

if __name__ == '__main__':
    main()
