# genmap.py — параметрический генератор карт EXFIL.
# Читает .meta каталог для uuid ассетов, меряет габариты GLTF для коллайдеров,
# собирает scene.json по авторскому лейауту. Использование: python tools/genmap.py zastava|zavod
import json, os, math, struct, sys, uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CONTENT = os.path.join(ROOT, 'exfil', 'content')

_engine_ids = {}
def engine_uuid(path):
    if not _engine_ids:
        pg = json.load(open(os.path.join(CONTENT, 'scenes', 'playground.scene.json'), encoding='utf-8'))
        for e in pg['entities']:
            for comp in e.get('components', {}).values():
                if isinstance(comp, dict):
                    for v in comp.values():
                        if isinstance(v, dict) and 'path' in v and str(v['path']).startswith('engine/'):
                            _engine_ids[v['path']] = v['id']
    return _engine_ids[path]

def load_meta_id(path):
    if path.startswith('engine/'):
        return engine_uuid(path)
    meta = os.path.join(CONTENT, path + '.meta')
    with open(meta, encoding='utf-8') as f:
        return json.load(f)['id']

_bounds_cache = {}
def gltf_bounds(path):
    if path in _bounds_cache:
        return _bounds_cache[path]
    if path.endswith('.obj'):
        mins, maxs = [1e9]*3, [-1e9]*3
        with open(os.path.join(CONTENT, path), encoding='utf-8') as f:
            for line in f:
                if line.startswith('v '):
                    parts = line.split()
                    for k in range(3):
                        v = float(parts[1 + k])
                        mins[k] = min(mins[k], v); maxs[k] = max(maxs[k], v)
        _bounds_cache[path] = (mins, maxs)
        return mins, maxs
    with open(os.path.join(CONTENT, path), encoding='utf-8') as f:
        g = json.load(f)
    accs = g.get('accessors', [])
    mins, maxs = [1e9]*3, [-1e9]*3
    for m in g.get('meshes', []):
        for p in m.get('primitives', []):
            a = accs[p['attributes']['POSITION']]
            for i in range(3):
                mins[i] = min(mins[i], a['min'][i]); maxs[i] = max(maxs[i], a['max'][i])
    _bounds_cache[path] = (mins, maxs)
    return mins, maxs

def ref(path):
    return {"id": load_meta_id(path), "path": 'game/' + path if not path.startswith('engine/') else path}


# === itch-паки: манифест integrate_packs (меши models/packs/, материалы materials/packs/) ===
def load_packs_manifest():
    p = os.path.join(os.path.dirname(os.path.abspath(__file__)), 'packs_manifest.json')
    if os.path.exists(p):
        return json.load(open(p, encoding='utf-8'))
    return {}

PACKS = load_packs_manifest()

def pack_ref_game(gamepath):
    """ref по готовому game/-пути (материалы манифеста хранятся с префиксом)."""
    rel = gamepath[len('game/'):] if gamepath.startswith('game/') else gamepath
    return ref(rel)

def pack_mesh_ref(rec):
    """MeshRenderer-описание: один материал или slotMaterials по порядку слотов gltf.
    ключ materialInstance обязателен всегда (лоадер падает иначе) — null при мультислоте."""
    out = {'mesh': pack_ref_game(rec['model']) if rec['model'].startswith('game/') else ref(rec['model']),
           'materialInstance': None}
    if len(rec['slots']) == 1:
        out['materialInstance'] = pack_ref_game(rec['slots'][0]['path'])
    else:
        out['slotMaterials'] = [pack_ref_game(s['path']) for s in rec['slots']]
    return out

# Реальные габариты стен зданий (без козырьков крыш/крылец), чтобы не было невидимых стен перед дверьми
BUILDING_BODY_SIZE = {
    'models/postapoc/house.obj': (7.0, 3.0, 6.0),
    'models/postapoc/house_ruin.obj': (7.0, 2.9, 6.0),
    'models/postapoc/bldg_panel3.obj': (12.0, 9.0, 8.0),
    'models/postapoc/bldg_panel5.obj': (18.0, 15.0, 10.0),
    'models/postapoc/warehouse.obj': (16.0, 6.5, 10.0),
}

DOOR_ANCHORS = {
    'models/postapoc/house.obj': (1.0, 3.0),
    'models/postapoc/bldg_panel3.obj': (-0.05, 4.0),
    'models/postapoc/bldg_panel5.obj': (-0.2, 5.0),
    'models/postapoc/warehouse.obj': (0.0, 5.0),
}

def kit_half_xz(kitpath, scale=1.0):
    if kitpath in BUILDING_BODY_SIZE:
        bw, _, bd = BUILDING_BODY_SIZE[kitpath]
        return bw * 0.5 * scale, bd * 0.5 * scale
    mins, maxs = gltf_bounds(kitpath)
    return (maxs[0] - mins[0]) * 0.5 * scale, (maxs[2] - mins[2]) * 0.5 * scale

def pack_half_xz(key, scale=1.0):
    rec = PACKS[key]
    mn, mx = rec['min'], rec['max']
    return (mx[0] - mn[0]) * 0.5 * scale, (mx[2] - mn[2]) * 0.5 * scale

class Occupancy:
    """2D OBB-реестр занятых зон (SAT) — предотвращает машины в домах, перекрытия пропов и заблокированные двери."""
    def __init__(self):
        self.items = []

    @staticmethod
    def _axes(rotdeg):
        r = math.radians(rotdeg)
        c, s = math.cos(r), math.sin(r)
        return (c, -s), (s, c)

    def add_obb(self, cx, cz, hx, hz, rotdeg, tag, name=''):
        ax0, ax1 = self._axes(rotdeg)
        self.items.append((cx, cz, max(0.05, hx), max(0.05, hz), ax0, ax1, tag, name))

    def overlaps(self, cx, cz, hx, hz, rotdeg, tags=None, pad=0.0):
        bx0, bx1 = self._axes(rotdeg)
        bhx, bhz = hx + pad, hz + pad
        for ix, iz, ihx, ihz, ax0, ax1, itag, iname in self.items:
            if tags is not None and itag not in tags:
                continue
            dx, dz = cx - ix, cz - iz
            # Быстрая отсечка по окружностям
            rmax = bhx + bhz + ihx + ihz
            if dx * dx + dz * dz > rmax * rmax:
                continue
            sep = False
            for ux, uz in (ax0, ax1, bx0, bx1):
                dist = abs(dx * ux + dz * uz)
                ra = ihx * abs(ax0[0] * ux + ax0[1] * uz) + ihz * abs(ax1[0] * ux + ax1[1] * uz)
                rb = bhx * abs(bx0[0] * ux + bx0[1] * uz) + bhz * abs(bx1[0] * ux + bx1[1] * uz)
                if dist >= ra + rb:
                    sep = True
                    break
            if not sep:
                return True, iname
        return False, None

_trunk_cache = {}
def pack_trunk_bounds(key):
    """Измеряет реальный центр и радиус ствола у основания GLB-дерева, чтобы пули не проходили сквозь толстые стволы."""
    if key in _trunk_cache:
        return _trunk_cache[key]
    rec = PACKS[key]
    mn, mx = rec['min'], rec['max']
    cx_box, cz_box = (mn[0] + mx[0]) * 0.5, (mn[2] + mx[2]) * 0.5
    glb = os.path.join(CONTENT, rec['model'])
    tx, tz = [], []
    try:
        data = open(glb, 'rb').read()
        jlen = struct.unpack('<I', data[12:16])[0]
        g = json.loads(data[20:20 + jlen].decode('utf-8'))
        boff = 20 + jlen + 8
        for m in g.get('meshes', []):
            for pr in m.get('primitives', []):
                acc = g['accessors'][pr['attributes']['POSITION']]
                bv = g['bufferViews'][acc['bufferView']]
                stride = bv.get('byteStride', 12)
                start = boff + bv.get('byteOffset', 0) + acc.get('byteOffset', 0)
                for idx in range(acc['count']):
                    x, y, z = struct.unpack_from('<fff', data, start + idx * stride)
                    if y <= 0.25:
                        tx.append(x); tz.append(z)
    except Exception:
        pass
    if tx:
        tcx = (min(tx) + max(tx)) * 0.5
        tcz = (min(tz) + max(tz)) * 0.5
        r_base = max(math.hypot(x - tcx, z - tcz) for x, z in zip(tx, tz))
    else:
        tcx, tcz, r_base = cx_box, cz_box, 0.40
    half_r = max(0.28, r_base * 0.82)
    res = (tcx, tcz, half_r)
    _trunk_cache[key] = res
    return res

def pack_entity(name, key, pos, rotdeg=0.0, scale=1.0, collider='box', collider_scale=(1.0, 1.0, 1.0), yscale=None, seat_bottom=True):
    """сущность из itch-пака по ключу манифеста. collider: box|trunk|none.
    trunk — коллайдер ствола по реальному радиусу основания: крона не блокирует движение, но ствол останавливает пули.
    seat_bottom=True компенсирует min_y меша, чтобы объекты не парили в воздухе."""
    rec = PACKS[key]
    sy = scale if yscale is None else yscale
    mn, mx = rec['min'], rec['max']
    if seat_bottom:
        pos = (pos[0], pos[1] - mn[1] * sy, pos[2])
    comps = {'MeshRenderer': pack_mesh_ref(rec)}
    if collider != 'none':
        if collider == 'trunk':
            tcx, tcz, tr = pack_trunk_bounds(key)
            he = [tr * scale, (mx[1] - mn[1]) / 2 * sy, tr * scale]
            ctr = [tcx * scale, (mx[1] + mn[1]) / 2 * sy, tcz * scale]
        else:
            he = [(mx[i] - mn[i]) / 2 * (sy if i == 1 else scale) * collider_scale[i] for i in range(3)]
            ctr = [(mx[i] + mn[i]) / 2 * (sy if i == 1 else scale) for i in range(3)]
        comps['Collider'] = box_collider(max(0.05, he[0]), max(0.05, he[1]), max(0.05, he[2]), ctr)
        comps['RigidBody'] = static_rb()
        comps['NavigationSource'] = {'useCollider': True}
    return ent(name, comps, pos, rotdeg, (scale, sy, scale))

def quat_y(deg):
    r = math.radians(deg) / 2
    return [0.0, round(math.sin(r), 6), 0.0, round(math.cos(r), 6)]

def quat_from_to(dx, dy, dz):
    # shortest-arc кватернион: поворачивает локальный +Z (Vector3::Forward спота) в направление d.
    # конус спота круглый — крен вокруг оси луча неважен, shortest-arc идеален.
    # алгебра самосогласована: тот же cross-product, что и в повороте кватернионом движка.
    n = math.sqrt(dx*dx + dy*dy + dz*dz)
    dx, dy, dz = dx/n, dy/n, dz/n
    # cross((0,0,1), d) = (-dy, dx, 0); w = 1 + dot((0,0,1), d) = 1 + dz
    cx, cy, cz, w = -dy, dx, 0.0, 1.0 + dz
    m = math.sqrt(cx*cx + cy*cy + cz*cz + w*w)
    return [round(cx/m, 6), round(cy/m, 6), round(cz/m, 6), round(w/m, 6)]

def ent(name, comps, pos=(0,0,0), rotdeg=0, scale=(1,1,1), rotq=None):
    comps['Transform'] = {
        'position': list(pos),
        'rotation': rotq if rotq is not None else quat_y(rotdeg),
        'scale': list(scale),
    }
    return {'components': comps, 'id': str(uuid.uuid4()), 'name': name, 'parent': None, 'tags': []}

def group_entity(name, parent=None):
    return {
        'components': {'Transform': {'position': [0, 0, 0], 'rotation': [0, 0, 0, 1], 'scale': [1, 1, 1]}},
        'id': str(uuid.uuid4()),
        'name': name,
        'parent': parent,
        'tags': [],
    }

def attach_parent(item, parent_id):
    if isinstance(item, list):
        for e in item:
            if e.get('parent') is None:
                e['parent'] = parent_id
        return item
    if item.get('parent') is None:
        item['parent'] = parent_id
    return item

CUBE = 'engine/primitives/cube/model.obj'
DEFMAT = 'engine/primitives/default.material-instance.json'
LOOT_SCRIPT = 'scripts/world/loot_container.lua'
AI_SCRIPT = 'scripts/ai/soldier_ai.lua'
PLAYER_SCRIPT = 'scripts/player/player_controller.lua'
SETUP_SCRIPT = 'scripts/world/raid_setup.lua'
SOLDIER_MESH = 'models/Soldier/model.glb'

def box_collider(hx, hy, hz, center=(0,0,0)):
    return {'center': list(center), 'halfExtents': [hx, hy, hz], 'isTrigger': False, 'shape': 'Box', 'showDebug': False}

def static_rb():
    return {'friction': 0.5, 'mass': 1.0, 'motionType': 'Static', 'restitution': 0.0}

def mesh_ref(path, mat=None):
    if mat:
        return {'materialInstance': ref('materials/%s.material-instance.json' % mat), 'mesh': ref(path)}
    if 'postapoc/' in path:
        return {'materialInstance': ref('materials/postapoc.material-instance.json'), 'mesh': ref(path)}
    return {'materialInstance': None if 'kits/' in path else ref(DEFMAT), 'mesh': ref(path)}

def cube_entity(name, pos, scale, rotdeg=0, mat=None):
    # куб-примитив: половинные размеры 0.5 масштабируются трансформом
    return ent(name, {
        'Collider': box_collider(0.5, 0.5, 0.5),
        'MeshRenderer': mesh_ref(CUBE, mat),
        'NavigationSource': {'useCollider': True},
        'RigidBody': static_rb(),
    }, pos, rotdeg, scale)

