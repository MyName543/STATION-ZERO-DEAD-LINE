"""
Жилой вагон бронепоезда «Гвоздь». Модульный вагон для состава.
"""
import bpy
import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from lib_build import *  # noqa

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'Godot', 'assets', 'models', 'train')
RENDER = os.path.join(ROOT, 'Производство', 'Рендеры', 'wagon')

reset_scene()
P = palette()
C = new_collection('WAGON')

body = []
wheels = []

# Рама
for side in (-1, 1):
    body.append(box('frame', (12.4, 0.22, 0.42), (0, side * 1.05, 1.03),
                    bevel=0.02, material=P['steel_dark'], collection=C))
body.append(box('deck', (12.4, 2.7, 0.10), (0, 0, 1.22),
                material=P['steel'], collection=C))

# Кузов
body.append(box('body', (11.2, 2.82, 2.75), (0, 0, 2.68),
                bevel=0.08, segments=3, material=P['paint'], collection=C))
body.append(box('roof', (11.45, 3.0, 0.18), (0, 0, 4.12),
                bevel=0.05, material=P['steel_dark'], collection=C))
body.append(box('roof_ridge', (10.4, 0.30, 0.07), (0, 0, 4.24),
                material=P['steel_dark'], collection=C))

# Панели и рёбра жёсткости по бортам
for side in (-1, 1):
    for i in range(7):
        x = -4.8 + i * 1.6
        body.append(box(f'panel_{side}_{i}', (1.45, 0.06, 2.2),
                        (x, side * 1.425, 2.66), bevel=0.015,
                        material=P['paint'], collection=C))
        body.append(box(f'rib_{side}_{i}', (0.08, 0.09, 2.55),
                        (x - 0.80, side * 1.44, 2.66),
                        material=P['steel_dark'], collection=C))
    # Нижняя бронеполоса
    body.append(box(f'skirt_{side}', (11.1, 0.10, 0.55), (0, side * 1.47, 1.62),
                    material=P['paint_rust'], collection=C))
    for i in range(9):
        body.append(box(f'skirt_rivet_{side}_{i}', (0.05, 0.04, 0.05),
                        (-4.8 + i * 1.2, side * 1.52, 1.82),
                        material=P['steel'], collection=C))
    # Окна: тёплые, с бронеставнями
    for i in range(5):
        x = -4.0 + i * 2.0
        body.append(box(f'win_frame_{side}_{i}', (1.05, 0.10, 0.80),
                        (x, side * 1.43, 3.12), material=P['steel_dark'], collection=C))
        body.append(box(f'win_glass_{side}_{i}', (0.92, 0.11, 0.68),
                        (x, side * 1.435, 3.12), bevel=0.01,
                        material=P['warm_glass'] if i % 3 != 1 else P['glass'], collection=C))
        body.append(box(f'win_visor_{side}_{i}', (1.0, 0.13, 0.16),
                        (x, side * 1.46, 3.55), rot=(math.radians(side * 22), 0, 0),
                        material=P['steel'], collection=C))
    # Дверь в торце
    body.append(box(f'door_{side}', (0.95, 0.07, 1.95), (-5.25, side * 1.46, 2.38),
                    bevel=0.01, material=P['paint_rust'], collection=C))
    body.append(box(f'door_handle_{side}', (0.16, 0.06, 0.05), (-5.0, side * 1.50, 2.30),
                    material=P['brass'], collection=C))
    # Поручни вдоль борта — ниже окон, чтобы не перекрывать свет
    body.append(pipe(f'handrail_{side}',
                     [(5.0, side * 1.52, 1.62), (-5.0, side * 1.52, 1.62)],
                     0.022, P['steel'], C))
    for x in (-4.6, -1.6, 1.6, 4.6):
        body.append(cyl(f'handrail_post_{side}_{x}', 0.022, 0.20,
                        (x, side * 1.52, 1.72), verts=8,
                        material=P['steel'], collection=C))

# Торцы с переходными дверями
for side in (-1, 1):
    body.append(box(f'end_wall_{side}', (0.12, 2.6, 2.6), (side * 5.62, 0, 2.65),
                    material=P['paint'], collection=C))
    body.append(box(f'end_door_{side}', (0.08, 1.0, 1.85), (side * 5.69, 0, 2.35),
                    material=P['paint_rust'], collection=C))
    body.append(box(f'end_window_{side}', (0.06, 0.55, 0.45), (side * 5.69, 0.0, 3.45),
                    material=P['warm_glass'], collection=C))
    # Буферы и сцепка
    for yy in (-0.95, 0.95):
        body.append(cyl('buf_stem', 0.09, 0.45, (side * 5.95, yy, 1.12),
                        (0, math.radians(90), 0), verts=12,
                        material=P['steel'], collection=C))
        body.append(cyl('buf_head', 0.20, 0.10, (side * 6.17, yy, 1.12),
                        (0, math.radians(90), 0), verts=16,
                        material=P['steel_dark'], collection=C))
    body.append(box('coupler', (0.40, 0.16, 0.16), (side * 5.9, 0, 0.90),
                    material=P['steel_dark'], collection=C))

