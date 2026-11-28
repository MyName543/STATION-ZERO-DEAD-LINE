"""
Пропсы и модули бункера: генератор, ящик, бочка, диспетчерский пульт, путь.
Запуск headless Blender. Каждый ассет экспортируется отдельным GLB и рендерится.
"""
import bpy
import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from lib_build import *  # noqa

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'Godot', 'assets', 'models')
RENDER = os.path.join(ROOT, 'Производство', 'Рендеры', 'props')


def finish(coll, name, render_views, target_z):
    parts = [o for o in coll.objects if o.type == 'MESH']
    obj = glb_join(parts, 'SM_' + name)
    apply_modifiers(obj)
    smooth(obj, 32)
    os.makedirs(OUT, exist_ok=True)
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    export_glb(os.path.join(OUT, name + '.glb'), selected_only=True)
    cam_root = os.path.join(RENDER, name)
    os.makedirs(cam_root, exist_ok=True)
    for vname, (loc, target, lens) in render_views.items():
        cam = camera(f'CAM_{name}_{vname}', loc, target, lens)
        render_to(os.path.join(cam_root, f'{name}_{vname}.png'), cam,
                  res=(1000, 760), samples=32)
    print(f'ASSET OK: {name}')


# ===========================================================================
# 1. Генераторный модуль
# ===========================================================================
reset_scene()
P = palette()
studio_setup()
C = new_collection('GENERATOR')
g = []
# Рама-салазки
for side in (-1, 1):
    g.append(box('skid', (2.5, 0.14, 0.16), (0, side * 0.78, 0.12),
                 bevel=0.02, material=P['steel_dark'], collection=C))
    g.append(box('skid_foot', (0.30, 0.22, 0.12), (0.85, side * 0.78, 0.06),
                 material=P['steel_dark'], collection=C))
    g.append(box('skid_foot2', (0.30, 0.22, 0.12), (-0.85, side * 0.78, 0.06),
                 material=P['steel_dark'], collection=C))
g.append(box('base_plate', (2.4, 1.55, 0.08), (0, 0, 0.24),
            material=P['steel'], collection=C))
# Двигатель
g.append(box('engine_block', (1.25, 1.05, 0.75), (-0.35, 0, 0.72),
             bevel=0.05, material=P['paint_rust'], collection=C))
for i in range(4):
    g.append(cyl(f'cylinder_{i}', 0.15, 0.35, (-0.75 + i * 0.27, 0, 1.14),
                 verts=16, material=P['steel_dark'], collection=C))
    g.append(box(f'cyl_head_{i}', (0.20, 0.34, 0.10), (-0.75 + i * 0.27, 0, 1.32),
                 material=P['steel'], collection=C))
# Радиатор и вентилятор
g.append(box('radiator', (0.16, 1.12, 0.88), (0.64, 0, 0.78),
             bevel=0.02, material=P['steel_dark'], collection=C))
for i in range(9):
    g.append(box(f'radiator_fin_{i}', (0.05, 0.055, 0.74),
                 (0.74, -0.44 + i * 0.11, 0.78),
                 material=P['steel'], collection=C))
g.append(cyl('fan_hub', 0.10, 0.07, (0.76, 0, 0.78), (0, math.radians(90), 0),
             verts=14, material=P['brass'], collection=C))
for i in range(5):
    a = i / 5 * math.tau
    g.append(box(f'fan_blade_{i}', (0.02, 0.07, 0.24),
                 (0.76, math.cos(a) * 0.11, 0.78 + math.sin(a) * 0.11),
                 rot=(a, 0, 0), material=P['steel_dark'], collection=C))
# Выпуск и глушитель
g.append(pipe('exhaust_down', [(-0.75, -0.32, 1.30), (-0.75, -0.32, 1.58)],
              0.075, P['rust'], C))
g.append(cyl('muffler', 0.19, 0.66, (-0.55, -0.32, 1.66), (0, math.radians(90), 0),
             verts=16, material=P['steel_dark'], collection=C))
g.append(cyl('muffler_emboss', 0.205, 0.05, (-0.40, -0.32, 1.66),
             (0, math.radians(90), 0), verts=16, material=P['steel'], collection=C))
g.append(pipe('exhaust_link', [(-0.75, -0.32, 1.66), (-0.22, -0.32, 1.66)],
              0.075, P['rust'], C))
g.append(pipe('exhaust_up', [(-0.22, -0.32, 1.66), (-0.22, -0.32, 2.16)],
              0.075, P['rust'], C))
g.append(cyl('exhaust_cap', 0.12, 0.10, (-0.22, -0.32, 2.22), verts=14,
             material=P['steel_dark'], collection=C))
