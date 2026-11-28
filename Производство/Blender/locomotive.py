"""
Бронепоезд «Гвоздь» — локомотив. Хиро-ассет проекта.
Запуск:
  "C:\Program Files\Blender Foundation\Blender 5.3\blender.exe" -b --python locomotive.py
"""
import bpy
import bmesh
import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from lib_build import *  # noqa

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT_MODELS = os.path.join(ROOT, 'Godot', 'assets', 'models', 'train')
OUT_RENDER = os.path.join(ROOT, 'Производство', 'Рендеры', 'locomotive')

reset_scene()
P = palette()
C = new_collection('LOCOMOTIVE')

# ---------------------------------------------------------------------------
# Рама и ходовая
# ---------------------------------------------------------------------------
chassis = []
for side in (-1, 1):
    chassis.append(box('frame_beam', (17.4, 0.28, 0.55), (0, side * 1.18, 1.05),
                       bevel=0.02, material=P['steel_dark'], collection=C))
    chassis.append(box('frame_lip', (17.4, 0.10, 0.10), (0, side * 1.34, 1.30),
                       material=P['rust'], collection=C))
chassis.append(box('deck', (17.2, 2.95, 0.14), (0, 0, 1.42),
                   bevel=0.02, material=P['steel'], collection=C))
# Настил кабины и носа — отдельные листы с зазорами
for i in range(10):
    x = -7.8 + i * 1.7
    chassis.append(box(f'deck_plate_{i}', (1.5, 2.7, 0.035), (x, 0, 1.51),
                       bevel=0.008, material=P['steel_dark'], collection=C))

# Буферный брус и таранная рама
chassis.append(box('buffer_beam', (0.42, 3.20, 0.62), (8.62, 0, 1.18),
                   bevel=0.03, material=P['steel_dark'], collection=C))
# Клин тарана — ручная bmesh-геометрия
def wedge(name, x0, x1, width, z0, z1, mat_, coll, bevel=0.03):
    me = bpy.data.meshes.new(name)
    ob = bpy.data.objects.new(name, me)
    coll.objects.link(ob)
    bm = bmesh.new()
    w = width / 2
    v = [bm.verts.new(p) for p in [
        (x0, -w, z0), (x0, w, z0), (x0, -w, z1), (x0, w, z1),
        (x1, -w * 0.55, z0), (x1, w * 0.55, z0),
        (x1, -w * 0.55, z1 - 0.35), (x1, w * 0.55, z1 - 0.35)]]
    bm.faces.new((v[0], v[1], v[3], v[2]))
    bm.faces.new((v[4], v[6], v[7], v[5]))
    bm.faces.new((v[0], v[2], v[6], v[4]))
    bm.faces.new((v[1], v[5], v[7], v[3]))
    bm.faces.new((v[2], v[3], v[7], v[6]))
    bm.faces.new((v[0], v[4], v[5], v[1]))
    bm.normal_update()
    bm.to_mesh(me)
    bm.free()
    md = ob.modifiers.new('Bevel', 'BEVEL')
    md.width = bevel
    md.segments = 2
    set_material(ob, mat_)
    return ob

chassis.append(wedge('ram_plate', 8.58, 9.45, 3.0, 1.15, 2.15,
                     P['paint_rust'], C, 0.04))
# Горизонтальные рёбра тарана
for i, z in enumerate((1.35, 1.65, 1.95)):
    chassis.append(box(f'ram_rib_{i}', (0.95, 2.55, 0.06), (9.0, 0, z),
                       rot=(0, math.radians(-14), 0), material=P['steel'], collection=C))
chassis.append(box('ram_stripe', (0.18, 2.1, 0.16), (9.28, 0, 1.78),
                  rot=(0, math.radians(-14), 0), material=P['amber'], collection=C))
# Предупреждающие косые полосы на таране
for i in range(6):
    chassis.append(box(f'ram_hazard_{i}', (0.10, 0.34, 0.62),
                       (9.20, -1.1 + i * 0.44, 1.75),
                       rot=(0, math.radians(-14), math.radians(28)),
                       material=P['amber'] if i % 2 == 0 else P['black'], collection=C))