def kit_entity(name, kitpath, pos, rotdeg=0, scale=1.0, collider_scale=(1.0, 1.0, 1.0), seat_bottom=True):
    # kit-меш с коллайдером по реальным границам. Для зданий используем BUILDING_BODY_SIZE,
    # чтобы козырьки не создавали невидимую стену перед дверью.
    mins, maxs = gltf_bounds(kitpath)
    if kitpath in BUILDING_BODY_SIZE:
        bw, bh, bd = BUILDING_BODY_SIZE[kitpath]
        he = [bw * 0.5 * collider_scale[0] * scale, bh * 0.5 * collider_scale[1] * scale, bd * 0.5 * collider_scale[2] * scale]
        ctr = [0.0, bh * 0.5 * scale, 0.0]
    else:
        he = [(maxs[i]-mins[i])/2 * collider_scale[i] * scale for i in range(3)]
        ctr = [(maxs[i]+mins[i])/2 * scale for i in range(3)]
        if seat_bottom:
            pos = (pos[0], pos[1] - mins[1] * scale, pos[2])
    return ent(name, {
        'Collider': box_collider(he[0], he[1], he[2], ctr),
        'MeshRenderer': mesh_ref(kitpath),
        'NavigationSource': {'useCollider': True},
        'RigidBody': static_rb(),
    }, pos, rotdeg, (scale, scale, scale))

def loot_container(name, ctype, dname, pos, rotdeg=0):
    return ent(name, {
        'ParticleEmitter': {
            'appearance': 0, 'maxAlive': 24, 'seed': hash(name) % 1000,
            'rate': 5.0, 'lifetime': 1.1, 'speed': 0.25, 'radius': 0.3, 'spread': 0.4,
            'tint': [1.0, 1.0, 1.0],
            'effect': ref('particles/sparkle.particle-effect.json'),
            'overrideEmission': False,
        },
        'Collider': box_collider(0.55, 0.50, 0.45, (0, 0.45, 0)),
        'MeshRenderer': mesh_ref('kits/spacebase/cargo_A/model.gltf'),
        'NavigationSource': {'useCollider': True},
        'RigidBody': static_rb(),
        'Script': {'enabled': True, 'properties': {'containerType': ctype, 'displayName': dname},
                   'script': ref(LOOT_SCRIPT)},
    }, pos, rotdeg)

def anim_warmup():
    return ent('AnimWarmup', {
        'Script': {'enabled': True, 'properties': {}, 'script': ref('scripts/ai/anim_warmup.lua')},
        'Animator': {'clip': ref('models/Soldier/death01.animation.json'), 'loop': False, 'playOnStart': False,
                     'skeleton': ref('models/Soldier/model.skeleton.json'), 'speed': 1.0},
    }, (0, -80, 0), 0)

def soldier(name, pos, rotdeg=0, archetype='scav', patrol=5, difficulty=1):
    # archetype/difficulty читаются soldier_ai из shared/enemies.lua.
    # Штурмовик чуть крупнее; коллайдер масштабируем явно — движок не умножает его на Transform scale.
    scales = {'scav': 1.0, 'raider': 1.0, 'storm': 1.08, 'marksman': 0.98}
    sc = scales.get(archetype, 1.0)
    return ent(name, {
        'Collider': {'center': [0.0, 0.9 * sc, 0.0], 'halfHeight': 0.55 * sc, 'isTrigger': False, 'radius': 0.35 * sc, 'shape': 'Capsule', 'showDebug': False},
        'RigidBody': {'friction': 0.5, 'mass': 80.0 * sc, 'motionType': 'Kinematic', 'restitution': 0.0},
        'Script': {'enabled': True, 'properties': {'archetype': archetype, 'difficulty': difficulty, 'patrolRadius': patrol},
                   'script': ref(AI_SCRIPT)},
        'SkinnedMeshRenderer': {'materialInstance': ref('materials/soldier_%s.material-instance.json' % archetype), 'mesh': ref('models/Soldier/model.skinned-mesh.json')},
        'Animator': {'clip': ref('models/Soldier/idle_loop.animation.json'), 'loop': True, 'playOnStart': True,
                     'skeleton': ref('models/Soldier/model.skeleton.json'), 'speed': 1.0},
    }, pos, rotdeg, (sc, sc, sc))

def player(pos, yawdeg=0):
    e = ent('Player', {
        'Collider': {'center': [0.0, 0.0, 0.0], 'halfHeight': 0.55, 'isTrigger': False, 'radius': 0.35, 'shape': 'Capsule', 'showDebug': False},
        'RigidBody': {'friction': 0.5, 'mass': 80.0, 'motionType': 'Kinematic', 'restitution': 0.0},
        'Script': {'enabled': True, 'properties': {'startYawDeg': yawdeg}, 'script': ref(PLAYER_SCRIPT)},
    }, pos)
    # глаз-камера — дочерняя в playground; упрощённо: камера в самом Player не нужна, player_controller спавнит? проверено: в playground Eye отдельная сущность
    return e

def point_light(name, pos, color, intensity, rng):
    return ent(name, {'PointLight': {'color': color, 'intensity': intensity, 'range': rng}}, pos)

def particle_emitter(name, effectname, pos, seed=1):
    # эмиссионные поля обязательны валидатором, но при assigned effect играет роль только seed/tint
    return ent(name, {
        'ParticleEmitter': {
            'appearance': 0, 'maxAlive': 64, 'seed': seed,
            'rate': 1.0, 'lifetime': 2.0, 'speed': 0.5, 'radius': 0.5, 'spread': 0.5,
            'tint': [1.0, 1.0, 1.0],
            'effect': ref('particles/' + effectname + '.particle-effect.json'),
            'overrideEmission': False,
        },
    }, pos)

def spawn_bunker(bx, bz, rotdeg, height_at, occ):
    """Бетонный бункер входа и возврата с зелёным маяком, прожектором и сигнальным дымом."""
    ents = []
    by = height_at(bx, bz)
    th = math.radians(rotdeg)
    ct, st = math.cos(th), math.sin(th)
    def wpos(lx, ly, lz):
        return (bx + lx * ct + lz * st, by + ly, bz - lx * st + lz * ct)

    # Основной корпус бункера, козырёк-крыша, боковые крылья и стальная дверь
    ents.append(cube_entity('BunkerBody', wpos(0.0, 1.6, 0.0), (6.6, 3.2, 5.4), rotdeg, 'concrete'))
    ents.append(cube_entity('BunkerRoof', wpos(0.0, 3.42, 0.2), (7.2, 0.45, 6.0), rotdeg, 'stone'))
    ents.append(cube_entity('BunkerTrim', wpos(0.0, 3.70, 0.2), (7.3, 0.14, 6.1), rotdeg, 'metal'))
    ents.append(cube_entity('BunkerWingL', wpos(-2.9, 1.2, 3.2), (1.0, 2.4, 1.6), rotdeg, 'concrete'))
    ents.append(cube_entity('BunkerWingR', wpos( 2.9, 1.2, 3.2), (1.0, 2.4, 1.6), rotdeg, 'concrete'))
    ents.append(kit_entity('BunkerDoor', 'models/postapoc/doorpanel.obj', wpos(0.0, 0.0, 2.75), rotdeg, 1.35))
    ents.append(kit_entity('BunkerSandL', 'models/postapoc/sandbags.obj', wpos(-2.8, 0.0, 4.6), rotdeg + 20, 1.0))
    ents.append(kit_entity('BunkerSandR', 'models/postapoc/sandbags.obj', wpos( 2.8, 0.0, 4.6), rotdeg - 20, 1.0))

    # Мачта-маяк и зелёный свет над входом
    ents.append(kit_entity('BunkerMast', 'models/postapoc/powerpole.obj', wpos(2.2, 3.4, -1.2), rotdeg, 0.85))
    beacon_pillar = ent('BunkerBeaconPillar', {'MeshRenderer': mesh_ref(CUBE, 'metal')}, wpos(0.0, 5.6, 1.8), rotdeg, (0.36, 4.0, 0.36))
    ents.append(beacon_pillar)
    pl = point_light('BunkerLight', wpos(0.0, 4.4, 3.6), [0.18, 1.0, 0.38], 5.0, 24.0)
    pl['components']['Script'] = {
        'enabled': True,
        'properties': {'mode': 'pulse', 'speed': 1.8, 'depth': 0.35, 'phase': 0.0},
        'script': {'id': '5c927d8e-f415-4d16-b715-69840bf9a665', 'path': 'game/scripts/env/lightanim.lua'},
    }
    ents.append(pl)
    lampy = by + 4.8
    lpos = wpos(0.0, 4.8, 4.6)
    tpos = wpos(0.0, 0.6, 2.9)
    dirv = (tpos[0] - lpos[0], tpos[1] - lpos[1], tpos[2] - lpos[2])
    q = quat_from_to(-dirv[0], -dirv[1], -dirv[2])
    ents.append(ent('BunkerSpot', {
        'SpotLight': {'color': [0.22, 1.0, 0.42], 'intensity': 9.5, 'range': 24.0, 'innerHalfAngle': 0.34, 'outerHalfAngle': 0.54},
    }, lpos, 0, (1, 1, 1), rotq=q))

    occ.add_obb(bx, bz, 3.9, 3.4, rotdeg, 'building', 'SpawnBunker')
    ap = wpos(0.0, 0.0, 4.6)
    occ.add_obb(ap[0], ap[2], 2.5, 2.4, rotdeg, 'door_apron', 'SpawnBunkerApron')
    return ents


def extract_marker(name, x, z, height_at=lambda x, z: 0.0):
    # визуальный маркер выхода: зелёный столб света — куб-маяк + зелёный point light
    ents = []
    zy0 = height_at(x, z)
    pillar = ent(name + '_Pillar', {
        'MeshRenderer': mesh_ref(CUBE),
    }, (x, zy0 + 2.5, z), 0, (0.35, 5.0, 0.35))
    ents.append(pillar)
    light = point_light(name + '_Light', (x, zy0 + 3.0, z), [0.2, 1.0, 0.35], 3.5, 12.0)
    light['components']['Script'] = {
        'enabled': True,
        'properties': {'mode': 'pulse', 'speed': 1.9, 'depth': 0.32, 'phase': (x * 0.37 + z * 0.91) % 6.28},
        'script': {'id': '5c927d8e-f415-4d16-b715-69840bf9a665', 'path': 'game/scripts/env/lightanim.lua'},
    }
    ents.append(light)

    # прожектор эвакуации: самодельный прожектор на опоре ЛЭП — холодный конус света над зоной.
    # мачта со стороны центра карты: конус смотрит наружу-вниз, читается из глубины карты как маяк.
    dl = max(1e-4, (x*x + z*z) ** 0.5)
    ix, iz = -x / dl, -z / dl          # направление к центру карты
    mx, mz = x + ix * 5.0, z + iz * 5.0  # мачта в 5м от зоны внутрь карты
    my = height_at(mx, mz)
    ents.append(kit_entity(name + '_Mast', 'models/postapoc/powerpole.obj', (mx, my, mz), math.degrees(math.atan2(-ix, -iz)), 1.0))
    # спот на вершине (7м) целится в центр зоны — shortest-arc кватернион.
    # ВАЖНО: SpotLight в движке светит вдоль локальной -Z (Vector3::Forward в SimpleMath = (0,0,-1),
    # XNA-конвенция) — значит +Z надо повернуть АНТИпараллельно цели: кватернион от -d.
    lampy = my + 6.8
    zy = height_at(x, z)
    dirv = (x - mx, zy + 0.4 - lampy, z - mz)
    q = quat_from_to(-dirv[0], -dirv[1], -dirv[2])
    spot = ent(name + '_Spot', {
        'SpotLight': {'color': [0.72, 0.85, 1.05], 'intensity': 7.5, 'range': 20.0,
                      'innerHalfAngle': 0.30, 'outerHalfAngle': 0.47},
    }, (mx, lampy, mz), 0, (1, 1, 1), rotq=q)
    ents.append(spot)
    # слабое локальное свечение самой фары — конус в деферреде не рисует источник
    ents.append(point_light(name + '_SpotGlow', (mx, lampy - 0.15, mz), [0.72, 0.85, 1.05], 1.1, 4.0))
    return ents

# === рельеф: высотное поле с детерминированным шумом, маскировка под дороги и здания ===
def _vnoise(x, z, seed=0):
    # value noise через решётку хешей с билинейной интерполяцией — гладкие холмы
    xi, zi = math.floor(x), math.floor(z)
    xf, zf = x - xi, z - zi
    def h(ix, iz):
        v = math.sin(ix * 127.1 + iz * 311.7 + seed * 74.7) * 43758.5453
        return v - math.floor(v)
    def sm(t):
        return t * t * (3 - 2 * t)
    a = h(xi, zi); b = h(xi + 1, zi); c = h(xi, zi + 1); d = h(xi + 1, zi + 1)
    u, w = sm(xf), sm(zf)
    return (a * (1 - u) + b * u) * (1 - w) + (c * (1 - u) + d * u) * w

