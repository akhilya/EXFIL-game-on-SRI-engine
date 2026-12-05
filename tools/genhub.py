# genhub.py — процедурный генератор уютного убежища (Хаб) EXFIL.
# Использование: python tools/genhub.py
import json, os, sys, uuid

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))

from genmap import (
    CONTENT, CUBE, PACKS,
    ent, group_entity, attach_parent, cube_entity, kit_entity, pack_entity,
    point_light, particle_emitter, ref, mesh_ref, box_collider, static_rb,
)

LIGHTANIM_UUID = '5c927d8e-f415-4d16-b715-69840bf9a665'
PLAYER_SCRIPT = 'scripts/player/player_controller.lua'
RANGE_TARGET_SCRIPT = 'scripts/world/range_target.lua'


def anim_light(name, pos, color, intensity, rng, speed=2.4, depth=0.08, phase=0.0):
    pl = point_light(name, pos, color, intensity, rng)
    pl['components']['Script'] = {
        'enabled': True,
        'properties': {'mode': 'flicker', 'speed': speed, 'depth': depth, 'phase': phase},
        'script': {'id': LIGHTANIM_UUID, 'path': 'game/scripts/env/lightanim.lua'},
    }
    return pl


def station_cube(name, pos, scale, mat, rotdeg=0):
    e = cube_entity(name, pos, scale, rotdeg, mat)
    e['tags'] = ['Station']
    return e


def decor_box(name, pos, scale, mat, rotdeg=0):
    return ent(name, {'MeshRenderer': mesh_ref(CUBE, mat)}, pos, rotdeg, scale)


def range_target(name, x, z, dist_m, hp=60):
    e = ent(name, {
        'Collider': box_collider(0.42, 0.92, 0.14, (0, 0.92, 0)),
        'MeshRenderer': mesh_ref('models/postapoc/barrier.obj'),
        'RigidBody': static_rb(),
        'Script': {
            'enabled': True,
            'properties': {'targetName': name, 'distanceM': dist_m, 'hp': hp},
            'script': ref(RANGE_TARGET_SCRIPT),
        },
    }, (x, 0.0, z), 0, (0.45, 1.35, 0.45))
    return e


