import bpy, sys
argv = sys.argv[sys.argv.index('--') + 1:]
for path in argv:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    if path.lower().endswith('.fbx'):
        bpy.ops.import_scene.fbx(filepath=path)
    else:
        bpy.ops.wm.obj_import(filepath=path)
    print('PROBE', path.split('/')[-1])
    for ob in bpy.data.objects:
        if ob.type == 'MESH':
            bb = [ob.matrix_world @ __import__('mathutils').Vector(c) for c in ob.bound_box]
            xs = [v.x for v in bb]; ys = [v.y for v in bb]; zs = [v.z for v in bb]
            print('  mesh=%s dim=(%.2f %.2f %.2f) zmin=%.2f zmax=%.2f scale=%.3f rot=(%.1f %.1f %.1f)' % (
                ob.name, max(xs)-min(xs), max(ys)-min(ys), max(zs)-min(zs),
                min(zs), max(zs), ob.scale.x,
                ob.rotation_euler.x*57.3, ob.rotation_euler.y*57.3, ob.rotation_euler.z*57.3))