def make_height_fn(layout, half):
    """возвращает fn(x, z) -> высота рельефа. Плоские площадки под дорогами, зданиями, спавном и выходами."""
    roads = layout.get('roads', [])
    buildings = layout.get('buildings', [])
    GRASSU, GRASSD = (6, 3), (7, 3)
    hills = layout.get('hills', [])
    # радиусы маски зданий по их реальным полуразмерам + запас на крыльцо/дверь
    bmask = []
    for kit, bx, bz, rot, bsc in buildings:
        try:
            hx, hz = kit_half_xz(kit, bsc)
            rad = max(hx, hz) + 3.5
        except Exception:
            rad = 8.0
        bmask.append((bx, bz, rad))
    ps = layout.get('player_spawn', (0, 0.9, 0))
    bmask.append((ps[0], ps[2], 5.5))
    sb = layout.get('spawn_bunker')
    if sb:
        bmask.append((sb[0], sb[1], 11.0))
    for ex in layout.get('extracts', []):
        bmask.append((ex[0], ex[1], 4.5))
    def road_dist(x, z):
        best = 1e9
        for (x1, z1), (x2, z2) in roads:
            dx, dz = x2 - x1, z2 - z1
            ln2 = dx * dx + dz * dz
            if ln2 < 1e-6: continue
            t = max(0, min(1, ((x - x1) * dx + (z - z1) * dz) / ln2))
            px, pz = x1 + dx * t, z1 + dz * t
            best = min(best, math.hypot(x - px, z - pz))
        return best
    def mask_at(x, z):
        m = 1.0
        # дороги: плоско до 3.6м от оси, плавный переход 4.5м
        rd = road_dist(x, z)
        m *= max(0.0, min(1.0, (rd - 3.6) / 4.5))
        # здания/спавн/экстракты: плоско в радиусе, спад 5м
        for bx, bz, rad in bmask:
            bd = math.hypot(x - bx, z - bz)
            m *= max(0.0, min(1.0, (bd - rad) / 5.0))
        return m
    def height_at(x, z):
        m = mask_at(x, z)
        if m <= 0.001:
            return 0.0
        # мягкий холмистый луг + мелкая органика
        rolling = (_vnoise(x * 0.032, z * 0.032) - 0.5) * 1.4 + (_vnoise(x * 0.08, z * 0.08, seed=7) - 0.5) * 0.4
        # авторские холмы (крупные гряды и высоты)
        hills_h = 0.0
        for hx, hz, hrad, hpeak in hills:
            hd = math.hypot(x - hx, z - hz)
            if hd < hrad:
                hills_h += hpeak * 0.5 * (1.0 + math.cos(math.pi * hd / hrad))
        # краевой рельеф: естественный подъём по всему периметру и за границами карты
        d = 0.65 * max(abs(x), abs(z)) + 0.35 * math.hypot(x, z)
        edge = 0.0
        margin = layout.get('terrain_margin', 60.0)
        t = (d - half * 0.62) / (half * 0.38 + margin * 0.75)
        if t > 0:
            t = min(1.0, t)
            edge = t * t * (4.0 + margin * 0.16) * (0.65 + 0.35 * _vnoise(x * 0.02 + 9, z * 0.02))
        return (rolling + hills_h + edge) * m

    def ground_y(x, z, footprint=0.0):
        # посадка объекта на рельеф: минимум по центру и углам футпринта минус микропросадка.
        # одноточечный сэмплинг на склоне давал парящие/зарытые края — объекты "влетали в воздух"
        r = footprint * 0.5
        ys = [height_at(x, z)]
        if r > 0.01:
            for dx, dz in ((r, 0), (-r, 0), (0, r), (0, -r)):
                ys.append(height_at(x + dx, z + dz))
        return min(ys) - 0.04
    return height_at, ground_y

def make_terrain_mesh_y(size, cells, height_at):
    """Точная интерполяция высоты по треугольникам меша терраина (без расхождения с полигонами на склонах)."""
    step = size / cells
    half = size / 2.0
    n = cells + 1
    grid = [[height_at(-half + i * step, -half + j * step) for i in range(n)] for j in range(n)]
    def terrain_y(x, z):
        fi = max(0.0, min(cells - 1e-6, (x + half) / step))
        fj = max(0.0, min(cells - 1e-6, (z + half) / step))
        i = int(fi)
        j = int(fj)
        u = fi - i
        v = fj - j
        ya = grid[j][i]
        yb = grid[j][i + 1]
        yc = grid[j + 1][i]
        yd = grid[j + 1][i + 1]
        # совпадает с разбиением write_terrain_obj: (a, c, b) при u + v <= 1, иначе (b, c, d)
        if u + v <= 1.0:
            return ya * (1.0 - u - v) + yb * u + yc * v
        return yb * (1.0 - v) + yc * (1.0 - u) + yd * (u + v - 1.0)
    return terrain_y

def write_terrain_obj(path, size, height_at, cells=112, layout=None):
    """рельефная земля с МУЛЬТИ-МАТЕРИАЛЬНЫМИ патчами: grass/grassdry/dirt/gravel по шуму.
    Порядок usemtl-блоков фиксирован — slotMaterials в сцене повторяет его."""
    step = size / cells
    half = size / 2
    n = cells + 1
    NL = chr(10)
    roads = (layout or {}).get('roads', [])
    def road_dist(x, z):
        best = 1e9
        for seg in roads:
            (x1, z1), (x2, z2) = seg[0], seg[1]
            dx, dz = x2 - x1, z2 - z1
            ln2 = dx * dx + dz * dz
            if ln2 < 1e-6: continue
            t = max(0, min(1, ((x - x1) * dx + (z - z1) * dz) / ln2))
            px, pz = x1 + dx * t, z1 + dz * t
            best = min(best, math.hypot(x - px, z - pz))
        return best
    def cell_mat(cx, cz):
        # порядок важен: дорога/грязь перекрывает прочее
        if road_dist(cx, cz) < 3.4:
            return 'dirt'
        # высокочастотная рябь дизерит пороги — границы рваные, не блочные
        dth = (_vnoise(cx * 0.55, cz * 0.55, seed=44) - 0.5) * 0.22
        n1 = _vnoise(cx * 0.028 + 31, cz * 0.028, seed=3)
        n2 = _vnoise(cx * 0.05 + 77, cz * 0.05, seed=8)
        n3 = _vnoise(cx * 0.09, cz * 0.09, seed=14)
        if n2 > 0.72 + dth:
            return 'gravel'
        if n1 > 0.68 + dth:
            return 'grassdry'
        if n3 > 0.72 + dth:
            return 'dirt'
        return 'grass'
    with open(path, 'w') as fh:
        for j in range(n):
            for i in range(n):
                x = -half + i * step
                z = -half + j * step
                y = height_at(x, z)
                fh.write('v %.4f %.4f %.4f' % (x, y, z) + NL)
        # UV в мировых метрах /3 — тайлинг сохраняется для каждого материала
        for j in range(n):
            for i in range(n):
                fh.write('vt %.4f %.4f' % (i * step / 3.0, j * step / 3.0) + NL)
        eps = step * 0.5
        for j in range(n):
            for i in range(n):
                x = -half + i * step
                z = -half + j * step
                hx = height_at(x + eps, z) - height_at(x - eps, z)
                hz = height_at(x, z + eps) - height_at(x, z - eps)
                nx, ny, nz = -hx / (2 * eps), 1.0, -hz / (2 * eps)
                ln = math.sqrt(nx * nx + ny * ny + nz * nz)
                fh.write('vn %.4f %.4f %.4f' % (nx / ln, ny / ln, nz / ln) + NL)
        # грани сгруппированы по материалам в ФИКСИРОВАННОМ порядке слотов
        buckets = {'grass': [], 'grassdry': [], 'dirt': [], 'gravel': []}
        for j in range(cells):
            for i in range(cells):
                cx = -half + (i + 0.5) * step
                cz = -half + (j + 0.5) * step
                buckets[cell_mat(cx, cz)].append((i, j))
        for matname in ('grass', 'grassdry', 'dirt', 'gravel'):
            fh.write('usemtl ' + matname + NL)
            for i, j in buckets[matname]:
                a = j * n + i + 1
                b = a + 1
                c = a + n
                d = c + 1
                fh.write('f %d/%d/%d %d/%d/%d %d/%d/%d' % (a, a, a, c, c, c, b, b, b) + NL)
                fh.write('f %d/%d/%d %d/%d/%d %d/%d/%d' % (b, b, b, c, c, c, d, d, d) + NL)


ATLAS_SIZE_KIT = 256.0
CELL_KIT = 32.0
MARGIN_KIT = 2.0 / ATLAS_SIZE_KIT

def kit_cell_uv(cell, u, v):
    """та же логика что в genkit: V в OBJ-конвенции с компенсацией assimp-флипа."""
    col, row = cell
    cs = CELL_KIT / ATLAS_SIZE_KIT
    u0 = col * cs + MARGIN_KIT
    v0 = row * cs + MARGIN_KIT
    inner = cs - 2 * MARGIN_KIT
    return (u0 + u * inner, 1.0 - (v0 + v * inner))

def write_grass_obj(path, x0, z0, x1, z1, terrain_y, layout, count, seed, occ=None):
    """ковёр травы одним мешем: count кустиков по 2-3 скрещенные двусторонние карточки, точная посадка на треугольники терраина."""
    rng = __import__('random').Random(seed)
    NL = chr(10)
    verts, uvs, faces = [], [], []
    roads = layout.get('roads', [])
    buildings = layout.get('buildings', [])
    GRASSU, GRASSD = (6, 3), (7, 3)
    def road_dist(x, z):
        best = 1e9
        for seg in roads:
            (ax, az), (bx, bz) = seg[0], seg[1]
            dx, dz = bx - ax, bz - az
            ln2 = dx * dx + dz * dz
            if ln2 < 1e-6: continue
            t = max(0, min(1, ((x - ax) * dx + (z - az) * dz) / ln2))
            px, pz = ax + dx * t, az + dz * t
            best = min(best, math.hypot(x - px, z - pz))
        return best
    def near_building(x, z):
        if occ is not None:
            hit, _ = occ.overlaps(x, z, 0.5, 0.5, 0.0, tags=('building', 'door_apron', 'canopy', 'prop', 'spawn'), pad=0.6)
            return hit
        for b in buildings:
            if (x - b[1]) ** 2 + (z - b[2]) ** 2 < 64:
                return True
        return False
    placed = 0
    attempts = 0
    while placed < count and attempts < count * 4:
        attempts += 1
        x = rng.uniform(x0, x1)
        z = rng.uniform(z0, z1)
        # густота по шуму — трава растёт пятнами, а не решёткой
        if _vnoise(x * 0.022, z * 0.022, seed=21) < 0.28:
            continue
        if road_dist(x, z) < 2.6 or near_building(x, z):
            continue
        # параметры кустика: вариативность размера, сухости, наклона
        h = rng.uniform(0.42, 0.88)
        w = rng.uniform(0.34, 0.62)
        cell = GRASSU if rng.random() < 0.66 else GRASSD
        lean = rng.uniform(-0.12, 0.12)
        cards = 3 if rng.random() < 0.5 else 2
        base_ang = rng.uniform(0, math.pi)
        for c in range(cards):
            ang = base_ang + c * math.pi / cards
            dx, dz = math.cos(ang) * w, math.sin(ang) * w
            # каждый нижний угол сажаем на реальную высоту треугольника терраина с -0.06м заглублением
            yL = terrain_y(x - dx, z - dz) - 0.06
            yR = terrain_y(x + dx, z + dz) - 0.06
            tw = 0.78
            tl = lean * h
            bi = len(verts) + 1
            verts.extend([
                (x - dx, yL, z - dz),
                (x + dx, yR, z + dz),
                (x + dx * tw + tl, yR + h, z + dz * tw),
                (x - dx * tw + tl, yL + h, z - dz * tw),
            ])
            uvs.extend([kit_cell_uv(cell, 0, 0), kit_cell_uv(cell, 1, 0), kit_cell_uv(cell, 1, 1), kit_cell_uv(cell, 0, 1)])
            # внимание: V карточки — после флипа стебли вверх; низ карточки u0v0 = корни у земли
            faces.append((bi, bi + 1, bi + 2, bi + 3))
        placed += 1
    with open(path, 'w') as fh:
        for vx, vy, vz in verts:
            fh.write('v %.4f %.4f %.4f' % (vx, vy, vz) + NL)
        for uu, vv in uvs:
            fh.write('vt %.5f %.5f' % (uu, vv) + NL)
        fh.write('vn 0.0000 1.0000 0.0000' + NL)
        fh.write('usemtl grass' + NL)
        for a, b, c, d in faces:
            fh.write('f %d/%d/1 %d/%d/1 %d/%d/1' % (a, a, b, b, c, c) + NL)
            fh.write('f %d/%d/1 %d/%d/1 %d/%d/1' % (a, a, c, c, d, d) + NL)
            fh.write('f %d/%d/1 %d/%d/1 %d/%d/1' % (a, a, c, c, b, b) + NL)
            fh.write('f %d/%d/1 %d/%d/1 %d/%d/1' % (a, a, d, d, c, c) + NL)
    return placed

def write_roads_obj(path, roads, height_at, width=4.6):
    """дороги лентами поверх рельефа: вершины привязаны к высоте +0.05, UV v в метрах/4."""
    NL = chr(10)
    vcount = 0
    lines_v, lines_vt, lines_f = [], [], []
    for seg_i, seg in enumerate(roads):
        (x1, z1), (x2, z2) = seg[0], seg[1]
        dx, dz = x2 - x1, z2 - z1
        ln = max(1e-4, math.hypot(dx, dz))
        ux, uz = dx / ln, dz / ln      # вдоль
        pxv, pzv = -uz, ux             # поперёк
        step_len = 2.0
        steps = max(1, int(ln / step_len))
        base = vcount
        for s in range(steps + 1):
            f = s / steps
            cx, cz = x1 + dx * f, z1 + dz * f
            for side in (-1, 1):
                vx = cx + pxv * width / 2 * side
                vz = cz + pzv * width / 2 * side
                vy = height_at(vx, vz) + 0.06 + seg_i * 0.012
                lines_v.append('v %.4f %.4f %.4f' % (vx, vy, vz))
                lines_vt.append('vt %.4f %.4f' % ((side + 1) / 2.0, f * ln / 4.0))
            vcount += 2
        for s in range(steps):
            a = base + s * 2 + 1
            b = a + 1
            c = a + 2
            d = a + 3
            lines_f.append('f %d/%d/1 %d/%d/1 %d/%d/1' % (a, a, c, c, b, b))
            lines_f.append('f %d/%d/1 %d/%d/1 %d/%d/1' % (b, b, c, c, d, d))
    with open(path, 'w') as fh:
        # нормали не пишем — OBJ допускает f v/vt/ (пустой vn) — но движку нужны vn: пишем единый up
        for lv in lines_v:
            fh.write(lv + NL)
        for lv in lines_vt:
            fh.write(lv + NL)
        fh.write('vn 0.0000 1.0000 0.0000' + NL)
        fh.write('usemtl road' + NL)
        for lf in lines_f:
            fh.write(lf + NL)