def build_hub():
    entities = []

    grp_arch = group_entity('Architecture')
    grp_lounge = group_entity('Lounge')
    grp_west = group_entity('WestWing_Arsenal')
    grp_east = group_entity('EastWing_Range')
    grp_light = group_entity('Lighting')
    grp_part = group_entity('Particles')
    grp_play = group_entity('Gameplay')
    entities.extend([grp_arch, grp_lounge, grp_west, grp_east, grp_light, grp_part, grp_play])

    # Мягкий фоновый свет
    entities.append({
        'components': {
            'DirectionalLight': {'color': [0.55, 0.48, 0.42], 'intensity': 0.28},
            'Transform': {'position': [0, 10, 0], 'rotation': [-0.4326, 0.4064, 0.0, 0.8048], 'scale': [1, 1, 1]},
        },
        'id': str(uuid.uuid4()), 'name': 'Sun', 'parent': grp_light['id'], 'tags': [],
    })

    # === Оболочка убежища 22 x 3.8 x 22 ===
    W, D, H = 22.0, 22.0, 3.8
    entities.append(attach_parent(cube_entity('Floor', (0, -0.5, 0), (W, 1.0, D), 0, 'concrete'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('Ceiling', (0, H + 0.15, 0), (W, 0.3, D), 0, 'concrete'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('WallN', (0, H / 2, -D / 2), (W, H, 0.4), 0, 'stone'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('WallS', (0, H / 2,  D / 2), (W, H, 0.4), 0, 'stone'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('WallW', (-W / 2, H / 2, 0), (0.4, H, D), 0, 'stone'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('WallE', ( W / 2, H / 2, 0), (0.4, H, D), 0, 'stone'), grp_arch['id']))

    # Потолочные балки и опорные колонны
    for bi, bz in enumerate((-7.5, -2.5, 2.5, 7.5)):
        entities.append(attach_parent(cube_entity('Beam%d' % bi, (0, H - 0.18, bz), (W - 0.6, 0.32, 0.36), 0, 'weapon_wood'), grp_arch['id']))
    for pi, (px, pz) in enumerate(((-4.5, -1.7), (-4.5, 1.7), (4.8, 3.5), (4.8, 6.5))):
        entities.append(attach_parent(cube_entity('Pillar%d' % pi, (px, H / 2, pz), (0.42, H, 0.42), 0, 'metal'), grp_arch['id']))

    # Деревянный настил / уютный пол в жилой зоне
    entities.append(attach_parent(decor_box('LoungeDeck', (-0.3, 0.015, 4.1), (7.8, 0.03, 11.4), 'weapon_wood'), grp_arch['id']))

    # === Перегородка Западного крыла (X = -4.5, широкий проход Z in [-1.7..+1.7]) ===
    entities.append(attach_parent(cube_entity('PartW_N', (-4.5, H / 2, -6.35), (0.3, H, 9.3), 0, 'stone'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('PartW_S', (-4.5, H / 2,  6.35), (0.3, H, 9.3), 0, 'stone'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('PartW_Top', (-4.5, H - 0.55, 0.0), (0.3, 1.1, 3.4), 0, 'stone'), grp_arch['id']))

    # === Перегородка Восточного тира (X = +4.8, широкий проход Z in [+3.5..+6.5]) ===
    entities.append(attach_parent(cube_entity('PartE_N', (4.8, H / 2, -3.75), (0.3, H, 14.5), 0, 'stone'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('PartE_S', (4.8, H / 2,  8.75), (0.3, H, 4.5), 0, 'stone'), grp_arch['id']))
    entities.append(attach_parent(cube_entity('PartE_Top', (4.8, H - 0.55, 5.0), (0.3, 1.1, 3.0), 0, 'stone'), grp_arch['id']))

    # === 1. ЦЕНТРАЛЬНАЯ ЖИЛАЯ ЗОНА ===
    # Буржуйка / тёплый очаг (-3.4, 2.8)
    entities.append(attach_parent(cube_entity('HearthBacking', (-4.15, 1.2, 2.8), (0.35, 2.4, 2.0), 0, 'stone'), grp_lounge['id']))
    entities.append(attach_parent(kit_entity('HearthStove', 'models/postapoc/barrel.obj', (-3.4, 0.0, 2.8), 0, 1.0), grp_lounge['id']))
    entities.append(attach_parent(particle_emitter('HearthFlame', 'fireflame', (-3.4, 0.72, 2.8), seed=101), grp_part['id']))
    entities.append(attach_parent(particle_emitter('HearthEmbers', 'fireembers', (-3.4, 0.95, 2.8), seed=102), grp_part['id']))
    entities.append(attach_parent(particle_emitter('HearthSmoke', 'smokecolumn', (-3.4, 1.15, 2.8), seed=103), grp_part['id']))
    entities.append(attach_parent(anim_light('LampHearth', (-3.0, 1.85, 2.8), [1.0, 0.56, 0.22], 3.4, 10.5, speed=6.5, depth=0.18, phase=0.4), grp_light['id']))
    entities.append(attach_parent(kit_entity('HearthWood', 'models/postapoc/logfallen.obj', (-3.4, 0.0, 1.4), 25, 0.55), grp_lounge['id']))
    entities.append(attach_parent(kit_entity('HearthPallet', 'models/postapoc/pallet.obj', (-3.5, 0.0, 4.2), 10, 0.85), grp_lounge['id']))
    entities.append(attach_parent(pack_entity('LoungeBench', 'gas/bench', (-1.5, 0.0, 3.8), -75, 1.0, collider='box'), grp_lounge['id']))

    # Медпункт (StationMed)
    med_st = station_cube('StationMed', (-3.4, 0.45, 6.2), (1.3, 0.9, 0.9), 'concrete', 0)
    entities.append(attach_parent(med_st, grp_lounge['id']))
    entities.append(attach_parent(pack_entity('MedChest', 'gas/ice_chest', (-3.4, 0.90, 6.2), 90, 0.9, collider='none'), grp_lounge['id']))
    entities.append(attach_parent(anim_light('LampMed', (-3.1, 2.6, 6.2), [1.0, 0.84, 0.58], 1.7, 7.5, speed=2.0, depth=0.06, phase=1.2), grp_light['id']))

    # Уголок с радио и столиком отдыха (StationRadio)
    entities.append(attach_parent(station_cube('StationRadio', (3.1, 0.45, 6.0), (1.4, 0.9, 1.0), 'weapon_wood', 0), grp_lounge['id']))
    entities.append(attach_parent(pack_entity('RadioBottles', 'street/bottles', (2.8, 0.90, 5.9), 20, 0.30, collider='none'), grp_lounge['id']))
    entities.append(attach_parent(pack_entity('RadioFlash', 'street/flashlight', (3.3, 0.90, 6.1), -35, 0.35, collider='none'), grp_lounge['id']))
    entities.append(attach_parent(anim_light('LampRadio', (2.8, 2.7, 5.8), [1.0, 0.78, 0.45], 2.0, 8.5, speed=2.2, depth=0.07, phase=2.1), grp_light['id']))

    # Уютная койка и спальник (StationBed) у южной стены гостиной
    entities.append(attach_parent(station_cube('StationBed', (-0.2, 0.28, 9.2), (2.25, 0.22, 1.12), 'weapon_wood', 0), grp_lounge['id']))
    for li, (lx, lz) in enumerate(((-1.26, 8.70), (0.86, 8.70), (-1.26, 9.70), (0.86, 9.70))):
        entities.append(attach_parent(decor_box('BedLeg%d' % li, (lx, 0.16, lz), (0.10, 0.32, 0.10), 'metal'), grp_lounge['id']))
    entities.append(attach_parent(decor_box('BedHeadboard', (-1.32, 0.48, 9.2), (0.12, 0.88, 1.16), 'weapon_wood'), grp_lounge['id']))
    entities.append(attach_parent(decor_box('BedFootboard', (0.92, 0.34, 9.2), (0.10, 0.56, 1.16), 'weapon_wood'), grp_lounge['id']))
    entities.append(attach_parent(decor_box('BedMattress', (-0.20, 0.48, 9.2), (2.08, 0.18, 1.02), 'concrete'), grp_lounge['id']))
    entities.append(attach_parent(decor_box('BedBlanket', (0.08, 0.60, 9.2), (1.48, 0.12, 1.06), 'grass'), grp_lounge['id']))
    entities.append(attach_parent(decor_box('BedCuff', (-0.56, 0.61, 9.2), (0.24, 0.14, 1.08), 'grassdry'), grp_lounge['id']))
    entities.append(attach_parent(decor_box('BedPillow', (-0.96, 0.62, 9.2), (0.42, 0.14, 0.72), 'concrete', 6), grp_lounge['id']))
    entities.append(attach_parent(decor_box('BedRug', (-0.2, 0.035, 8.0), (1.8, 0.025, 0.85), 'crate'), grp_lounge['id']))
    entities.append(attach_parent(kit_entity('BedNightstand', 'models/postapoc/crate_small.obj', (-1.85, 0.0, 9.35), 8, 0.75), grp_lounge['id']))
    entities.append(attach_parent(pack_entity('BedLantern', 'grave/lantern_grave', (-1.85, 0.68, 9.35), 15, 0.75, collider='none'), grp_lounge['id']))
    entities.append(attach_parent(anim_light('LampBed', (-1.5, 1.55, 9.0), [1.0, 0.68, 0.34], 2.0, 7.0, speed=3.0, depth=0.09, phase=0.8), grp_light['id']))

    # Стол планирования (StationDeploy) + северный выход-шлюз
    entities.append(attach_parent(station_cube('StationDeploy', (0.0, 0.48, -5.5), (2.2, 0.96, 1.2), 'weapon_wood', 0), grp_lounge['id']))
    entities.append(attach_parent(kit_entity('AirlockDoor', 'models/postapoc/doorpanel.obj', (0.0, 0.0, -10.72), 0, 1.15), grp_lounge['id']))
    entities.append(attach_parent(point_light('LampAirlock', (0.0, 2.6, -9.8), [0.35, 0.92, 0.48], 1.4, 6.0), grp_light['id']))
    entities.append(attach_parent(anim_light('LampDeploy', (0.0, 2.9, -5.5), [1.0, 0.80, 0.48], 2.5, 9.5, speed=2.8, depth=0.08, phase=0.9), grp_light['id']))

    # Терминал настроек (StationSettings) и паузы (StationPause у двери)
    entities.append(attach_parent(station_cube('StationSettings', (-2.8, 0.5, -9.4), (1.3, 1.0, 0.8), 'metal', 0), grp_lounge['id']))
    entities.append(attach_parent(station_cube('StationPause', (2.8, 0.5, -9.4), (1.1, 1.0, 0.8), 'metal', 0), grp_lounge['id']))

    # === 2. ТОРГОВЫЙ АВТОМАТ (StationVending) ===
    vending = pack_entity('StationVending', 'gas/vending_machine', (3.85, 0.0, 0.8), -90, 1.0, collider='box')
    vending['tags'] = ['Station']
    entities.append(attach_parent(vending, grp_lounge['id']))
    entities.append(attach_parent(pack_entity('VendingTrash', 'gas/trash_can', (3.85, 0.0, 2.1), 15, 1.0, collider='box'), grp_lounge['id']))
    entities.append(attach_parent(pack_entity('VendingBench', 'gas/bench', (3.65, 0.0, -1.2), -90, 1.0, collider='box'), grp_lounge['id']))
    entities.append(attach_parent(anim_light('LampVending', (2.8, 2.7, 0.8), [1.0, 0.82, 0.52], 2.2, 8.0, speed=3.5, depth=0.10, phase=1.7), grp_light['id']))

    # === 3. ЗАПАДНОЕ КРЫЛО: Хранилище, Верстак, Оружейник ===
    # Хранилище (StationStash)
    stash_st = ent('StationStash', {
        'Collider': box_collider(0.75, 0.65, 0.60, (0, 0.65, 0)),
        'MeshRenderer': mesh_ref('kits/spacebase/cargo_A/model.gltf'),
        'RigidBody': static_rb(),
    }, (-8.6, 0.0, 3.2), 20, (1.35, 1.35, 1.35))
    stash_st['tags'] = ['Station']
    entities.append(attach_parent(stash_st, grp_west['id']))
    entities.append(attach_parent(kit_entity('StashCrate1', 'models/postapoc/crate_big.obj', (-9.4, 0.0, 6.2), 12, 1.0), grp_west['id']))
    entities.append(attach_parent(kit_entity('StashCrate2', 'models/postapoc/crate_small.obj', (-7.2, 0.0, 6.6), -30, 1.0), grp_west['id']))
    entities.append(attach_parent(kit_entity('StashPallet', 'models/postapoc/pallet.obj', (-8.4, 0.0, 5.0), 0, 1.0), grp_west['id']))
    entities.append(attach_parent(anim_light('LampStash', (-7.6, 2.8, 3.8), [1.0, 0.76, 0.44], 2.3, 8.5, speed=2.6, depth=0.07, phase=2.4), grp_light['id']))

    # Верстак снаряжения (StationInventory)
    entities.append(attach_parent(station_cube('StationInventory', (-9.2, 0.48, -1.2), (1.2, 0.96, 2.4), 'weapon_wood', 0), grp_west['id']))
    entities.append(attach_parent(pack_entity('BenchHammer', 'street/hammer', (-9.1, 0.96, -0.7), 35, 0.40, collider='none'), grp_west['id']))
    entities.append(attach_parent(pack_entity('BenchCrowbar', 'street/crowbar', (-9.2, 0.96, -1.6), -20, 0.42, collider='none'), grp_west['id']))
    entities.append(attach_parent(pack_entity('BenchGasmask', 'street/gasmask', (-9.0, 0.96, -2.0), 65, 0.22, collider='none'), grp_west['id']))
    entities.append(attach_parent(anim_light('LampBench', (-7.8, 2.7, -1.2), [1.0, 0.82, 0.54], 2.2, 7.5, speed=2.0, depth=0.05, phase=0.2), grp_light['id']))

    # Оружейник (StationTrader)
    entities.append(attach_parent(station_cube('StationTrader', (-8.0, 0.50, -7.6), (2.4, 1.0, 1.1), 'crate', 0), grp_west['id']))
    entities.append(attach_parent(kit_entity('TraderCrate', 'models/postapoc/crate_big.obj', (-9.6, 0.0, -9.2), 18, 1.0), grp_west['id']))
    entities.append(attach_parent(pack_entity('TraderOil', 'gas/oil_cans', (-6.6, 0.0, -9.4), 0, 1.0, collider='box'), grp_west['id']))
    entities.append(attach_parent(pack_entity('TraderBoxes', 'gas/box_pile', (-9.5, 0.0, -5.8), 45, 1.0, collider='box'), grp_west['id']))
    entities.append(attach_parent(anim_light('LampTrader', (-7.8, 2.8, -6.8), [1.0, 0.75, 0.42], 2.5, 8.5, speed=3.0, depth=0.08, phase=1.5), grp_light['id']))

    # === 4. ВОСТОЧНОЕ КРЫЛО: СТРЕЛЬБИЩЕ ===
    # Стрелковый рубеж-стойка (Z = +3.0)
    entities.append(attach_parent(cube_entity('RangeCounter', (7.8, 0.51, 3.0), (5.6, 1.02, 0.65), 0, 'weapon_wood'), grp_east['id']))
    entities.append(attach_parent(station_cube('StationRangeReset', (5.45, 1.12, 3.0), (0.35, 0.22, 0.35), 'metal', 0), grp_east['id']))

    # Пулеулавливатель у северной стены (Z = -10.2)
    entities.append(attach_parent(kit_entity('RangeSandbags1', 'models/postapoc/sandbags.obj', (6.4, 0.0, -10.2), 0, 1.0), grp_east['id']))
    entities.append(attach_parent(kit_entity('RangeSandbags2', 'models/postapoc/sandbags.obj', (8.8, 0.0, -10.2), 0, 1.0), grp_east['id']))
    entities.append(attach_parent(kit_entity('RangeTires', 'models/postapoc/tire_pile.obj', (9.8, 0.0, -9.6), 25, 1.0), grp_east['id']))

    # 3 реактивные мишени на разных дистанциях (6м, 10м, 13м от рубежа)
    entities.append(attach_parent(range_target('RangeTarget1', 6.5, -2.2, 6, 50), grp_east['id']))
    entities.append(attach_parent(range_target('RangeTarget2', 8.1, -5.8, 10, 75), grp_east['id']))
    entities.append(attach_parent(range_target('RangeTarget3', 9.5, -8.8, 13, 100), grp_east['id']))

    # Освещение тира (чтобы мишени читались чётко)
    entities.append(attach_parent(anim_light('LampRange1', (7.6, 3.0, 3.2), [1.0, 0.84, 0.58], 2.3, 9.0, speed=2.0, depth=0.05, phase=0.7), grp_light['id']))
    entities.append(attach_parent(anim_light('LampRange2', (7.8, 3.0, -3.2), [1.0, 0.88, 0.70], 2.4, 9.5, speed=4.5, depth=0.09, phase=1.9), grp_light['id']))
    entities.append(attach_parent(anim_light('LampRange3', (8.2, 3.0, -8.4), [1.0, 0.88, 0.72], 2.4, 9.5, speed=3.2, depth=0.06, phase=2.9), grp_light['id']))

    # Центральный тёплый свет гостиной
    entities.append(attach_parent(anim_light('LampMain', (0.0, 3.1, 2.2), [1.0, 0.77, 0.45], 2.6, 11.5, speed=2.5, depth=0.07, phase=0.0), grp_light['id']))

    # Ненавязчивая пыль по объёму комнат убежища (без точечных скоплений)
    for si, (sname, sx, sy, sz) in enumerate((
        ('HubRoomDustLounge', 0.0, 1.65, 3.2),
        ('HubRoomDustDeploy', 0.0, 1.65, -5.5),
        ('HubRoomDustArsenal', -7.8, 1.65, -1.5),
        ('HubRoomDustRange', 7.6, 1.65, -2.5),
    )):
        entities.append(attach_parent(particle_emitter(sname, 'indoordust', (sx, sy, sz), seed=310 + si * 23), grp_part['id']))

    # === Игрок и камера ===
    p = ent('Player', {
        'Collider': {'center': [0.0, 0.0, 0.0], 'halfHeight': 0.55, 'isTrigger': False, 'radius': 0.35, 'shape': 'Capsule', 'showDebug': False},
        'RigidBody': {'friction': 0.5, 'mass': 80.0, 'motionType': 'Kinematic', 'restitution': 0.0},
        'Script': {'enabled': True, 'properties': {'mode': 'hub', 'startYawDeg': 0.0}, 'script': ref(PLAYER_SCRIPT)},
    }, (0.0, 0.92, 4.6), 0, (1, 1, 1))
    p['tags'] = ['Player']
    entities.append(attach_parent(p, grp_play['id']))

    eye = {
        'components': {
            'AudioListener': {'enabled': True},
            'Camera': {'farPlane': 120.0, 'fovY': 1.2217, 'nearPlane': 0.08},
            'Transform': {'position': [0, 0.7, 0], 'rotation': [0, 0, 0, 1], 'scale': [1, 1, 1]},
        },
        'id': str(uuid.uuid4()), 'name': 'Eye', 'parent': p['id'], 'tags': [],
    }
    entities.append(eye)

    return {
        'activeCamera': None,
        'directionalLight': None,
        'entities': entities,
        'environment': {
            'skybox': None,
            'yawRadians': 0.0,
            'brightness': 1.0,
            'tint': [1.0, 1.0, 1.0],
            'fallbackColor': [0.06, 0.05, 0.04],
        },
        'version': 1,
    }


def main():
    scene = build_hub()
    out = os.path.join(CONTENT, 'scenes', 'hub.scene.json')
    with open(out, 'w', encoding='utf-8') as fh:
        json.dump(scene, fh, indent=1)
    print('hub: %d entities -> %s' % (len(scene['entities']), out))


if __name__ == '__main__':
    main()