g.append(box('muffler_bracket', (0.06, 0.10, 0.55), (-0.40, -0.42, 1.40),
             material=P['steel_dark'], collection=C))
# Топливный бак на кронштейнах сбоку
g.append(cyl('fuel_tank', 0.27, 1.05, (-0.30, -0.92, 0.52), (0, math.radians(90), 0),
             verts=20, material=P['paint'], collection=C))
for x in (-0.62, 0.02):
    g.append(cyl('tank_band', 0.285, 0.05, (x, -0.92, 0.52), (0, math.radians(90), 0),
                 verts=20, material=P['steel_dark'], collection=C))
    g.append(box('tank_bracket', (0.08, 0.10, 0.34), (x, -0.73, 0.62),
                 material=P['steel_dark'], collection=C))
g.append(cyl('fuel_cap', 0.075, 0.05, (-0.30, -0.92, 0.78), verts=12,
             material=P['brass'], collection=C))
# Панель управления на боку
g.append(box('panel_body', (0.58, 0.10, 0.60), (0.44, -0.80, 1.02),
             bevel=0.02, material=P['paint'], collection=C))
g.append(box('panel_face', (0.50, 0.05, 0.42), (0.44, -0.86, 1.04),
             material=P['steel_dark'], collection=C))
for i in range(3):
    g.append(cyl(f'gauge_{i}', 0.07, 0.03, (0.28 + i * 0.16, -0.90, 1.12),
                 (math.radians(90), 0, 0), verts=16,
                 material=P['white'], collection=C))
    g.append(cyl(f'gauge_rim_{i}', 0.082, 0.02, (0.28 + i * 0.16, -0.895, 1.12),
                 (math.radians(90), 0, 0), verts=16,
                 material=P['brass'], collection=C))
g.append(box('panel_warn', (0.34, 0.04, 0.06), (0.44, -0.89, 0.90),
             material=P['amber'], collection=C))
# Кабели и трубы
g.append(pipe('cable_a', [(0.30, -0.86, 0.86), (0.62, -0.95, 0.55),
                          (0.55, -1.1, 0.28)], 0.03, P['black'], C))
g.append(pipe('cable_b', [(-0.1, 0.5, 1.2), (0.3, 0.7, 1.0),
                          (0.5, 0.7, 0.5)], 0.025, P['black'], C))
g.append(pipe('oil_line', [(-1.0, -0.45, 0.9), (-1.05, -0.55, 0.45),
                           (-0.7, -0.6, 0.3)], 0.028, P['brass'], C))
# Предупреждающие полосы на раме
for i in range(6):
    g.append(box(f'hazard_{i}', (0.12, 0.02, 0.10), (-0.6 + i * 0.19, -0.79, 0.28),
                 rot=(0, math.radians(38), 0), material=P['amber'], collection=C))
# Грязь
for i in range(8):
    g.append(box(f'grime_{i}', (0.10, 0.015, 0.32),
                 (-0.9 + i * 0.24, -0.53, 0.55), material=P['steel_dark'], collection=C))

finish(C, 'generator_module', {
    'three_quarter': ((3.9, -4.1, 2.6), (0, -0.1, 1.05), 50),
    'front': ((0, -5.4, 1.8), (0, 0, 1.05), 50),
    'detail': ((2.4, -2.4, 1.9), (0.55, -0.25, 1.2), 68),
}, 0.9)

# ===========================================================================
# 2. Ящик снабжения
# ===========================================================================
reset_scene()
P = palette()
studio_setup()
C = new_collection('CRATE')
c = []
c.append(box('crate_core', (1.15, 0.82, 0.86), (0, 0, 0.45),
             bevel=0.01, material=P['wood'], collection=C))
# Доски по бокам с зазорами
for side in (-1, 1):
    for i in range(4):
        c.append(box(f'plank_{side}_{i}', (1.16, 0.03, 0.185),
                     (0, side * 0.415, 0.10 + i * 0.225), bevel=0.006,
                     material=P['wood'], collection=C))
    # Уголки и вертикальные стяжки
    for x in (-0.52, 0.52):
        c.append(box(f'brace_v_{side}_{x}', (0.09, 0.045, 0.88),
                     (x, side * 0.425, 0.45), material=P['steel_dark'], collection=C))
    c.append(box(f'brace_h_{side}', (1.18, 0.045, 0.08),
                 (0, side * 0.425, 0.80), material=P['steel_dark'], collection=C))
    c.append(box(f'label_{side}', (0.42, 0.02, 0.22),
                 (-0.05, side * 0.435, 0.56), material=P['amber'], collection=C))
    c.append(box(f'label_line_{side}', (0.30, 0.025, 0.03),
                 (-0.05, side * 0.44, 0.49), material=P['steel_dark'], collection=C))