# Буферы и сцепка
for side in (-1, 1):
    chassis.append(cyl('buffer_stem', 0.10, 0.55, (8.85, side * 0.95, 1.20),
                       (0, math.radians(90), 0), verts=16, material=P['steel'], collection=C))
    chassis.append(cyl('buffer_head', 0.22, 0.10, (9.12, side * 0.95, 1.20),
                       (0, math.radians(90), 0), verts=20, material=P['steel_dark'], collection=C))
chassis.append(box('coupler_hook', (0.55, 0.18, 0.18), (9.05, 0, 0.95),
                   material=P['steel_dark'], collection=C))
chassis.append(box('coupler_pin', (0.12, 0.10, 0.32), (9.25, 0, 1.0),
                   material=P['steel'], collection=C))

# ---------------------------------------------------------------------------
# Топливный бак / бак воды на раме, воздушные резервуары
# ---------------------------------------------------------------------------
for side in (-1, 1):
    for i, x in enumerate((-5.4, -3.4)):
        chassis.append(cyl(f'air_tank_{side}_{i}', 0.22, 1.6, (x, side * 1.16, 0.78),
                           (0, math.radians(90), 0), verts=18,
                           material=P['steel'], collection=C))
        chassis.append(cyl(f'air_tank_cap_{side}_{i}', 0.10, 0.06,
                           (x + 0.83, side * 1.16, 0.78),
                           (0, math.radians(90), 0), verts=12,
                           material=P['brass'], collection=C))
# Топливный бак под кабиной
chassis.append(box('fuel_tank', (3.0, 2.2, 0.62), (-6.2, 0, 0.82),
                   bevel=0.06, material=P['paint_rust'], collection=C))
chassis.append(box('fuel_tank_strap', (0.08, 2.24, 0.66), (-5.5, 0, 0.82),
                   material=P['steel_dark'], collection=C))
chassis.append(box('fuel_tank_strap2', (0.08, 2.24, 0.66), (-6.9, 0, 0.82),
                   material=P['steel_dark'], collection=C))
chassis.append(cyl('fuel_cap', 0.09, 0.06, (-6.2, 0.6, 1.15), verts=12,
                   material=P['brass'], collection=C))

# ---------------------------------------------------------------------------
# Колёса, буксы, рессоры
# ---------------------------------------------------------------------------
wheels = []
axles = [4.2, 1.9, -0.4]
for side in (-1, 1):
    for i, x in enumerate(axles):
        wheels += wheel(f'wheel_{side}_{i}', (x, side * 1.33, 0.66), 0.66, 0.18,
                        P['steel_dark'], C, spokes=12)
        chassis.append(box(f'axlebox_{side}_{i}', (0.34, 0.26, 0.30),
                           (x, side * 1.33, 1.02), bevel=0.02,
                           material=P['steel'], collection=C))
        chassis.append(cyl(f'axlebox_bolt_{side}_{i}', 0.05, 0.06,
                           (x, side * 1.47, 1.02), (math.radians(90), 0, 0),
                           verts=8, material=P['brass'], collection=C))
    # Рессора над буксами
    chassis.append(box(f'spring_{side}', (3.6, 0.12, 0.08), (2.4, side * 1.34, 1.24),
                       bevel=0.02, material=P['rust'], collection=C))
    # Верхние бронещитки над колёсами — сегменты с зазором, чтобы читались колёса
    for i in range(7):
        x = -1.7 + i * 0.95
        chassis.append(box(f'wheel_skirt_{side}_{i}', (0.86, 0.07, 0.30),
                           (x, side * 1.46, 1.34), bevel=0.01,
                           material=P['paint'], collection=C))
        chassis.append(box(f'wheel_skirt_rust_{side}_{i}', (0.20, 0.075, 0.10),
                           (x + 0.25, side * 1.462, 1.25),
                           material=P['rust'], collection=C))

