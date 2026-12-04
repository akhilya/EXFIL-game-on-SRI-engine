"""Blender headless batch: FBX/OBJ -> GLB с embedded текстурами.
Использование: blender -b -P conv_batch.py -- <mode> <src_dir> <dst_dir>
mode trees: tree01.fbx + ../textures или рядом tree01.png (материал alpha-cutout)
mode cars:  каждый .obj с mtl-текстурами
mode plain: любой fbx/obj как есть
"""
import bpy, sys, os, glob, re

argv = sys.argv[sys.argv.index('--') + 1:]
mode, src, dst = argv[0], argv[1], argv[2]
os.makedirs(dst, exist_ok=True)

def reset():
    bpy.ops.wm.read_factory_settings(use_empty=True)

def find_tex(stem, srcdir):
    # текстура рядом с моделью, в ../textures, ../Textures, или в корне src
    cands = []
    for d in (srcdir, os.path.join(os.path.dirname(srcdir.rstrip('/')), 'textures'),
              os.path.join(srcdir, 'textures'), os.path.dirname(srcdir.rstrip('/'))):
        if os.path.isdir(d):
            for f in os.listdir(d):
                if f.lower().startswith(stem.lower()) and f.lower().endswith(('.png', '.jpg', '.tga')):
                    cands.append(os.path.join(d, f))
    return cands[0] if cands else None

def make_mat(name, texpath, cutout=True):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    bsdf = m.node_tree.nodes.get('Principled BSDF')
    if texpath:
        timg = m.node_tree.nodes.new('ShaderNodeTexImage')
        timg.image = bpy.data.images.load(texpath)
        m.node_tree.links.new(timg.outputs['Color'], bsdf.inputs['Base Color'])
        if cutout:
            m.node_tree.links.new(timg.outputs['Alpha'], bsdf.inputs['Alpha'])
            m.blend_method = 'CLIP'
            if hasattr(m, 'alpha_threshold'):
                m.alpha_threshold = 0.5
    bsdf.inputs['Roughness'].default_value = 0.9
    if 'Specular IOR Level' in bsdf.inputs:
        bsdf.inputs['Specular IOR Level'].default_value = 0.2
    return m

converted, failed = [], []
exts = ('*.fbx', '*.obj') if mode != 'fbxonly' else ('*.fbx',)
files = []
for e in exts:
    files += glob.glob(os.path.join(src, e)) + glob.glob(os.path.join(src, e.upper()))
files = sorted(set(files))
for f in files:
    stem = os.path.splitext(os.path.basename(f))[0]
    out = os.path.join(dst, stem + '.glb')
    try:
        reset()
        if f.lower().endswith('.fbx'):
            bpy.ops.import_scene.fbx(filepath=f)
        else:
            if hasattr(bpy.ops.wm, 'obj_import'):
                bpy.ops.wm.obj_import(filepath=f)
            else:
                bpy.ops.import_scene.obj(filepath=f)
        # материал с текстурой если не назначен или без картинки
        if mode == 'trees':
            tex = find_tex(stem, src)
            mat = make_mat(stem, tex, cutout=True) if tex else None
            for ob in bpy.data.objects:
                if ob.type == 'MESH' and mat:
                    ob.data.materials.clear()
                    ob.data.materials.append(mat)
        # запечь rotation/scale в вершины — иначе FBX-юниты (сантиметры) и 90°
        # остаются на нодах и POSITION-accessor врёт о реальных размерах.
        # сначала распарентить с сохранением мировой матрицы — трансформ может быть на empty
        meshes = [ob for ob in bpy.data.objects if ob.type == 'MESH']
        for ob in meshes:
            mw = ob.matrix_world.copy()
            ob.parent = None
            ob.matrix_world = mw
        bpy.ops.object.select_all(action='DESELECT')
        for ob in meshes:
            ob.select_set(True)
        if meshes:
            bpy.context.view_layer.objects.active = meshes[0]
            bpy.ops.object.transform_apply(location=False, rotation=True, scale=True)
        # экспорт: glb, текстуры встроенные (AUTO -> WEBP нет, JPEG нет: оставляем PNG)
        bpy.ops.export_scene.gltf(filepath=out, export_format='GLB',
                                  export_image_format='AUTO',
                                  export_apply=True,
                                  export_animations=False,
                                  export_skins=False,
                                  export_yup=True)
        converted.append(stem)
    except Exception as ex:
        failed.append((stem, str(ex)[:120]))

print('CONVERTED %d: %s' % (len(converted), ','.join(converted[:50])))
for s, e in failed:
    print('FAILED %s: %s' % (s, e))