def terrain_mesh_for(mapid, size, height_at, layout=None, cells=112):
    """генерирует obj рельефа рядом с контентом с детерминированной метой. Возвращает путь для ref."""
    import uuid as _uuid
    rel = 'models/terrain_%s.obj' % mapid
    out = os.path.join(CONTENT, rel)
    write_terrain_obj(out, size, height_at, cells=cells, layout=layout)
    # детерминированная мета: uuid5 от пути — стабильная ссылка между регенерациями
    meta_path = out + '.meta'
    if not os.path.exists(meta_path):
        tid = str(_uuid.uuid5(_uuid.NAMESPACE_URL, 'exfil/' + rel))
        with open(meta_path, 'w') as fh:
            json.dump({'centerOnLoad': False, 'id': tid, 'kind': 'mesh', 'version': 1}, fh, indent=1)
            fh.write('\n')
    return rel

def build_interior(ii, kit, loottype, ix, iy, mats, entities, parent_id=None):
    """Многокомнатный RE-интерьер с толстым полом, перегородками, мебелью, светом и несколькими лут-точками.
    Возвращает (half_D, spawn_z) для точной привязки Door_in и Door_out."""
    wall_mat = mats.get('wall', 'stone')
    floor_mat = mats.get('ground', 'concrete')

    def add_box(name, cx, cy, cz, sx, sy, sz, mat):
        entities.append(attach_parent(cube_entity(name, (cx, cy, cz), (sx, sy, sz), 0, mat), parent_id))

    def add_prop(name, mesh, px, pz, rot=0, sc=1.0):
        if mesh in PACKS:
            entities.append(attach_parent(pack_entity(name, mesh, (px, iy, pz), rot, sc, collider='box'), parent_id))
        else:
            entities.append(attach_parent(kit_entity(name, mesh, (px, iy, pz), rot, sc), parent_id))

    def add_light(name, lx, ly, lz, color, intensity, rng, anim=None):
        pl = point_light(name, (lx, ly, lz), color, intensity, rng)
        if anim:
            pl['components']['Script'] = {
                'enabled': True,
                'properties': anim,
                'script': {'id': '5c927d8e-f415-4d16-b715-69840bf9a665', 'path': 'game/scripts/env/lightanim.lua'},
            }
        entities.append(attach_parent(pl, parent_id))

    if 'warehouse' in kit:
        W, D, H = 16.0, 12.0, 5.0
        # Толстый пол (0.8м, +1.4м шире стен) — исключает провал под карту
        add_box('Int%d_floor' % ii, ix, iy - 0.40, 0.0, W + 1.4, 0.8, D + 1.4, floor_mat)
        add_box('Int%d_ceil' % ii, ix, iy + H + 0.15, 0.0, W + 0.6, 0.3, D + 0.6, 'concrete')
        add_box('Int%d_wallN' % ii, ix, iy + H / 2, -D / 2, W, H, 0.35, wall_mat)
        add_box('Int%d_wallS' % ii, ix, iy + H / 2,  D / 2, W, H, 0.35, wall_mat)
        add_box('Int%d_wallW' % ii, ix - W / 2, iy + H / 2, 0.0, 0.35, H, D, wall_mat)
        add_box('Int%d_wallE' % ii, ix + W / 2, iy + H / 2, 0.0, 0.35, H, D, wall_mat)
        # Колонны и балки цеха
        for pi, (px, pz) in enumerate(((-3.2, -2.2), (3.2, -2.2), (-3.2, 2.2), (3.2, 2.2))):
            add_box('Int%d_col%d' % (ii, pi), ix + px, iy + H / 2, pz, 0.5, H, 0.5, 'metal')
        add_box('Int%d_beam1' % ii, ix, iy + H - 0.35, -2.2, W - 0.4, 0.4, 0.45, 'metal')
        add_box('Int%d_beam2' % ii, ix, iy + H - 0.35,  2.2, W - 0.4, 0.4, 0.45, 'metal')
        # Перегородка мастерской (x in [1.5..8.0], z in [-6.0..-0.5]) с проёмом 2.4м
        add_box('Int%d_partW' % ii, ix + 1.5, iy + 1.8, -3.25, 0.25, 3.6, 5.5, wall_mat)
        add_box('Int%d_partS' % ii, ix + 5.95, iy + 1.8, -0.5, 4.1, 3.6, 0.25, wall_mat)
        add_box('Int%d_partL' % ii, ix + 2.7, iy + 3.1, -0.5, 2.4, 1.0, 0.25, wall_mat)
        # Свет
        add_light('Int%d_l1' % ii, ix - 3.5, iy + 4.3, 0.5, [0.85, 0.92, 1.0], 2.2, 13.0)
        add_light('Int%d_l2' % ii, ix + 3.5, iy + 4.3, 2.5, [0.62, 0.80, 0.98], 1.5, 11.0,
                  {'mode': 'flicker', 'speed': 10.0, 'depth': 0.48, 'phase': float(ii) * 2.1})
        add_light('Int%d_l3' % ii, ix + 4.8, iy + 3.1, -3.2, [1.0, 0.74, 0.40], 2.2, 8.5)
        add_light('Int%d_emerg' % ii, ix - 7.3, iy + 3.6, -5.2, [1.0, 0.14, 0.08], 1.6, 6.5,
                  {'mode': 'pulse', 'speed': 2.0, 'depth': 0.5, 'phase': float(ii) * 1.3})
        add_light('Int%d_exit' % ii, ix, iy + 2.45, D / 2 - 0.55, [0.25, 0.95, 0.40], 0.9, 3.8)
        # Мебель и пропсы
        add_prop('Int%d_p1' % ii, 'gas/tire_stack', ix - 5.6, -3.5, 90, 1.0)
        add_prop('Int%d_p2' % ii, 'models/postapoc/crate_big.obj', ix - 5.8, 3.6, 15, 1.0)
        add_prop('Int%d_p3' % ii, 'models/postapoc/tire_pile.obj', ix - 2.0, -4.4, 0, 1.0)
        add_prop('Int%d_p4' % ii, 'gas/dumpster', ix + 5.8, 4.0, -90, 1.0)
        add_prop('Int%d_p5' % ii, 'models/postapoc/barrel.obj', ix - 6.4, 0.5, 0, 1.0)
        add_prop('Int%d_p6' % ii, 'gas/oil_cans', ix - 5.4, 0.8, 30, 1.0)
        add_prop('Int%d_p7' % ii, 'gas/bench', ix + 6.4, -4.8, 0, 1.0)
        add_prop('Int%d_p8' % ii, 'gas/box_pile', ix + 2.6, -4.8, 45, 1.0)
        # Лут: основной тайник в мастерской + 2 дополнительных в цехе
        entities.append(attach_parent(loot_container('Int%d_loot' % ii, loottype, 'Складской тайник', (ix + 6.4, iy, -2.5), -90), parent_id))
        entities.append(attach_parent(loot_container('Int%d_loot2' % ii, 'ammo_crate', 'Ящик с патронами', (ix - 5.8, iy, -0.8), 90), parent_id))
        entities.append(attach_parent(loot_container('Int%d_loot3' % ii, 'supply_crate', 'Ящик снабжения', (ix - 3.6, iy, 4.2), 180), parent_id))
        # Пылинки по объёму цеха
        entities.append(attach_parent(particle_emitter('Int%d_dust1' % ii, 'indoordust', (ix - 4.2, iy + 2.0, 0.0), seed=400 + ii * 17), parent_id))
        entities.append(attach_parent(particle_emitter('Int%d_dust2' % ii, 'indoordust', (ix + 1.5, iy + 2.1, 0.5), seed=401 + ii * 17), parent_id))
        entities.append(attach_parent(particle_emitter('Int%d_dust3' % ii, 'indoordust', (ix + 4.8, iy + 1.8, -2.6), seed=402 + ii * 17), parent_id))
        return D / 2, D / 2 - 1.6

    elif 'bldg_panel' in kit:
        W, D, H = 14.0, 10.0, 3.4
        add_box('Int%d_floor' % ii, ix, iy - 0.40, 0.0, W + 1.4, 0.8, D + 1.4, floor_mat)
        add_box('Int%d_ceil' % ii, ix, iy + H + 0.15, 0.0, W + 0.6, 0.3, D + 0.6, 'concrete')
        add_box('Int%d_wallN' % ii, ix, iy + H / 2, -D / 2, W, H, 0.35, wall_mat)
        add_box('Int%d_wallS' % ii, ix, iy + H / 2,  D / 2, W, H, 0.35, wall_mat)
        add_box('Int%d_wallW' % ii, ix - W / 2, iy + H / 2, 0.0, 0.35, H, D, wall_mat)
        add_box('Int%d_wallE' % ii, ix + W / 2, iy + H / 2, 0.0, 0.35, H, D, wall_mat)
        # Центральный коридор и 2 боковые комнаты с широкими проёмами (2.4м)
        for side_s, sx in (('W', -2.2), ('E', 2.2)):
            add_box('Int%d_p%s1' % (ii, side_s), ix + sx, iy + H / 2, -3.1, 0.25, H, 3.8, wall_mat)
            add_box('Int%d_p%s2' % (ii, side_s), ix + sx, iy + H / 2,  3.1, 0.25, H, 3.8, wall_mat)
            add_box('Int%d_p%sL' % (ii, side_s), ix + sx, iy + 2.95, 0.0, 0.25, 0.9, 2.4, wall_mat)
        for pi, (px, pz) in enumerate(((-2.0, -2.5), (2.0, -2.5), (-2.0, 2.5), (2.0, 2.5))):
            add_box('Int%d_col%d' % (ii, pi), ix + px, iy + H / 2, pz, 0.42, H, 0.42, 'concrete')
        # Свет
        add_light('Int%d_l1' % ii, ix, iy + 3.0, 0.0, [0.60, 0.84, 0.96], 1.5, 10.0,
                  {'mode': 'flicker', 'speed': 11.0, 'depth': 0.50, 'phase': float(ii) * 2.5})
        add_light('Int%d_l2' % ii, ix + 4.5, iy + 2.9, -1.5, [1.0, 0.74, 0.42], 2.2, 8.0)
        add_light('Int%d_emerg' % ii, ix - 4.5, iy + 2.8, 2.5, [1.0, 0.14, 0.08], 1.6, 6.5,
                  {'mode': 'pulse', 'speed': 2.2, 'depth': 0.5, 'phase': float(ii) * 1.1})
        add_light('Int%d_exit' % ii, ix, iy + 2.45, D / 2 - 0.55, [0.25, 0.95, 0.40], 0.9, 3.8)
        # Пропсы
        add_prop('Int%d_p1' % ii, 'gas/vending_machine', ix - 1.5, 3.6, 90, 1.0)
        add_prop('Int%d_p2' % ii, 'gas/trash_can', ix + 1.5, 3.8, -20, 1.0)
        add_prop('Int%d_p3' % ii, 'models/postapoc/tire_pile.obj', ix, -3.8, 30, 1.0)
        add_prop('Int%d_p4' % ii, 'gas/bench', ix - 5.8, 3.6, 90, 1.0)
        add_prop('Int%d_p5' % ii, 'models/postapoc/crate_small.obj', ix - 5.8, -3.8, 25, 1.0)
        add_prop('Int%d_p6' % ii, 'street/gasmask', ix - 5.2, -3.6, 40, 0.22)
        add_prop('Int%d_p7' % ii, 'gas/box_pile', ix + 5.8, 3.5, -30, 1.0)
        add_prop('Int%d_p8' % ii, 'gas/oil_cans', ix + 3.4, -4.0, 0, 1.0)
        add_prop('Int%d_p9' % ii, 'models/postapoc/crate_big.obj', ix + 5.6, -3.6, 15, 1.0)
        # Лут: 3 контейнера по комнатам
        entities.append(attach_parent(loot_container('Int%d_loot' % ii, loottype, 'Тайник в подъезде', (ix + 5.6, iy, -1.4), -90), parent_id))
        entities.append(attach_parent(loot_container('Int%d_loot2' % ii, 'med_cabinet', 'Аптечка в квартире', (ix - 5.6, iy, -1.6), 90), parent_id))
        entities.append(attach_parent(loot_container('Int%d_loot3' % ii, 'ammo_crate', 'Ящик с патронами', (ix + 4.4, iy, 2.8), 180), parent_id))
        # Пылинки по объёму подъезда и комнат
        entities.append(attach_parent(particle_emitter('Int%d_dust1' % ii, 'indoordust', (ix, iy + 1.70, 0.0), seed=420 + ii * 17), parent_id))
        entities.append(attach_parent(particle_emitter('Int%d_dust2' % ii, 'indoordust', (ix - 4.5, iy + 1.65, 0.0), seed=421 + ii * 17), parent_id))
        entities.append(attach_parent(particle_emitter('Int%d_dust3' % ii, 'indoordust', (ix + 4.5, iy + 1.65, 0.0), seed=422 + ii * 17), parent_id))
        return D / 2, D / 2 - 1.5

    else:
        # Дом: прихожая, гостиная, кладовая (11×3.2×9м)
        W, D, H = 11.0, 9.0, 3.2
        add_box('Int%d_floor' % ii, ix, iy - 0.40, 0.0, W + 1.4, 0.8, D + 1.4, floor_mat)
        add_box('Int%d_ceil' % ii, ix, iy + H + 0.15, 0.0, W + 0.6, 0.3, D + 0.6, 'concrete')
        add_box('Int%d_wallN' % ii, ix, iy + H / 2, -D / 2, W, H, 0.35, wall_mat)
        add_box('Int%d_wallS' % ii, ix, iy + H / 2,  D / 2, W, H, 0.35, wall_mat)
        add_box('Int%d_wallW' % ii, ix - W / 2, iy + H / 2, 0.0, 0.35, H, D, wall_mat)
        add_box('Int%d_wallE' % ii, ix + W / 2, iy + H / 2, 0.0, 0.35, H, D, wall_mat)
        # Перегородка прихожей z=1.4 с проёмом 2.2м
        add_box('Int%d_hallL' % ii, ix - 3.3, iy + H / 2, 1.4, 4.4, H, 0.25, wall_mat)
        add_box('Int%d_hallR' % ii, ix + 3.3, iy + H / 2, 1.4, 4.4, H, 0.25, wall_mat)
        add_box('Int%d_hallT' % ii, ix, iy + 2.75, 1.4, 2.2, 0.9, 0.25, wall_mat)
        # Перегородка между гостиной и кладовой x=0.4 с проёмом 2.1м
        add_box('Int%d_divN' % ii, ix + 0.4, iy + H / 2, -3.5, 0.25, H, 2.0, wall_mat)
        add_box('Int%d_divS' % ii, ix + 0.4, iy + H / 2,  0.5, 0.25, H, 1.8, wall_mat)
        add_box('Int%d_divT' % ii, ix + 0.4, iy + 2.75, -1.45, 0.25, 0.9, 2.1, wall_mat)
        # Свет
        add_light('Int%d_l1' % ii, ix - 2.5, iy + 2.8, -1.5, [1.0, 0.75, 0.42], 2.2, 8.5)
        add_light('Int%d_l2' % ii, ix + 3.0, iy + 2.8, -1.5, [0.65, 0.85, 0.95], 1.4, 7.5,
                  {'mode': 'flicker', 'speed': 8.5, 'depth': 0.42, 'phase': float(ii) * 1.7})
        add_light('Int%d_exit' % ii, ix, iy + 2.35, D / 2 - 0.55, [0.25, 0.95, 0.40], 0.85, 3.5)
        # Мебель
        add_prop('Int%d_p1' % ii, 'gas/bench', ix - 3.8, 3.6, 0, 1.0)
        add_prop('Int%d_p2' % ii, 'gas/trash_can', ix + 4.4, 3.8, 20, 1.0)
        add_prop('Int%d_p3' % ii, 'models/postapoc/crate_big.obj', ix - 4.2, -3.2, 15, 1.0)
        add_prop('Int%d_p4' % ii, 'gas/ice_chest', ix - 4.4, 0.2, 90, 1.0)
        add_prop('Int%d_p5' % ii, 'street/bottles', ix - 3.3, -3.4, 40, 0.32)
        add_prop('Int%d_p6' % ii, 'models/postapoc/barrel.obj', ix + 4.5, -3.5, 0, 1.0)
        add_prop('Int%d_p7' % ii, 'gas/box_pile', ix + 4.2, 0.1, -35, 1.0)
        add_prop('Int%d_p8' % ii, 'models/postapoc/pallet.obj', ix + 2.2, -3.4, 0, 1.0)
        add_prop('Int%d_p9' % ii, 'street/crowbar', ix + 1.4, 0.4, 60, 0.45)
        # Лут: 2 контейнера
        entities.append(attach_parent(loot_container('Int%d_loot' % ii, loottype, 'Тайник в доме', (ix + 3.8, iy, -1.8), -90), parent_id))
        entities.append(attach_parent(loot_container('Int%d_loot2' % ii, 'ammo_crate', 'Патроны жильцов', (ix - 2.2, iy, -3.4), 10), parent_id))
        # Пылинки по объёму комнат дома
        entities.append(attach_parent(particle_emitter('Int%d_dust1' % ii, 'indoordust', (ix - 2.2, iy + 1.60, -1.2), seed=440 + ii * 17), parent_id))
        entities.append(attach_parent(particle_emitter('Int%d_dust2' % ii, 'indoordust', (ix + 2.4, iy + 1.60, -0.5), seed=441 + ii * 17), parent_id))
        return D / 2, D / 2 - 1.5