# Дышла между большими колёсами
for side in (-1, 1):
    chassis.append(box(f'side_rod_{side}', (4.9, 0.05, 0.07),
                       (1.9, side * 1.44, 0.62), material=P['steel'], collection=C))
    chassis.append(cyl(f'rod_pin_{side}', 0.055, 0.09,
                       (4.2, side * 1.44, 0.66), (math.radians(90), 0, 0),
                       verts=10, material=P['brass'], collection=C))
    # Паровая машина у передней оси
    chassis.append(box(f'steam_chest_{side}', (1.5, 0.34, 0.55),
                       (4.9, side * 1.34, 1.12), bevel=0.04,
                       material=P['steel_dark'], collection=C))
    chassis.append(cyl(f'steam_chest_cap_{side}', 0.26, 0.36,
                       (5.6, side * 1.34, 1.12), (0, math.radians(90), 0),
                       verts=16, material=P['steel'], collection=C))

# ---------------------------------------------------------------------------
# Корпус: котёл/капот, носовая часть
# ---------------------------------------------------------------------------
body = []
body.append(box('boiler', (8.9, 2.28, 1.72), (2.1, 0, 2.42),
                bevel=0.10, segments=3, material=P['paint'], collection=C))
body.append(box('boiler_top', (8.6, 1.8, 0.18), (2.1, 0, 3.30),
                bevel=0.05, material=P['paint'], collection=C))
# Панели на борту котла
for side in (-1, 1):
    for i in range(5):
        x = -1.7 + i * 1.55
        body.append(box(f'boiler_panel_{side}_{i}', (1.38, 0.06, 1.2),
                        (x, side * 1.135, 2.40), bevel=0.015,
                        material=P['paint'], collection=C))
        body.append(box(f'boiler_panel_rust_{side}_{i}', (0.5, 0.065, 0.16),
                        (x + 0.3, side * 1.138, 2.0),
                        material=P['rust'], collection=C))
    # Ряд заклёпок по нижней кромке
    body += rivet_row(f'rivet_low_{side}_', (6.1, side * 1.16, 1.72),
                      (-2.1, side * 1.16, 1.72), 26, 0.022,
                      P['steel'], C, normal='Y')
    body += rivet_row(f'rivet_high_{side}_', (6.1, side * 1.12, 3.16),
                      (-2.1, side * 1.12, 3.16), 26, 0.022,
                      P['steel'], C, normal='Y')

# Носовой скос
body.append(wedge('nose_slope', 6.55, 8.5, 2.5, 1.55, 3.2, P['paint'], C, 0.04))
body.append(box('nose_brow', (0.5, 2.6, 0.16), (7.6, 0, 3.12),
                rot=(0, math.radians(20), 0), material=P['steel'], collection=C))
# Решётка радиатора на носу: горизонтальные ламели вдоль Y, утопленные в скос
body.append(box('nose_grille_back', (0.12, 1.30, 0.92), (7.52, 0, 2.50),
                rot=(0, math.radians(20), 0), material=P['black'], collection=C))
for i in range(6):
    z = 2.12 + i * 0.15
    x = 6.55 + (3.2 - z) * 1.95 / 1.65 - 0.02
    body.append(box(f'nose_louver_{i}', (0.10, 1.24, 0.055),
                    (x, 0, z), rot=(0, math.radians(20), 0),
                    material=P['steel'], collection=C))
body.append(box('nose_grille_rim_top', (0.12, 1.42, 0.10), (7.36, 0, 3.06),
                rot=(0, math.radians(20), 0), material=P['steel_dark'], collection=C))
body.append(box('nose_grille_rim_bottom', (0.12, 1.42, 0.10), (7.74, 0, 1.94),
                rot=(0, math.radians(20), 0), material=P['steel_dark'], collection=C))
# Накладка на нос
body.append(box('nose_plate', (0.9, 1.4, 0.5), (7.85, 0, 2.6),
                rot=(0, math.radians(18), 0), material=P['paint_rust'], collection=C))
body.append(box('nose_number_plate', (0.35, 0.55, 0.35), (8.05, -0.55, 2.72),
                rot=(0, math.radians(18), 0), material=P['steel'], collection=C))

# Дымовая труба
body.append(cyl('stack_base', 0.34, 0.5, (4.7, 0, 3.55), verts=20,
                material=P['steel_dark'], collection=C))
body.append(cone('stack_flare', 0.30, 0.44, 0.55, (4.7, 0, 3.95), verts=20,
                 material=P['steel_dark'], collection=C))
body.append(cyl('stack_rim', 0.45, 0.09, (4.7, 0, 4.23), verts=20,
                material=P['rust'], collection=C))
