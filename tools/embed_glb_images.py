#!/usr/bin/env python3
"""Embed URI-referenced images of a gltf into the GLB binary chunk.
Images are downscaled placeholders — engine materials come from material instances,
the importer only requires self-containment. Usage: embed_glb_images.py in.gltf in.bin out.glb [texdir]"""
import json, struct, sys, os, io
from PIL import Image

def main():
    gltf_path, bin_path, out_path = sys.argv[1], sys.argv[2], sys.argv[3]
    texdir = sys.argv[4] if len(sys.argv) > 4 else os.path.dirname(gltf_path)
    g = json.load(open(gltf_path, encoding='utf-8'))
    blob = bytearray(open(bin_path, 'rb').read())
    views = g['bufferViews']
    for img in g.get('images', []):
        uri = img.get('uri')
        if not uri:
            continue
        path = os.path.join(texdir, uri)
        if not os.path.exists(path):
            # textures may live in a parallel folder, try basename lookup
            alt = os.path.join(texdir, os.path.basename(uri))
            if os.path.exists(alt):
                path = alt
            else:
                # last resort: probe a 'textures' sibling of texdir and ak_tex
                for probe in ('ak_tex', 'textures', '.'):
                    cand = os.path.join(probe, os.path.basename(uri))
                    if os.path.exists(cand):
                        path = cand
                        break
        im = Image.open(path).convert('RGB')
        im.thumbnail((256, 256), Image.LANCZOS)
        buf = io.BytesIO()
        im.save(buf, format='PNG')
        data = buf.getvalue()
        while len(blob) % 4:
            blob.append(0)
        off = len(blob)
        blob.extend(data)
        views.append({'buffer': 0, 'byteOffset': off, 'byteLength': len(data)})
        img.pop('uri', None)
        img['bufferView'] = len(views) - 1
        img['mimeType'] = 'image/png'
    g['buffers'] = [{'byteLength': len(blob)}]
    js = json.dumps(g, separators=(',', ':')).encode()
    while len(js) % 4:
        js += b' '
    while len(blob) % 4:
        blob.append(0)
    total = 12 + 8 + len(js) + 8 + len(blob)
    with open(out_path, 'wb') as f:
        f.write(struct.pack('<III', 0x46546C67, 2, total))
        f.write(struct.pack('<II', len(js), 0x4E4F534A)); f.write(js)
        f.write(struct.pack('<II', len(blob), 0x004E4942)); f.write(bytes(blob))
    print('embedded images, wrote', out_path, len(blob) // 1024, 'KB bin')

if __name__ == '__main__':
    main()