def build_scene(mapid, layout):
    size = layout['size']
    half = size / 2
    entities = []
    occ = Occupancy()
    authored_skips = 0

    grp_env = group_entity('Environment')
    grp_terrain = group_entity('Terrain', grp_env['id'])
    grp_roads = group_entity('Roads', grp_env['id'])
    grp_perim = group_entity('Perimeter', grp_env['id'])
    grp_bldgs = group_entity('Buildings')
    grp_ints = group_entity('Interiors')
    grp_props = group_entity('Props')
    grp_kprops = group_entity('KitProps', grp_props['id'])
    grp_pprops = group_entity('PackProps', grp_props['id'])
    grp_debris = group_entity('Debris', grp_props['id'])
    grp_veg = group_entity('Vegetation')
    grp_trees = group_entity('Trees', grp_veg['id'])
    grp_belt = group_entity('ForestBelt', grp_veg['id'])
    grp_bushes = group_entity('Bushes', grp_veg['id'])
    grp_grass = group_entity('Grass', grp_veg['id'])
    grp_loot = group_entity('Loot')
    grp_enemies = group_entity('Enemies')
    grp_light = group_entity('Lighting')
    grp_part = group_entity('Particles')
    grp_play = group_entity('Gameplay')
    grp_bunker = group_entity('SpawnBunker', grp_play['id'])
    grp_extracts = group_entity('Extracts', grp_play['id'])
    entities.extend([
        grp_env, grp_terrain, grp_roads, grp_perim,
        grp_bldgs, grp_ints,
        grp_props, grp_kprops, grp_pprops, grp_debris,
        grp_veg, grp_trees, grp_belt, grp_bushes, grp_grass,
        grp_loot, grp_enemies, grp_light, grp_part,
        grp_play, grp_bunker, grp_extracts,
    ])

    # солнце
    sun = {'components': {
        'DirectionalLight': {'color': [0.72, 0.82, 1.0], 'intensity': 3.1},
        'Transform': {'position': [0, 10, 0], 'rotation': [-0.4326, 0.4064, 0.0, 0.8048], 'scale': [1,1,1]}},
        'id': str(uuid.uuid4()), 'name': 'Sun', 'parent': grp_light['id'], 'tags': []}
    entities.append(sun)

    # земля: терраин ЗНАЧИТЕЛЬНО ШИРЕ игровой зоны — мир продолжается за периметр,
    # холмы поднимаются к краю и закрывают горизонт. игровая зона внутри — ровная под дорогами.
    mats = layout.get('materials', {})
    margin = layout.get('terrain_margin', 60.0)
    terrain_size = size + margin * 2
    height_at, ground_y = make_height_fn(layout, half)
    tcells = min(176, max(128, int(terrain_size / 2.6)))
    terrain_y = make_terrain_mesh_y(terrain_size, tcells, height_at)
    gplane = terrain_mesh_for(mapid, terrain_size, height_at, layout=layout, cells=tcells)
    tree_keys = sorted(k for k in PACKS if k.startswith('tree/tree'))
    bush_keys = sorted(k for k in PACKS if k.startswith('tree/bush'))
    gmats = mesh_ref(gplane, mats.get('ground'))
    # слоты в порядке usemtl-блоков терраина: grass, grassdry, dirt, gravel
    gmats['slotMaterials'] = [ref('materials/%s.material-instance.json' % m) for m in ('grass', 'grassdry', 'dirt', 'gravel')]
    ground = ent('Ground', {
        'Collider': {'center': [0, 0, 0], 'isTrigger': False, 'shape': 'TriangleMesh', 'showDebug': False},
        'MeshRenderer': gmats,
        'NavigationSource': {'useCollider': True},
        'RigidBody': static_rb(),
    }, (0, 0, 0), 0, (1, 1, 1))
    entities.append(attach_parent(ground, grp_terrain['id']))

    # периметр: 4 НЕВИДИМЫЕ стены — чистое игровое ограничение (высота 28м, чтобы не перешагнуть через краевые холмы)
    wt, wh = 1.0, 28.0
    for wname, wpos, wsc in (('WallN', (0, 10.0, -half), (size, wh, wt)),
                             ('WallS', (0, 10.0,  half), (size, wh, wt)),
                             ('WallW', (-half, 10.0, 0), (wt, wh, size)),
                             ('WallE', ( half, 10.0, 0), (wt, wh, size))):
        wall = ent(wname, {
            'Collider': box_collider(wsc[0]/2, wsc[1]/2, wsc[2]/2),
            'RigidBody': static_rb(),
        }, wpos, 0, (1, 1, 1))
        entities.append(attach_parent(wall, grp_perim['id']))

    # здания + регистрация их OBB в Occupancy
    for i, (kit, x, z, rot, sc) in enumerate(layout['buildings']):
        by = height_at(x, z)
        entities.append(attach_parent(kit_entity('Bldg%d' % i, kit, (x, by, z), rot, sc), grp_bldgs['id']))
        hx, hz = kit_half_xz(kit, sc)
        occ.add_obb(x, z, hx + 0.35, hz + 0.35, rot, 'building', 'Bldg%d' % i)

    # Регистрация дверных площадок (apron) перед каждым входом в интерьер, спавна и выходов
    for ii, entry in enumerate(layout.get('interiors', [])):
        bidx = entry[0]
        if bidx < len(layout['buildings']):
            kit, bx, bz, brot, bsc = layout['buildings'][bidx]
            if kit in DOOR_ANCHORS:
                lx, lz = DOOR_ANCHORS[kit]
                lx, lz = lx * bsc, lz * bsc
                th = math.radians(brot)
                ct, st = math.cos(th), math.sin(th)
                ox, oz = lx * ct + lz * st, -lx * st + lz * ct
                nx, nz = st, ct
                ax, az = bx + ox + nx * 1.65, bz + oz + nz * 1.65
                occ.add_obb(ax, az, 1.3, 1.6, brot, 'door_apron', 'Door%d_apron' % ii)
    ps0 = layout['player_spawn']
    occ.add_obb(ps0[0], ps0[2], 3.0, 3.0, 0.0, 'spawn', 'PlayerSpawn')
    for ei, ex in enumerate(layout.get('extracts', [])):
        occ.add_obb(ex[0], ex[1], 3.0, 3.0, 0.0, 'extract', 'Extract%d' % ei)

    # бункер входа и эвакуации
    sb = layout.get('spawn_bunker')
    if sb:
        entities.extend(attach_parent(spawn_bunker(sb[0], sb[1], sb[2], height_at, occ), grp_bunker['id']))

    # пропсы (с OBB-проверкой против зданий, дверных проходов и других пропов)
    for i, (kit, x, z, rot, sc) in enumerate(layout['props']):
        hx, hz = kit_half_xz(kit, sc)
        is_fence = 'fence' in kit
        hit, cname = occ.overlaps(x, z, hx, hz, rot, tags=('building', 'door_apron', 'prop'), pad=0.05)
        if hit:
            print('[GENMAP WARN] skipped overlapping Prop%d (%s @ %.1f,%.1f) -> %s' % (i, kit, x, z, cname))
            authored_skips += 1
            continue
        entities.append(attach_parent(kit_entity('Prop%d' % i, kit, (x, ground_y(x, z, max(hx, hz) * 2), z), rot, sc), grp_kprops['id']))
        occ.add_obb(x, z, hx, hz, rot, 'fence' if is_fence else 'prop', 'Prop%d' % i)

    # ламповые точки: меш фонаря + тёплый point light с мерцанием — световые пятна ночи
    for i, (x, z, rot) in enumerate(layout.get('lamps', [])):
        hit, cname = occ.overlaps(x, z, 0.45, 0.45, rot, tags=('building', 'door_apron', 'prop'), pad=0.1)
        if hit:
            print('[GENMAP WARN] skipped overlapping Lamp%d (@ %.1f,%.1f) -> %s' % (i, x, z, cname))
            authored_skips += 1
            continue
        ly = height_at(x, z)
        entities.append(attach_parent(kit_entity('LampProp%d' % i, 'models/postapoc/streetlight.obj', (x, ly, z), rot, 1.0), grp_kprops['id']))
        occ.add_obb(x, z, 0.4, 0.4, rot, 'prop', 'LampProp%d' % i)
        lamp = point_light('LampLight%d' % i, (x, ly + 4.8, z), [1.0, 0.78, 0.45], 2.6, 13.0)
        lamp['components']['Script'] = {
            'enabled': True,
            'properties': {'mode': 'flicker', 'speed': 6.0 + (i % 3), 'depth': 0.22, 'phase': float(i) * 1.9},
            'script': {'id': '5c927d8e-f415-4d16-b715-69840bf9a665', 'path': 'game/scripts/env/lightanim.lua'},
        }
        entities.append(attach_parent(lamp, grp_light['id']))

    # оконные огни двух сортов: тёплые (обитаемые, свеча/лампа — мягкое дрожание)
    # и холодные люминесцентные (аварийное освещение — жёсткое быстрое мерцание с провалами).
    # постапокалипсис живёт редкостью: большинство окон тёмные, свет — событие
    import random as _rnd3
    rngl = _rnd3.Random(mapid + '_winlights')
    for i, (kit, x, z, rot, sc) in enumerate(layout['buildings']):
        roll = rngl.random()
        if roll < 0.24:
            # тёплое обитаемое окно
            wl = point_light('WinLight%d' % i, (x + rngl.uniform(-2, 2), height_at(x, z) + 2.2, z + rngl.uniform(-2, 2)),
                             [1.0, 0.72, 0.38], 1.6, 9.0)
            anim = {'mode': 'flicker', 'speed': 1.5, 'depth': 0.12, 'phase': float(i) * 2.3}
        elif roll < 0.38:
            # холодная люминесцентка в разбитом окне — зеленовато-белая, умирающая:
            # глубокое дрожание на высокой частоте читается издалека как электричество
            wl = point_light('WinLight%d' % i, (x + rngl.uniform(-2, 2), height_at(x, z) + 2.4, z + rngl.uniform(-2, 2)),
                             [0.62, 0.95, 0.88], 1.9, 10.0)
            anim = {'mode': 'flicker', 'speed': 11.0, 'depth': 0.52, 'phase': float(i) * 1.3}
        else:
            continue
        wl['components']['Script'] = {
            'enabled': True,
            'properties': anim,
            'script': {'id': '5c927d8e-f415-4d16-b715-69840bf9a665', 'path': 'game/scripts/env/lightanim.lua'},
        }
        entities.append(attach_parent(wl, grp_light['id']))

    # бочки-костры: сильные тёплые очаги у перекрёстков — глубокое мерцание, дым над ними
    firepts = layout.get('campfires', [])
    for i, (x, z) in enumerate(firepts):
        hit, cname = occ.overlaps(x, z, 0.45, 0.45, 0.0, tags=('building', 'door_apron', 'prop'), pad=0.1)
        if hit:
            print('[GENMAP WARN] skipped overlapping Campfire%d (@ %.1f,%.1f) -> %s' % (i, x, z, cname))
            authored_skips += 1
            continue
        fy = height_at(x, z)
        entities.append(attach_parent(kit_entity('FireBarrel%d' % i, 'models/postapoc/barrel.obj', (x, ground_y(x, z, 0.7), z), 0.0, 1.0), grp_kprops['id']))
        occ.add_obb(x, z, 0.45, 0.45, 0.0, 'prop', 'FireBarrel%d' % i)
        fl = point_light('FireLight%d' % i, (x, fy + 1.4, z), [1.0, 0.5, 0.16], 3.4, 11.0)
        fl['components']['Script'] = {
            'enabled': True,
            'properties': {'mode': 'flicker', 'speed': 9.0, 'depth': 0.45, 'phase': float(i) * 3.1},
            'script': {'id': '5c927d8e-f415-4d16-b715-69840bf9a665', 'path': 'game/scripts/env/lightanim.lua'},
        }
        entities.append(attach_parent(fl, grp_light['id']))
        entities.append(attach_parent(particle_emitter('FireSmoke%d' % i, 'smokecolumn', (x, fy + 1.0, z), seed=700 + i * 37), grp_part['id']))
        entities.append(attach_parent(particle_emitter('FireFlame%d' % i, 'fireflame', (x, fy + 0.7, z), seed=900 + i * 41), grp_part['id']))
        entities.append(attach_parent(particle_emitter('FireEmbers%d' % i, 'fireembers', (x, fy + 0.9, z), seed=1100 + i * 43), grp_part['id']))

    # мелкий мусор — разбросанный детерминированным шумом, без коллизии
    for i, (kit, x, z, rot, sc) in enumerate(layout.get('debris', [])):
        hit, _ = occ.overlaps(x, z, 0.8 * sc, 0.8 * sc, rot, tags=('building', 'door_apron'), pad=0.2)
        if hit:
            continue
        entities.append(attach_parent(ent('Debris%d' % i, {'MeshRenderer': mesh_ref(kit)}, (x, height_at(x, z), z), rot, (sc, sc, sc)), grp_debris['id']))

    # кусты — визуальные, без коллизии (сосны/мёртвые деревья — заменены на крупные деревья из нового пака)
    for i, (kit, x, z, rot, sc) in enumerate(layout.get('bushes', [])):
        hit, _ = occ.overlaps(x, z, 0.8 * sc, 0.8 * sc, rot, tags=('building', 'door_apron', 'prop'), pad=0.2)
        if hit:
            continue
        if ('pine' in kit or 'deadtree' in kit) and tree_keys:
            tk = tree_keys[(i * 7 + int(abs(x + z))) % len(tree_keys)]
            entities.append(attach_parent(pack_entity('BushTree%d' % i, tk, (x, terrain_y(x, z) - 0.30, z), rot, sc * 1.45, collider='trunk'), grp_trees['id']))
            occ.add_obb(x, z, 0.55 * sc, 0.55 * sc, rot, 'prop', 'BushTree%d' % i)
            continue
        if (kit == 'pack_bush' or 'bush_dead' in kit) and bush_keys:
            bk = bush_keys[(i * 5 + int(abs(x * 3 + z))) % len(bush_keys)]
            entities.append(attach_parent(pack_entity('Bush%d' % i, bk, (x, terrain_y(x, z) - 0.14, z), rot, sc * 0.24, collider='none'), grp_bushes['id']))
            continue
        bcomps = {'MeshRenderer': mesh_ref(kit)}
        bush = ent('Bush%d' % i, bcomps, (x, terrain_y(x, z) - 0.10, z), rot, (sc, sc, sc))
        bush['components']['Script'] = {
            'enabled': True,
            'properties': {'amplitude': 2.2, 'speed': 1.0, 'phase': 0.0},
            'script': {'id': '4f260400-5ad1-4768-a381-3b319cb80e4d', 'path': 'game/scripts/env/windsway.lua'},
        }
        entities.append(attach_parent(bush, grp_bushes['id']))

    # ящики-лут на карте: все разбросанные ящики интерактивны (патроны и снабжение)
    for i, (x, z, rot, sc) in enumerate(layout.get('crates', [])):
        hit, cname = occ.overlaps(x, z, 0.65, 0.55, rot, tags=('building', 'door_apron', 'prop'), pad=0.05)
        if hit:
            print('[GENMAP WARN] skipped overlapping Crate%d (@ %.1f,%.1f) -> %s' % (i, x, z, cname))
            authored_skips += 1
            continue
        ctype = 'ammo_crate' if (i % 2 == 0) else 'supply_crate'
        dname = 'Ящик с патронами' if ctype == 'ammo_crate' else 'Ящик снабжения'
        entities.append(attach_parent(loot_container('CrateLoot%d' % i, ctype, dname, (x, height_at(x, z), z), rot), grp_loot['id']))
        occ.add_obb(x, z, 0.60, 0.50, rot, 'prop', 'CrateLoot%d' % i)

    # === packprops: ставим ДО случайного scatter и лесов, чтобы деревья не росли сквозь машины/заборы ===
    for i, pp in enumerate(layout.get('packprops', [])):
        key, px, pz, prot, psc = pp[0], pp[1], pp[2], pp[3], pp[4]
        pcol = pp[5] if len(pp) > 5 else 'box'
        if key not in PACKS:
            continue
        hx, hz = pack_half_xz(key, psc)
        if key == 'gas/gas_canopy':
            entities.append(attach_parent(pack_entity('PackProp%d' % i, key, (px, ground_y(px, pz, 2.0), pz), prot, psc, collider=pcol), grp_pprops['id']))
            occ.add_obb(px, pz, hx, hz, prot, 'canopy', 'PackProp%d' % i)
            continue
        is_fence = key.startswith('fence/') or key.startswith('grave/fence')
        check_tags = ('building', 'door_apron', 'prop') if pcol != 'none' else ('building', 'door_apron')
        hit, cname = occ.overlaps(px, pz, hx, hz, prot, tags=check_tags, pad=0.05)
        if hit:
            print('[GENMAP WARN] skipped overlapping PackProp%d (%s @ %.1f,%.1f) -> %s' % (i, key, px, pz, cname))
            authored_skips += 1
            continue
        entities.append(attach_parent(pack_entity('PackProp%d' % i, key, (px, ground_y(px, pz, max(0.8, min(3.0, max(hx, hz)))), pz), prot, psc, collider=pcol), grp_pprops['id']))
        if pcol != 'none':
            occ.add_obb(px, pz, hx, hz, prot, 'fence' if is_fence else 'prop', 'PackProp%d' % i)

    # === живой мир: рельеф, дороги, патчи земли, scatter, маскировка периметра ===
    import random as _rnd2
    rngw = _rnd2.Random(mapid + '_world')

    # рельеф по краям: terrain-киты крупным масштабом — ломают плоский горизонт
    ring = layout.get('terrain_ring', 0)
    if ring:
        for i in range(ring):
            ang = (i / ring) * 6.283 + rngw.uniform(-0.08, 0.08)
            r = half - rngw.uniform(4, 10)
            tx, tz = math.cos(ang) * r, math.sin(ang) * r
            # земляные холмы — scaled rubble-меши с грунтовым видом вместо космических terrain-китов
            tk = 'rubble'
            tsc = rngw.uniform(5.5, 9.0)
            tsy = tsc * rngw.uniform(0.5, 0.9)
            tcol = {'center': [0, 0, 0], 'isTrigger': False, 'shape': 'ConvexMesh', 'showDebug': False}
            entities.append(attach_parent(ent('Terrain%d' % i, {
                'Collider': tcol,
                'MeshRenderer': mesh_ref('models/postapoc/%s.obj' % tk),
                'RigidBody': static_rb(),
}, (tx, height_at(tx, tz) - 0.3, tz), rngw.uniform(0, 360), (tsc, tsy, tsc)), grp_terrain['id']))

    # дороги: единый ленточный меш поверх рельефа, колеи/асфальт по материалу карты
    roads = layout.get('roads', [])
    if roads:
        import uuid as _uuid2
        rrel = 'models/roads_%s.obj' % mapid
        rout = os.path.join(CONTENT, rrel)
        write_roads_obj(rout, roads, height_at, width=layout.get('road_width', 4.6))
        rmeta = rout + '.meta'
        if not os.path.exists(rmeta):
            rid = str(_uuid2.uuid5(_uuid2.NAMESPACE_URL, 'exfil/' + rrel))
            with open(rmeta, 'w') as fh:
                json.dump({'centerOnLoad': False, 'id': rid, 'kind': 'mesh', 'version': 1}, fh, indent=1)
                fh.write(chr(10))
        rmat = layout.get('road_material', 'dirtroad')
        entities.append(attach_parent(ent('Roads', {'MeshRenderer': mesh_ref(rrel, rmat)}, (0, 0, 0), 0, (1, 1, 1)), grp_roads['id']))

    # ковёр травы: merged-меши по квадрантам — тысячи травинок ценой 4 сущностей
    if layout.get('grass_carpet', 0):
        import uuid as _uuid3
        total = layout['grass_carpet']
        for qi, (qx0, qz0, qx1, qz1) in enumerate(((-half, -half, 0, 0), (0, -half, half, 0), (-half, 0, 0, half), (0, 0, half, half))):
            grel = 'models/grass_%s_%d.obj' % (mapid, qi)
            gout = os.path.join(CONTENT, grel)
            write_grass_obj(gout, qx0 + 2, qz0 + 2, qx1 - 2, qz1 - 2, terrain_y, layout, total // 4, hash(mapid) + qi * 7, occ=occ)
            gmeta = gout + '.meta'
            if not os.path.exists(gmeta):
                gid = str(_uuid3.uuid5(_uuid3.NAMESPACE_URL, 'exfil/' + grel))
                with open(gmeta, 'w') as fh:
                    json.dump({'centerOnLoad': False, 'id': gid, 'kind': 'mesh', 'version': 1}, fh, indent=1)
                    fh.write(chr(10))
            entities.append(attach_parent(ent('GrassCarpet%d' % qi, {'MeshRenderer': mesh_ref(grel, 'grasswind')}, (0, 0, 0), 0, (1, 1, 1)), grp_grass['id']))

    # scatter: ковёр деталей — трава, камни, деревья, мусор. уважение к дорогам и зданиям
    avoid = [(b[1], b[2], 7) for b in layout['buildings']] + [(p[1], p[2], 3.5) for p in layout['props']]
    def road_dist_s(x, z):
        best = 1e9
        for seg in layout.get('roads', []):
            (x1, z1), (x2, z2) = seg[0], seg[1]
            dx, dz = x2 - x1, z2 - z1
            ln2 = dx * dx + dz * dz
            if ln2 < 1e-6: continue
            t = max(0, min(1, ((x - x1) * dx + (z - z1) * dz) / ln2))
            px2, pz2 = x1 + dx * t, z1 + dz * t
            best = min(best, math.hypot(x - px2, z - pz2))
        return best
    def scatter_ok(x, z, road_margin=3.6, rad=0.8):
        if abs(x) > half - 3.5 or abs(z) > half - 3.5: return False
        if road_dist_s(x, z) < road_margin: return False
        hit, _ = occ.overlaps(x, z, rad, rad, 0.0, tags=('building', 'door_apron', 'prop', 'canopy', 'spawn', 'extract'), pad=0.4)
        if hit: return False
        return True

    WIND = {'enabled': True,
            'properties': {'amplitude': 2.2, 'speed': 1.0, 'phase': 0.0},
            'script': {'id': '4f260400-5ad1-4768-a381-3b319cb80e4d', 'path': 'game/scripts/env/windsway.lua'}}

    # 1) ковёр травы: пучки кластерами — шум решает где густо
    tufts = layout.get('scatter_tufts', 120)
    placed_t = 0
    attempts = 0
    while placed_t < tufts and attempts < tufts * 5:
        attempts += 1
        sx = rngw.uniform(-half + 3, half - 3)
        sz = rngw.uniform(-half + 3, half - 3)
        # кластерность: пропускаем точки где шум низкий — трава растёт пятнами
        if _vnoise(sx * 0.06, sz * 0.06, seed=21) < 0.42:
            continue
        if not scatter_ok(sx, sz, road_margin=2.6):
            continue
        kind = 'grasstuft' if rngw.random() < 0.62 else 'grasstuft_dry'
        tsc = rngw.uniform(0.75, 1.25)
        entities.append(attach_parent(ent('Tuft%d' % placed_t, {'MeshRenderer': mesh_ref('models/postapoc/%s.obj' % kind, 'grasswind')},
                            (sx, terrain_y(sx, sz) - 0.07, sz), rngw.uniform(0, 360), (tsc, tsc * rngw.uniform(0.85, 1.15), tsc)), grp_grass['id']))
        placed_t += 1

    # collision-scatter: меш + коллайдер по границам с учётом масштаба, без navsource (навмеш запечён без них)
    def scatter_solid(name, kit, x, z, rot, sc, yscale=None, trunk=False):
        mins, maxs = gltf_bounds(kit)
        sy = sc if yscale is None else yscale
        if trunk:
            # дерево: коллайдер только ствола — тонкий столб, крона не блокирует
            he = [0.22 * sc, (maxs[1] - mins[1]) / 2 * sy, 0.22 * sc]
            ctr = [(maxs[0] + mins[0]) / 2 * sc, (maxs[1] + mins[1]) / 2 * sy, (maxs[2] + mins[2]) / 2 * sc]
        else:
            he = [(maxs[i] - mins[i]) / 2 * (sc if i != 1 else sy) for i in range(3)]
            ctr = [(maxs[i] + mins[i]) / 2 * (sc if i != 1 else sy) for i in range(3)]
        return ent(name, {
            'Collider': box_collider(he[0], he[1], he[2], ctr),
            'MeshRenderer': mesh_ref(kit),
            'RigidBody': static_rb(),
        }, (x, ground_y(x, z, max(he[0], he[2]) * 2) - mins[1] * sy, z), rot, (sc, sy, sc))

    # учёт занятых scatter-позиций — объекты не пересекаются друг с другом
    scat_taken = []
    def scat_free(x, z, rad):
        for tx, tz, tr in scat_taken:
            if (x - tx) ** 2 + (z - tz) ** 2 < (rad + tr) ** 2:
                return False
        return True

    # 2) камни-меши вместо кубов
    for i in range(layout.get('scatter_stones', 40)):
        for _try in range(6):
            sx = rngw.uniform(-half + 3, half - 3)
            sz = rngw.uniform(-half + 3, half - 3)
            if scatter_ok(sx, sz): break
        else:
            continue
        sk = rngw.choice(['stone1', 'stone2', 'stone3'])
        ssc = rngw.uniform(0.6, 1.6)
        if not scat_free(sx, sz, 1.4 * ssc): continue
        scat_taken.append((sx, sz, 1.4 * ssc))
        entities.append(attach_parent(scatter_solid('ScStone%d' % i, 'models/postapoc/%s.obj' % sk,
                            sx, sz, rngw.uniform(0, 360), ssc, yscale=ssc * rngw.uniform(0.7, 1.1)), grp_debris['id']))

    # 3) деревья: крупные деревья из нового пака по окраинам и полянам
    for i in range(layout.get('scatter_trees', 46)):
        for _try in range(8):
            ang = rngw.uniform(0, 6.283)
            rr = rngw.uniform(0.32, 0.95) * half
            sx, sz = math.cos(ang) * rr, math.sin(ang) * rr
            if scatter_ok(sx, sz, road_margin=4.2): break
        else:
            continue
        if not scat_free(sx, sz, 3.2): continue
        scat_taken.append((sx, sz, 3.2))
        if tree_keys:
            tk = tree_keys[rngw.randrange(len(tree_keys))]
            tsc = rngw.uniform(1.35, 1.95)
            entities.append(attach_parent(pack_entity('ScTree%d' % i, tk, (sx, terrain_y(sx, sz) - 0.30, sz),
                                        rngw.uniform(0, 360), tsc, collider='trunk'), grp_trees['id']))
        else:
            tk = rngw.choice(['pine', 'pine2', 'pine3'])
            tsc = rngw.uniform(1.15, 1.55)
            entities.append(attach_parent(scatter_solid('ScTree%d' % i, 'models/postapoc/%s.obj' % tk,
                                sx, sz, rngw.uniform(0, 360), tsc, trunk=True), grp_trees['id']))

    # 4) мусор и следы цивилизации: бочки, пни, поваленные стволы, покрышки
    for i in range(layout.get('scatter_junk', 34)):
        for _try in range(6):
            sx = rngw.uniform(-half + 3, half - 3)
            sz = rngw.uniform(-half + 3, half - 3)
            if scatter_ok(sx, sz): break
        else:
            continue
        jk = rngw.choice(['barrel', 'barrel2', 'stump', 'logfallen', 'tire_pile', 'pallet', 'rubble'])
        if not scat_free(sx, sz, 1.1): continue
        scat_taken.append((sx, sz, 1.1))
        entities.append(attach_parent(scatter_solid('ScJunk%d' % i, 'models/postapoc/%s.obj' % jk,
                            sx, sz, rngw.uniform(0, 360), 1.0), grp_debris['id']))

    # 5) кусты нового пака (заземлены на склон, ветер через TreeWind.hlsl)
    if bush_keys:
        for i in range(layout.get('scatter', 0)):
            for _try in range(6):
                sx = rngw.uniform(-half + 3, half - 3)
                sz = rngw.uniform(-half + 3, half - 3)
                if scatter_ok(sx, sz): break
            else:
                continue
            bk = bush_keys[rngw.randrange(len(bush_keys))]
            bsc = rngw.uniform(0.20, 0.34)
            entities.append(attach_parent(pack_entity('ScBush%d' % i, bk, (sx, terrain_y(sx, sz) - 0.14, sz), rngw.uniform(0, 360), bsc, collider='none'), grp_bushes['id']))

    # === лесной пояс-завеса: мир НЕ обрывается за игровой зоной ===
    # три ряда деревьев за невидимыми стенами (чисто визуальные, без коллайдеров —
    # игрок физически не может туда добраться) + перьевые группы внутри карты,
    # чтобы лес "заходил" в игровую зону и граница растворялась.
    # фон — поднимающиеся холмы терраина, дождь/туман добивает глубину.
    if tree_keys and layout.get('forest_belt', True):
        margin = layout.get('terrain_margin', 60.0)
        belt_count = 0
        # (отступ за стену, шаг вдоль неё, диапазон масштаба)
        rows = layout.get('forest_rows', [(5.0, 9.0, (1.45, 1.90)), (13.0, 11.0, (1.60, 2.10)), (22.0, 14.5, (1.75, 2.30))])
        span = half + margin * 0.55  # пояс покрывает и углы
        for off, spacing, scr in rows:
            for side in range(4):
                t = -span
                while t < span:
                    t += spacing * rngw.uniform(0.75, 1.25)
                    jx = rngw.uniform(-spacing * 0.3, spacing * 0.3)
                    jo = rngw.uniform(-1.2, 1.8)
                    if side == 0: bx, bz = t + jx, -half - off - jo
                    elif side == 1: bx, bz = t + jx, half + off + jo
                    elif side == 2: bx, bz = -half - off - jo, t + jx
                    else: bx, bz = half + off + jo, t + jx
                    tk = tree_keys[rngw.randrange(len(tree_keys))]
                    tsc = rngw.uniform(*scr)
                    entities.append(attach_parent(pack_entity('Belt%d' % belt_count, tk,
                                                (bx, terrain_y(bx, bz) - 0.35, bz),
                                                rngw.uniform(0, 360), tsc, collider='none'), grp_belt['id']))
                    belt_count += 1
                    # подлесок между стволами — кусты того же пака
                    if bush_keys and rngw.random() < 0.45:
                        bk = bush_keys[rngw.randrange(len(bush_keys))]
                        bx2, bz2 = bx + rngw.uniform(-2, 2), bz + rngw.uniform(-2, 2)
                        entities.append(attach_parent(pack_entity('BeltB%d' % belt_count, bk,
                                                    (bx2, terrain_y(bx2, bz2) - 0.18, bz2),
                                                    rngw.uniform(0, 360), rngw.uniform(0.95, 1.55), collider='none'), grp_belt['id']))
                        belt_count += 1
        # перьевая растительность ВНУТРИ: группы деревьев у краёв игровой зоны
        feather = layout.get('forest_feather', 16)
        treeroads = layout.get('roads', [])
        def road_dist_f(x, z):
            best = 1e9
            for seg in treeroads:
                (x1, z1), (x2, z2) = seg[0], seg[1]
                dx, dz = x2 - x1, z2 - z1
                ln2 = dx * dx + dz * dz
                if ln2 < 1e-6: continue
                tt = max(0, min(1, ((x - x1) * dx + (z - z1) * dz) / ln2))
                px2, pz2 = x1 + dx * tt, z1 + dz * tt
                best = min(best, math.hypot(x - px2, z - pz2))
            return best
        for i in range(feather):
            side = i % 4
            along = rngw.uniform(-half + 8, half - 8)
            depth = rngw.uniform(3.0, 10.0)
            if side == 0: fx, fz = along, -half + depth
            elif side == 1: fx, fz = along, half - depth
            elif side == 2: fx, fz = -half + depth, along
            else: fx, fz = half - depth, along
            if road_dist_f(fx, fz) < 5.0:
                continue
            for c in range(rngw.randrange(2, 4)):
                cx = fx + rngw.uniform(-3.5, 3.5)
                cz = fz + rngw.uniform(-3.5, 3.5)
                if max(abs(cx), abs(cz)) > half - 2.0 or road_dist_f(cx, cz) < 4.0:
                    continue
                if occ.overlaps(cx, cz, 0.8, 0.8, 0.0, tags=('building', 'door_apron', 'prop', 'canopy', 'spawn', 'extract'), pad=0.6)[0]:
                    continue
                tk = tree_keys[rngw.randrange(len(tree_keys))]
                entities.append(attach_parent(pack_entity('Feather%d_%d' % (i, c), tk,
                                            (cx, terrain_y(cx, cz) - 0.30, cz),
                                            rngw.uniform(0, 360), rngw.uniform(1.35, 1.90), collider='trunk'), grp_belt['id']))
                occ.add_obb(cx, cz, 0.5, 0.5, 0.0, 'prop', 'Feather%d_%d' % (i, c))

    # === макро-леса внутри карты (forest_zones): обширные рощи из крупных деревьев нового пака ===
    fz_idx = 0
    for fzx, fzz, rx, rz, fcount in layout.get('forest_zones', []):
        placed_fz = 0
        tries_fz = 0
        while placed_fz < fcount and tries_fz < fcount * 8:
            tries_fz += 1
            ang = rngw.uniform(0, 6.283)
            rr = math.sqrt(rngw.random())
            tx = fzx + math.cos(ang) * rx * rr
            tz = fzz + math.sin(ang) * rz * rr
            if not scatter_ok(tx, tz, road_margin=4.2, rad=1.4):
                continue
            if not scat_free(tx, tz, 3.6):
                continue
            scat_taken.append((tx, tz, 3.6))
            if tree_keys:
                tk = tree_keys[rngw.randrange(len(tree_keys))]
                tsc = rngw.uniform(1.40, 2.10)
                entities.append(attach_parent(pack_entity('FZoneT%d' % fz_idx, tk, (tx, terrain_y(tx, tz) - 0.32, tz), rngw.uniform(0, 360), tsc, collider='trunk'), grp_trees['id']))
            else:
                pk = rngw.choice(['pine', 'pine2', 'pine3'])
                tsc = rngw.uniform(1.15, 1.55)
                entities.append(attach_parent(scatter_solid('FZoneP%d' % fz_idx, 'models/postapoc/%s.obj' % pk, tx, tz, rngw.uniform(0, 360), tsc, trunk=True), grp_trees['id']))
            occ.add_obb(tx, tz, 0.6, 0.6, 0.0, 'prop', 'FZone%d' % fz_idx)
            # подлесок рядом со стволом
            if bush_keys and rngw.random() < 0.40:
                bx2 = tx + rngw.uniform(-1.8, 1.8)
                bz2 = tz + rngw.uniform(-1.8, 1.8)
                if scatter_ok(bx2, bz2, road_margin=3.5, rad=0.6):
                    bk = bush_keys[rngw.randrange(len(bush_keys))]
                    entities.append(attach_parent(pack_entity('FZoneB%d' % fz_idx, bk, (bx2, terrain_y(bx2, bz2) - 0.14, bz2), rngw.uniform(0, 360), rngw.uniform(0.90, 1.40), collider='none'), grp_bushes['id']))
            fz_idx += 1
            placed_fz += 1

    # === заграждения на выездах: дороги уходят за периметр (мир продолжается),
    # но проезд физически перекрыт — оправдание невидимой стены в стиле Таркова ===
    if tree_keys or True:
        halfv = half
        rb_idx = 0
        for seg in layout.get('roads', []):
            (x1, z1), (x2, z2) = seg[0], seg[1]
            dx, dz = x2 - x1, z2 - z1
            ln = math.hypot(dx, dz)
            if ln < 1e-4:
                continue
            ux, uz = dx / ln, dz / ln
            crossings = []
            for wall_pos, axis in ((halfv, 0), (-halfv, 0), (halfv, 1), (-halfv, 1)):
                # пересечение с плоскостью x=±half или z=±half внутри сегмента
                if axis == 0 and abs(ux) > 1e-4:
                    tt = (wall_pos - x1) / ux if ux != 0 else -1
                elif axis == 1 and abs(uz) > 1e-4:
                    tt = (wall_pos - z1) / uz if uz != 0 else -1
                else:
                    continue
                if 0 <= tt <= ln:
                    cx = x1 + ux * tt
                    cz = z1 + uz * tt
                    # чуть внутрь от стены — заграждение на игровой территории
                    cx -= ux * 2.2
                    cz -= uz * 2.2
                    crossings.append((cx, cz, math.degrees(math.atan2(ux, uz))))
            for cx, cz, rdeg in crossings:
                rw = layout.get('road_width', 4.6) + 3.0
                style = layout.get('roadblock_style', 'military')
                y0 = ground_y(cx, cz, 2.0)
                # поперёк дороги: локальная ось x перпендикулярна направлению
                pxv, pzv = uz, -ux
                if style == 'military' and 'fence/jersey_barrier' in PACKS or 'gas/jersey_barrier' in PACKS:
                    jb = 'gas/jersey_barrier' if 'gas/jersey_barrier' in PACKS else None
                    if jb:
                        nb = int(rw / 2.6) + 1
                        for b in range(nb):
                            bo = (b - (nb - 1) / 2) * 2.5
                            entities.append(attach_parent(pack_entity('RB%d_%d' % (rb_idx, b), jb,
                                                        (cx + pxv * bo, ground_y(cx + pxv * bo, cz + pzv * bo, 1.2), cz + pzv * bo),
                                                        rdeg + rngw.uniform(-8, 8), 1.0, collider='box'), grp_roads['id']))
                        rb_idx += 1
                # ёжи/конусы по краям + поваленное дерево как визуальная мотивировка
                for side_s in (-1, 1):
                    ex = cx + pxv * rw * 0.5 * side_s
                    ez = cz + pzv * rw * 0.5 * side_s
                    if 'gas/traffic_cone' in PACKS and rngw.random() < 0.8:
                        entities.append(attach_parent(pack_entity('RBcone%d_%d' % (rb_idx, side_s), 'gas/traffic_cone',
                                                    (ex - ux * 1.5, ground_y(ex, ez, 0.4), ez - uz * 1.5),
                                                    rngw.uniform(0, 360), 1.0, collider='none'), grp_roads['id']))
                rb_idx += 1

    # атмосферные эмиттеры: наземный туман + дымовые колонны
    import random as _rnd
    rng = _rnd.Random(mapid + '_fx')
    for i in range(layout.get('fogpatches', 16)):
        fx = rng.uniform(-half + 9, half - 9)
        fz = rng.uniform(-half + 9, half - 9)
        entities.append(attach_parent(particle_emitter('FogPatch%d' % i, 'fogpatch', (fx, height_at(fx, fz) + 0.5, fz), seed=100 + i * 37), grp_part['id']))
    for i, (sx, sz) in enumerate(layout.get('smoke', [])):
        entities.append(attach_parent(particle_emitter('Smoke%d' % i, 'smokecolumn', (sx, height_at(sx, sz) + 0.3, sz), seed=300 + i * 51), grp_part['id']))

    # лут-контейнеры
    for i, (ctype, dname, x, z) in enumerate(layout['loot']):
        hit, cname = occ.overlaps(x, z, 0.6, 0.5, (i * 67) % 360, tags=('building', 'door_apron', 'prop'), pad=0.05)
        if hit:
            print('[GENMAP WARN] skipped overlapping Loot%d (%s @ %.1f,%.1f) -> %s' % (i, ctype, x, z, cname))
            authored_skips += 1
            continue
        entities.append(attach_parent(loot_container('Loot%d' % i, ctype, dname, (x, height_at(x, z), z), (i * 67) % 360), grp_loot['id']))
        occ.add_obb(x, z, 0.6, 0.5, (i * 67) % 360, 'prop', 'Loot%d' % i)

    # === RE-интерьеры: многокомнатные помещения глубоко под картой, двери вровень с фасадом ===
    DOOR_SCRIPT_UUID = 'bb4bbc98-3137-427d-b3b6-f75dc75b3659'
    map_label = 'Завод' if mapid == 'zavod' else 'Застава'
    for ii, entry in enumerate(layout.get('interiors', [])):
        bidx, loottype = entry[0], entry[1]
        int_title = entry[2] if len(entry) >= 3 else ('Помещение %d' % (ii + 1))
        int_district = entry[3] if len(entry) >= 4 else map_label
        if bidx >= len(layout['buildings']):
            continue
        kit, bx, bz, brot, bsc = layout['buildings'][bidx]
        by = height_at(bx, bz)
        if kit in DOOR_ANCHORS:
            lx, lz = DOOR_ANCHORS[kit]
            lx, lz = lx * bsc, lz * bsc
            th = math.radians(brot)
            ct, st = math.cos(th), math.sin(th)
            ox = lx * ct + lz * st
            oz = -lx * st + lz * ct
            # наружная нормаль фасада — повёрнутый локальный +z
            nx, nz = st, ct
            protrude = 0.05  # вровень с фасадом здания (без парящей двери)
            dox, doz = bx + ox + nx * protrude, bz + oz + nz * protrude
            dooryaw = brot % 360
        else:
            dl = max(1e-4, (bx*bx + bz*bz) ** 0.5)
            dx, dz = -bx / dl, -bz / dl
            hx, hz = kit_half_xz(kit, bsc)
            door_dist = hx * abs(dx) + hz * abs(dz) + 0.1
            dox, doz = bx + dx * door_dist, bz + dz * door_dist
            dooryaw = math.degrees(math.atan2(dx, dz))
            nx, nz = dx, dz

        ix = ii * 45.0 + 350.0   # интерьеры далеко в стороне и глубоко: (350.., -80, 0)
        iy = -80.0
        grp_int = group_entity('Interior_%d_%s' % (ii, int_title), grp_ints['id'])
        entities.append(grp_int)
        half_d, spawn_z = build_interior(ii, kit, loottype, ix, iy, mats, entities, parent_id=grp_int['id'])

        # --- наружная дверь на фасаде здания ---
        # Коллайдер чуть выступает вперёд (+0.08) относительно стены, чтобы рейкаст E всегда бил в дверь.
        indoor = ent('Door%d_in' % ii, {
            'Collider': box_collider(0.62, 1.12, 0.14, (0, 1.08, 0.08)),
            'MeshRenderer': mesh_ref('models/postapoc/doorpanel.obj'),
            'RigidBody': static_rb(),
        }, (dox, by, doz), dooryaw, (1, 1, 1))
        indoor['components']['Script'] = {
            'enabled': True,
            'properties': {
                'targetX': ix, 'targetY': iy + 0.95, 'targetZ': spawn_z,
                'targetYaw': 180.0,
                'destTitle': int_title.upper(),
                'destSub': int_district.upper(),
                'destKind': 'interior',
                'promptName': 'Войти: ' + int_title,
            },
            'script': {'id': DOOR_SCRIPT_UUID, 'path': 'game/scripts/world/door.lua'},
        }
        entities.append(attach_parent(indoor, grp_int['id']))

        # --- дверь выхода внутри комнаты (на южной стене) ---
        fnx = math.sin(math.radians(dooryaw))
        fnz = math.cos(math.radians(dooryaw))
        outx, outz = dox + fnx * 1.8, doz + fnz * 1.8
        outdoor = ent('Door%d_out' % ii, {
            'Collider': box_collider(0.62, 1.12, 0.14, (0, 1.08, 0)),
            'MeshRenderer': mesh_ref('models/postapoc/doorpanel.obj'),
            'RigidBody': static_rb(),
        }, (ix, iy, half_d - 0.25), 0, (1, 1, 1))
        outdoor['components']['Script'] = {
            'enabled': True,
            'properties': {
                'targetX': outx, 'targetY': round(height_at(outx, outz) + 0.95, 3), 'targetZ': outz,
                'targetYaw': dooryaw,
                'destTitle': int_district.upper(),
                'destSub': map_label.upper(),
                'destKind': 'zone',
                'promptName': 'Выйти: ' + int_district,
            },
            'script': {'id': DOOR_SCRIPT_UUID, 'path': 'game/scripts/world/door.lua'},
        }
        entities.append(attach_parent(outdoor, grp_int['id']))

    entities.append(attach_parent(anim_warmup(), grp_play['id']))

    # солдаты: (x, z, archetype, patrolRadius, difficulty)
    for i, (x, z, archetype, patrol, difficulty) in enumerate(layout['soldiers']):
        hit, cname = occ.overlaps(x, z, 0.45, 0.45, 0.0, tags=('building', 'prop'), pad=0.2)
        if hit:
            print('[GENMAP WARN] Soldier%d (@ %.1f,%.1f) overlaps %s' % (i, x, z, cname))
            authored_skips += 1
        entities.append(attach_parent(soldier('Soldier%d' % i, (x, height_at(x, z), z), (i * 53) % 360, archetype, patrol, difficulty), grp_enemies['id']))

    # игрок + камера
    ps = layout['player_spawn']
    p = player((ps[0], height_at(ps[0], ps[2]) + ps[1], ps[2]), layout.get('player_yaw', 0))
    entities.append(attach_parent(p, grp_play['id']))
    eye = {'components': {
        'AudioListener': {'enabled': True},
        'Camera': {'farPlane': 420.0, 'fovY': 1.2217, 'nearPlane': 0.08},
        'Transform': {'position': [0, 0.7, 0], 'rotation': [0,0,0,1], 'scale': [1,1,1]}},
        'id': str(uuid.uuid4()), 'name': 'Eye', 'parent': p['id'], 'tags': []}
    entities.append(eye)
    p['tags'] = ['Player']

    # конфигуратор рейда
    entities.append(attach_parent(ent('RaidSetup', {
        'Script': {'enabled': True, 'properties': {'mapId': mapid}, 'script': ref(SETUP_SCRIPT)},
    }), grp_play['id']))

    # маркеры эвакуации
    import json as _json
    maps = _json.load(open(os.path.join(CONTENT, 'shared', 'maps.lua'), encoding='utf-8')) if False else None
    # читаем экстракты из maps.lua простым парсингом — они заданы в лейауте реестра; проще: зашить в layout
    for i, ex in enumerate(layout['extracts']):
        if sb and math.hypot(ex[0] - sb[0], ex[1] - sb[1]) < 8.0:
            continue
        entities.extend(attach_parent(extract_marker('Extract%d' % i, ex[0], ex[1], height_at), grp_extracts['id']))

    # свет
    for i, (x, z, h) in enumerate(layout.get('lights', [])):
        entities.append(attach_parent(point_light('Lamp%d' % i, (x, h, z), [1.0, 0.9, 0.7], 2.5, 14.0), grp_light['id']))

    # navmesh-регион: uuid из meta если уже запечён, иначе свежий
    navpath = 'scenes/%s.NavMesh.navmesh' % mapid
    navfile = os.path.join(CONTENT, navpath)
    navmeta = navfile + '.meta'
    if os.path.exists(navmeta):
        navid = json.load(open(navmeta, encoding='utf-8'))['id']
    else:
        navid = str(uuid.uuid4())
        json.dump({'id': navid, 'kind': 'navMesh', 'version': 1}, open(navmeta, 'w', encoding='utf-8'), indent=1)
    navent = ent('NavMesh', {
        'NavigationRegion': {
            'agentClimb': 0.4, 'agentHeight': 1.8, 'agentRadius': 0.35, 'agentSlope': 45.0,
            'cellHeight': 0.2, 'cellSize': 0.3,
            'halfExtents': [half, 12.0, half],
            'navMesh': {'id': navid, 'path': 'game/' + navpath},
        },
    }, (0, 4, 0))
    # uuid сущности ДЕТЕРМИНИРОВАН: bake в .navmesh хранит owner=entity uuid,
    # иначе каждая регенерация инвалидирует запечённый навмеш
    navent['id'] = str(uuid.uuid5(uuid.NAMESPACE_URL, 'exfil.navmesh.' + mapid))
    entities.append(attach_parent(navent, grp_play['id']))
    print('%s: authored_skips=%d' % (mapid, authored_skips))

    sky = layout.get('skyColor', [0.10, 0.13, 0.22])
    return {
        'activeCamera': None,
        'directionalLight': None,
        'entities': entities,
        'environment': {
            'skybox': None,
            'yawRadians': 0.0,
            'brightness': 1.0,
            'tint': [1.0, 1.0, 1.0],
            'fallbackColor': sky,
        },
        'version': 1,
    }

def main():
    sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
    from genmap_layouts import ZASTAVA, ZAVOD
    # экстракты из реестра карт (единый источник правды — maps.lua); парсим грубо
    import re
    mapsrc = open(os.path.join(CONTENT, 'shared', 'maps.lua'), encoding='utf-8').read()
    def extracts_of(mid):
        # блок карты обрезаем по её закрывающей скобке — иначе хватаем экстракты СЛЕДУЮЩИХ карт реестра
        block = mapsrc.split('%s = {' % mid)[1].split('\n    },')[0]
        return [(float(m.group(1)), float(m.group(2))) for m in re.finditer(r'x = (-?[\d.]+), z = (-?[\d.]+)', block)]
    for mapid, layout in (('zastava', ZASTAVA), ('zavod', ZAVOD)):
        layout['extracts'] = extracts_of(mapid)
    which = sys.argv[1] if len(sys.argv) > 1 else 'all'
    targets = {'zastava': ZASTAVA, 'zavod': ZAVOD} if which == 'all' else {which: {'zastava': ZASTAVA, 'zavod': ZAVOD}[which]}
    for mapid, layout in targets.items():
        scene = build_scene(mapid, layout)
        out = os.path.join(CONTENT, 'scenes', '%s.scene.json' % mapid)
        json.dump(scene, open(out, 'w', encoding='utf-8'), indent=1)
        print('%s: %d entities -> %s' % (mapid, len(scene['entities']), out))

if __name__ == '__main__':
    main()