body.append(cyl('stack_inner', 0.30, 0.04, (4.7, 0, 4.23), verts=20,
                material=P['black'], collection=C))
# Паровая будка
body.append(cyl('steam_dome', 0.52, 0.55, (1.6, 0, 3.45), verts=24,
                material=P['paint'], collection=C))
body.append(sphere('steam_dome_top', 0.52, (1.6, 0, 3.70), scale=(1, 1, 0.55),
                   material=P['paint'], collection=C))
body.append(cyl('steam_dome_band', 0.545, 0.06, (1.6, 0, 3.30), verts=24,
                material=P['brass'], collection=C))
# Песочница
body.append(box('sandbox', (0.75, 0.7, 0.45), (-0.4, 0, 3.46), bevel=0.06,
                material=P['paint'], collection=C))
body.append(cyl('sandbox_cap', 0.16, 0.08, (-0.4, 0, 3.70), verts=14,
                material=P['steel'], collection=C))
# Клапаны и свисток
body.append(cyl('whistle', 0.06, 0.4, (-1.5, 0.5, 3.55), verts=10,
                material=P['brass'], collection=C))
body.append(cyl('safety_valve', 0.09, 0.26, (-1.0, -0.55, 3.52), verts=12,
                material=P['brass'], collection=C))

# Трубы вдоль корпуса
for side in (-1, 1):
    body.append(pipe(f'pipe_main_{side}',
                     [(6.3, side * 1.04, 2.15), (2.0, side * 1.04, 2.12),
                      (-2.0, side * 1.04, 2.25), (-2.9, side * 0.95, 2.55)],
                     0.055, P['rust'], C))
    body.append(pipe(f'pipe_high_{side}',
                     [(5.2, side * 0.95, 3.30), (1.0, side * 0.95, 3.32),
                      (-1.4, side * 0.9, 3.30)], 0.035, P['brass'], C))
    body.append(cyl(f'pipe_joint_{side}', 0.075, 0.10, (2.0, side * 1.04, 2.13),
                    (math.radians(90), 0, 0), verts=12, material=P['brass'], collection=C))
    # Порывы/хомуты на трубах
    for x in (-1.5, 0.4, 3.4, 5.2):
        body.append(cyl(f'pipe_clamp_{side}_{x}', 0.07, 0.05,
                        (x, side * 1.04, 2.16), (math.radians(90), 0, 0),
                        verts=10, material=P['steel_dark'], collection=C))

# ---------------------------------------------------------------------------
# Кабина
# ---------------------------------------------------------------------------
cab = []
cab.append(box('cab_body', (4.6, 2.88, 2.55), (-5.35, 0, 2.85),
               bevel=0.07, segments=3, material=P['paint'], collection=C))
cab.append(box('cab_roof', (4.95, 3.05, 0.16), (-5.35, 0, 4.20),
              bevel=0.04, material=P['steel_dark'], collection=C))
cab.append(box('cab_roof_ridge', (4.6, 0.30, 0.07), (-5.35, 0, 4.29),
              material=P['steel_dark'], collection=C))
# Лобовые окна (в сторону носа, +X)
for side in (-1, 1):
    cab.append(box('windshield', (0.10, 1.05, 0.62), (-3.02, side * 0.65, 3.55),
                   bevel=0.02, material=P['glass'], collection=C))
    cab.append(box('windshield_frame', (0.14, 1.22, 0.78), (-3.00, side * 0.65, 3.55),
                   material=P['steel_dark'], collection=C))
    cab.append(box('windshield_glass', (0.12, 1.02, 0.58), (-2.985, side * 0.65, 3.55),
                   bevel=0.01, material=P['warm_glass'], collection=C))