# Ручки
for side in (-1, 1):
    for x in (-0.35, 0.35):
        c.append(box(f'handle_base_{side}_{x}', (0.16, 0.04, 0.10),
                     (x, side * 0.44, 0.20), material=P['steel'], collection=C))
        c.append(pipe(f'handle_{side}_{x}',
                      [(x - 0.06, side * 0.47, 0.20),
                       (x - 0.06, side * 0.52, 0.26),
                       (x + 0.06, side * 0.52, 0.26),
                       (x + 0.06, side * 0.47, 0.20)], 0.018, P['steel'], C))
# Крышка
c.append(box('lid', (1.18, 0.85, 0.06), (0, 0, 0.90), bevel=0.008,
             material=P['wood'], collection=C))
for i in range(4):
    c.append(box(f'lid_plank_{i}', (1.18, 0.19, 0.025), (0, -0.31 + i * 0.21, 0.94),
                 material=P['wood'], collection=C))
for x in (-0.48, 0.0, 0.48):
    c.append(box(f'lid_strap_{x}', (0.07, 0.86, 0.02), (x, 0, 0.955),
                 material=P['steel_dark'], collection=C))
# Замок и пломба
c.append(box('latch', (0.14, 0.05, 0.18), (0, -0.435, 0.86),
             material=P['brass'], collection=C))
c.append(box('seal', (0.09, 0.02, 0.05), (0, -0.46, 0.76),
             material=P['red'], collection=C))
# Потёртости
for i in range(6):
    c.append(box(f'scratch_{i}', (0.22, 0.01, 0.03),
                 (-0.3 + i * 0.12, -0.437, 0.30 + (i % 3) * 0.16),
                 material=P['rust'], collection=C))

finish(C, 'crate', {
    'three_quarter': ((2.0, -2.1, 1.55), (0, 0, 0.45), 55),
    'front': ((0, -2.8, 0.9), (0, 0, 0.48), 55),
}, 0.48)

# ===========================================================================
# 3. Топливная бочка
# ===========================================================================
reset_scene()
P = palette()
studio_setup()
C = new_collection('BARREL')
b = []
b.append(cyl('barrel_body', 0.31, 0.92, (0, 0, 0.46), verts=28,
             material=P['paint_rust'], collection=C))
b.append(cyl('barrel_bottom', 0.32, 0.04, (0, 0, 0.02), verts=28,
             material=P['steel_dark'], collection=C))
for z in (0.18, 0.46, 0.74):
    b.append(cyl(f'barrel_rib_{z}', 0.335, 0.055, (0, 0, z), verts=28,
                 material=P['steel'], collection=C))
    b.append(cyl(f'barrel_rib_shadow_{z}', 0.337, 0.012, (0, 0, z - 0.035),
                 verts=28, material=P['steel_dark'], collection=C))
b.append(cyl('barrel_top', 0.305, 0.045, (0, 0, 0.93), verts=28,
             material=P['steel'], collection=C))
b.append(cyl('bung', 0.075, 0.04, (0.14, 0.16, 0.95), verts=12,
             material=P['brass'], collection=C))
b.append(cyl('bung2', 0.05, 0.04, (-0.15, -0.14, 0.95), verts=10,
             material=P['steel_dark'], collection=C))
# Маркировка
b.append(box('barrel_label', (0.125, 0.008, 0.17), (0.0, -0.303, 0.58),
             material=P['amber'], collection=C))
b.append(box('barrel_label_line', (0.085, 0.010, 0.018), (0, -0.305, 0.52),
             material=P['steel_dark'], collection=C))

finish(C, 'barrel', {
    'three_quarter': ((1.65, -1.85, 1.30), (0, 0, 0.50), 58),
    'front': ((0, -2.6, 0.85), (0, 0, 0.50), 55),
}, 0.5)

# ===========================================================================
# 4. Диспетчерский пульт
# ===========================================================================
reset_scene()
P = palette()
studio_setup()
C = new_collection('CONSOLE')
k = []
k.append(box('desk_base', (1.6, 0.72, 0.10), (0, 0, 0.25), bevel=0.02,
             material=P['steel_dark'], collection=C))
for side in (-1, 1):
    k.append(box('desk_leg_side', (0.08, 0.62, 0.75), (side * 0.70, 0, 0.60),
                 material=P['steel'], collection=C))