# Тележки
for bx in (-3.9, 3.9):
    body.append(box(f'bogie_frame_{bx}', (2.9, 2.0, 0.30), (bx, 0, 0.74),
                    bevel=0.03, material=P['steel_dark'], collection=C))
    for dx in (-0.62, 0.62):
        for side in (-1, 1):
            wheels += wheel(f'bogie_wheel_{bx}_{dx}_{side}',
                            (bx + dx, side * 1.18, 0.50), 0.50, 0.16,
                            P['steel_dark'], C, spokes=8)
        body.append(cyl(f'axle_{bx}_{dx}', 0.09, 2.3, (bx + dx, 0, 0.50),
                        (math.radians(90), 0, 0), verts=12,
                        material=P['steel'], collection=C))
    # Рессоры
    for side in (-1, 1):
        body.append(box(f'spring_{bx}_{side}', (1.8, 0.10, 0.08),
                        (bx, side * 1.20, 0.90), material=P['rust'], collection=C))

# Крыша: вентиляция, люки, антенна
for i in range(3):
    body.append(box(f'roof_hatch_{i}', (0.8, 0.8, 0.12), (-3.0 + i * 3.0, 0, 4.26),
                    bevel=0.02, material=P['steel'], collection=C))
    body.append(cyl(f'roof_vent_{i}', 0.12, 0.26, (-3.0 + i * 3.0 + 0.5, 0.9, 4.34),
                    verts=12, material=P['steel_dark'], collection=C))
body.append(pipe('roof_conduit', [(4.8, 0.75, 4.26), (-4.8, 0.75, 4.26)], 0.028,
                 P['steel_dark'], C))

# Ступени у дверей
for side in (-1, 1):
    for i, z in enumerate((0.62, 0.86, 1.10)):
        body.append(box(f'step_{side}_{i}', (0.55, 0.32, 0.05),
                        (-5.25, side * 1.63, z), material=P['steel'], collection=C))
    body += ladder(f'end_ladder_{side}', (side * 5.35, -0.9, 1.3), 2.6, 0.36,
                   mat_=P['steel_dark'], coll=C)

# Маркировка
for side in (-1, 1):
    body.append(box(f'number_plate_{side}', (0.80, 0.03, 0.30),
                    (0.0, side * 1.49, 2.05), material=P['steel_dark'], collection=C))
    for k in range(3):
        body.append(box(f'num_{side}_{k}', (0.14, 0.035, 0.20),
                        (-0.20 + k * 0.20, side * 1.495, 2.05),
                        material=P['white'], collection=C))
    body.append(box(f'amber_stripe_{side}', (10.4, 0.02, 0.08),
                    (0, side * 1.475, 1.92), material=P['amber'], collection=C))

# Сборка
static_parts = [o for o in C.objects if o.type == 'MESH' and
                o.name not in {w.name for w in wheels}]
bpy.ops.object.select_all(action='DESELECT')
static = glb_join(static_parts, 'SM_Wagon_Living')
apply_modifiers(static)
smooth(static, 30)
wheel_obj = glb_join(wheels, 'SM_Wagon_Living_Wheels')
apply_modifiers(wheel_obj)
smooth(wheel_obj, 30)

os.makedirs(OUT, exist_ok=True)
bpy.ops.object.select_all(action='DESELECT')
static.select_set(True)
wheel_obj.select_set(True)
export_glb(os.path.join(OUT, 'wagon_living.glb'), selected_only=True)

# Рендер
studio_setup()
C_TRACK = new_collection('RENDER_TRACK')
track('RenderTrack', -18, 20, 0.0, coll=C_TRACK)
os.makedirs(RENDER, exist_ok=True)
views = {
    'three_quarter': ((16.0, -17.0, 9.0), (0, 0, 2.1), 50),
    'side': ((0, -26, 3.0), (0, 0, 2.2), 55),
}
for name, (loc, target, lens) in views.items():
    cam = camera('CAM_' + name, loc, target, lens)
    render_to(os.path.join(RENDER, f'wagon_{name}.png'), cam, res=(1200, 760), samples=36)
print('WAGON OK')