# Боковые окна
for side in (-1, 1):
    for i, x in enumerate((-4.3, -5.55, -6.8)):
        cab.append(box(f'cab_window_frame_{side}_{i}', (1.0, 0.10, 0.72),
                       (x, side * 1.445, 3.45), material=P['steel_dark'], collection=C))
        cab.append(box(f'cab_window_{side}_{i}', (0.9, 0.11, 0.62),
                       (x, side * 1.448, 3.45), bevel=0.01,
                       material=P['warm_glass'] if i != 1 else P['glass'], collection=C))
        # Бронеставни, поднятые вверх
        cab.append(box(f'cab_visor_{side}_{i}', (1.0, 0.12, 0.20),
                       (x, side * 1.47, 3.86), rot=(math.radians(side * 24), 0, 0),
                       material=P['steel'], collection=C))
    # Дверь кабины
    cab.append(box(f'cab_door_{side}', (0.92, 0.06, 1.75),
                   (-6.55, side * 1.465, 2.55), bevel=0.01,
                   material=P['paint_rust'], collection=C))
    cab.append(box(f'cab_door_handle_{side}', (0.18, 0.06, 0.05),
                   (-6.30, side * 1.50, 2.45), material=P['brass'], collection=C))
    cab.append(box(f'cab_door_hinge_{side}_a', (0.07, 0.05, 0.12),
                   (-6.96, side * 1.50, 2.95), material=P['steel_dark'], collection=C))
    cab.append(box(f'cab_door_hinge_{side}_b', (0.07, 0.05, 0.12),
                   (-6.96, side * 1.50, 2.15), material=P['steel_dark'], collection=C))
# Тёплый свет из окон: имитация через небольшие светящиеся плоскости
for side in (-1, 1):
    cab.append(box(f'window_glow_{side}', (1.15, 0.02, 0.85),
                   (-4.3, side * 1.51, 3.45), material=P['warm_glass'], collection=C))
# Задняя дверь / переход в состав
cab.append(box('rear_door', (0.10, 1.0, 1.9), (-7.70, 0, 2.55),
               material=P['steel_dark'], collection=C))
cab.append(cyl('rear_light', 0.10, 0.08, (-7.74, 0.65, 3.55),
               (0, math.radians(90), 0), verts=12,
               material=P['red'], collection=C))
# Янтарная полоса-маркировка бункера
for side in (-1, 1):
    cab.append(box(f'marker_stripe_{side}', (3.2, 0.02, 0.10),
                   (-5.4, side * 1.475, 2.02), material=P['amber'], collection=C))
    cab.append(box(f'teal_tag_{side}', (0.45, 0.02, 0.26),
                   (-3.6, side * 1.478, 2.25), material=P['teal'], collection=C))
# Лестница на крышу сзади
cab += ladder('rear_ladder', (-7.35, -0.6, 1.95), 2.2, 0.42, mat_=P['steel_dark'], coll=C)
cab += ladder('front_ladder', (7.35, 0.95, 1.55), 1.45, 0.36, mat_=P['steel_dark'], coll=C)
# Ступени у двери
for side in (-1, 1):
    for i, z in enumerate((0.85, 1.10, 1.35)):
        cab.append(box(f'step_{side}_{i}', (0.55, 0.34, 0.05),
                       (-6.55, side * 1.65, z), material=P['steel'], collection=C))

# ---------------------------------------------------------------------------
# Крыша: вентиляция, поручни, антенна
# ---------------------------------------------------------------------------
roof = []
for x in (-3.6, -5.2, -6.7):
    roof.append(cyl(f'vent_{x}', 0.16, 0.34, (x, 0.9, 4.42), verts=14,
                    material=P['steel_dark'], collection=C))
# Поручни по краю кабины
for side in (-1, 1):
    roof.append(pipe(f'roof_rail_{side}',
                     [(7.1, side * 1.28, 3.40), (6.2, side * 1.28, 3.42),
                      (-2.9, side * 1.25, 3.42), (-7.6, side * 1.15, 4.20)],
                     0.03, P['steel'], C))
# Антенна
roof.append(cyl('antenna_base', 0.12, 0.22, (-6.4, 0.9, 4.40), verts=10,
                material=P['steel_dark'], collection=C))
roof.append(pipe('antenna', [(-6.4, 0.9, 4.5), (-6.55, 0.95, 6.0)], 0.018,
                 P['steel'], C))
# Прожектор на носу
body.append(box('headlamp_bracket', (0.34, 0.30, 0.34), (8.12, 0, 3.30),
                bevel=0.02, material=P['steel_dark'], collection=C))
body.append(cyl('headlamp_body', 0.27, 0.35, (8.28, 0, 3.55),
                (0, math.radians(90), 0), verts=20, material=P['steel_dark'], collection=C))