k.append(box('desk_back', (1.5, 0.06, 0.30), (0, 0.30, 0.35),
             material=P['steel_dark'], collection=C))
k.append(box('desk_top', (1.72, 0.82, 0.07), (0, 0, 0.99), bevel=0.015,
             material=P['paint'], collection=C))
k.append(box('desk_trim', (1.72, 0.05, 0.06), (0, -0.40, 0.99),
             material=P['rust'], collection=C))
# Наклонная консоль
k.append(box('console_body', (0.95, 0.36, 0.16), (-0.25, 0.15, 1.15),
             rot=(math.radians(-18), 0, 0), bevel=0.02,
             material=P['steel_dark'], collection=C))
for i in range(3):
    k.append(box(f'screen_{i}', (0.25, 0.012, 0.15),
                 (-0.58 + i * 0.31, -0.045, 1.20),
                 rot=(math.radians(-18), 0, 0),
                 material=P['teal'] if i != 1 else P['amber'], collection=C))
    k.append(box(f'screen_frame_{i}', (0.28, 0.012, 0.18),
                 (-0.58 + i * 0.31, -0.035, 1.20),
                 rot=(math.radians(-18), 0, 0),
                 material=P['black'], collection=C))
# Клавиатура и рычаги
k.append(box('keyboard', (0.62, 0.24, 0.035), (-0.15, -0.22, 1.04),
             material=P['steel_dark'], collection=C))
for i in range(18):
    k.append(box(f'key_{i}', (0.045, 0.045, 0.012),
                 (-0.38 + (i % 9) * 0.055, -0.30 + (i // 9) * 0.075, 1.06),
                 material=P['khaki'], collection=C))
for i, x in enumerate((0.55, 0.68)):
    k.append(box(f'lever_base_{i}', (0.10, 0.16, 0.03), (x, -0.15, 1.04),
                 material=P['steel'], collection=C))
    k.append(cyl(f'lever_{i}', 0.018, 0.28, (x, -0.15, 1.17),
                 (math.radians(12), 0, 0), verts=8,
                 material=P['steel'], collection=C))
    k.append(sphere(f'lever_knob_{i}', 0.045, (x, -0.18, 1.31),
                    material=P['red'], segments=12, rings=6, collection=C))
# Лампа и бумаги
k.append(cyl('lamp_arm', 0.025, 0.55, (0.6, 0.28, 1.30),
             (math.radians(-20), 0, 0), verts=8, material=P['steel'], collection=C))
k.append(cone('lamp_shade', 0.14, 0.05, 0.12, (0.5, 0.22, 1.56),
              verts=16, material=P['steel_dark'], collection=C))
k.append(sphere('lamp_bulb', 0.055, (0.5, 0.22, 1.49),
                material=P['amber'], segments=10, rings=6, collection=C))
for i in range(3):
    k.append(box(f'paper_{i}', (0.30, 0.21, 0.006),
                 (0.25 + i * 0.02, -0.08 + i * 0.01, 1.03),
                 rot=(0, 0, math.radians(-6 + i * 4)),
                 material=P['white'], collection=C))
# Кабель к полу
k.append(pipe('console_cable', [(0.7, 0.28, 0.55), (0.9, 0.38, 0.12),
                                (0.55, 0.55, 0.02)], 0.025, P['black'], C))

finish(C, 'console', {
    'three_quarter': ((2.4, -2.6, 1.9), (0, 0, 0.85), 58),
    'front': ((0, -3.2, 1.5), (0, 0, 0.85), 58),
    'detail': ((1.2, -1.4, 1.6), (0.2, 0, 1.1), 70),
}, 0.9)

# ===========================================================================
# 5. Модульный участок пути 12 м
# ===========================================================================
reset_scene()
P = palette()
studio_setup()
C = new_collection('TRACK')
# Балласт делаем отдельным объектом, чтобы в игре его можно было заменить.
tr = track('rail_12m', -6, 6, 0.0, coll=C)
apply_modifiers(tr)
smooth(tr, 25)
os.makedirs(OUT, exist_ok=True)
bpy.ops.object.select_all(action='DESELECT')
tr.select_set(True)
export_glb(os.path.join(OUT, 'rail_12m.glb'), selected_only=True)
cam = camera('CAM_track', (10, -12, 6), (0, 0, 0.2), 42)
os.makedirs(os.path.join(RENDER, 'rail_12m'), exist_ok=True)
render_to(os.path.join(RENDER, 'rail_12m', 'rail_12m_three_quarter.png'), cam,
          res=(1100, 700), samples=28)
print('ASSET OK: rail_12m')

print('PROPS DONE')