body.append(cyl('headlamp_lens', 0.22, 0.04, (8.47, 0, 3.55),
                (0, math.radians(90), 0), verts=20, material=P['amber'], collection=C))

# Грязь и заплаты
patches = []
random.seed(12)
for i in range(18):
    side = random.choice((-1, 1))
    x = random.uniform(-7.0, 6.4)
    z = random.uniform(1.8, 3.1)
    w = random.uniform(0.2, 0.65)
    h = random.uniform(0.08, 0.3)
    patches.append(box(f'rust_patch_{i}', (w, 0.015, h),
                       (x, side * 1.19, z), material=P['rust'], collection=C))
# Тёмные потёки под окнами и по швам панелей — читаемая «грязная» детализация
for side in (-1, 1):
    for i, x in enumerate((-4.3, -5.55, -6.8)):
        for k in range(3):
            patches.append(box(f'grime_win_{side}_{i}_{k}',
                               (0.05 + k * 0.03, 0.012, 0.35 + k * 0.18),
                               (x - 0.25 + k * 0.22, side * 1.462, 2.95),
                               material=P['steel_dark'], collection=C))
    for i in range(8):
        x = -1.9 + i * 1.15
        patches.append(box(f'grime_seam_{side}_{i}', (0.025, 0.012, 0.55),
                           (x, side * 1.142, 2.10),
                           material=P['steel_dark'], collection=C))
# Номерные таблички и трафаретные метки экипажа
for side in (-1, 1):
    patches.append(box(f'number_plate_{side}', (0.62, 0.03, 0.28),
                       (-4.0, side * 1.48, 2.55), bevel=0.005,
                       material=P['steel_dark'], collection=C))
    for k in range(3):
        patches.append(box(f'stencil_{side}_{k}', (0.12, 0.035, 0.16),
                           (-4.16 + k * 0.16, side * 1.485, 2.55),
                           material=P['white'], collection=C))
    patches.append(box(f'crew_tag_{side}', (0.30, 0.03, 0.12),
                       (-6.9, side * 1.478, 3.10),
                       material=P['amber'], collection=C))

# Путь под локомотивом (для рендеров; в игровой сцене — отдельный rail kit)
C_TRACK = new_collection('RENDER_TRACK')
track('RenderTrack', -22, 24, 0.0, coll=C_TRACK)

# ---------------------------------------------------------------------------
# Сборка, чистка, экспорт
# ---------------------------------------------------------------------------
static_parts = [o for o in C.objects if o.name not in
                {w.name for w in wheels}]
bpy.ops.object.select_all(action='DESELECT')
static = join(static_parts, 'SM_Locomotive')
apply_modifiers(static)
smooth(static, 30)

wheel_obj = join(wheels, 'SM_Locomotive_Wheels')
apply_modifiers(wheel_obj)
smooth(wheel_obj, 30)

# Точка опоры — по центру рамы
for ob in (static, wheel_obj):
    ob.location = (0, 0, 0)

os.makedirs(OUT_MODELS, exist_ok=True)
bpy.ops.object.select_all(action='DESELECT')
static.select_set(True)
wheel_obj.select_set(True)
export_glb(os.path.join(OUT_MODELS, 'locomotive.glb'), selected_only=True)

# ---------------------------------------------------------------------------
# Рендеры для визуального критика
# ---------------------------------------------------------------------------
os.makedirs(OUT_RENDER, exist_ok=True)
studio_setup()
views = {
    'three_quarter': ((21.0, -21.0, 11.0), (0.2, 0, 2.3), 50),
    'side': ((0.0, -31.0, 2.8), (0, 0, 2.2), 52),
    'front_quarter': ((19.0, -16.0, 5.0), (2.5, 0, 2.2), 52),
    'rear_quarter': ((-20.0, 17.0, 10.5), (-1.0, 0, 2.3), 50),
}
for name, (loc, target, lens) in views.items():
    cam = camera('CAM_' + name, loc, target, lens)
    render_to(os.path.join(OUT_RENDER, f'locomotive_{name}.png'), cam,
              res=(1200, 760), samples=40)

print('LOCOMOTIVE OK')
