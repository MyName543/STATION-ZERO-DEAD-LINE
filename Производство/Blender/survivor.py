"""
Выживший — модель игрока для третьего лица.
Рост 1.82 м, лицом в +Y (в Godot это -Z, стандартное «вперёд»).

Модель без скелета, но с настоящими суставами: руки и ноги разделены
на два звена (плечо/локоть, бедро/колено), у каждого звена origin стоит
ровно в суставе. В Godot звенья связываются в иерархию, и появляется
возможность гнуть локти и колени процедурно — без Skeleton3D.

Имена узлов (их ищет CharacterRig.gd):
  SM_Survivor_Torso   origin (0, 0, 0.92)
  SM_Survivor_Head    origin (0, 0, 1.46)
  SM_Survivor_ArmL    origin (-0.255, 0, 1.42)  плечо
  SM_Survivor_ForearmL origin (-0.255, 0, 1.09) локоть
  SM_Survivor_ArmR / ForearmR — зеркально
  SM_Survivor_LegL    origin (-0.105, 0, 0.92)  бедро
  SM_Survivor_ShinL   origin (-0.105, 0, 0.50)  колено
  SM_Survivor_LegR / ShinR — зеркально

Запуск:
  blender -b --python survivor.py            # только экспорт
  blender -b --python survivor.py -- --render  # плюс контрольные рендеры
"""
import bpy
import math
import os
import sys

sys.path.append(os.path.dirname(os.path.abspath(__file__)))
from lib_build import *  # noqa

ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
OUT = os.path.join(ROOT, 'Godot', 'assets', 'models', 'character')
RENDER = os.path.join(ROOT, 'Производство', 'Рендеры', 'survivor')
WANT_RENDER = '--render' in sys.argv

reset_scene()
P = palette()

M_COAT = mat('M_Coat', (0.055, 0.070, 0.048), 0.88, 0.0)
M_COAT_DARK = mat('M_CoatDark', (0.030, 0.040, 0.030), 0.9, 0.0)
M_PANTS = mat('M_Pants', (0.045, 0.045, 0.038), 0.92, 0.0)
M_LEATHER = mat('M_Leather', (0.095, 0.055, 0.028), 0.82, 0.0)
M_RUBBER = mat('M_RubberBoot', (0.035, 0.035, 0.035), 0.9, 0.0)
M_MASK = mat('M_Mask', (0.10, 0.11, 0.11), 0.55, 0.35)
M_LENS = mat('M_Lens', (0.9, 0.55, 0.15), 0.25, 0.0, (1.0, 0.5, 0.08), 2.2)
M_PACK = mat('M_Pack', (0.115, 0.10, 0.062), 0.9, 0.0)
M_STRAP = mat('M_Strap', (0.035, 0.028, 0.018), 0.85, 0.0)

C = new_collection('SURVIVOR')
groups = {
    'torso': [], 'head': [],
    'armL_up': [], 'armL_lo': [], 'armR_up': [], 'armR_lo': [],
    'legL_up': [], 'legL_lo': [], 'legR_up': [], 'legR_lo': [],
}

# Суставы в метрах, ось Z — вверх, персонаж смотрит в +Y.
JOINTS = {
    'torso': (0.0, 0.0, 0.92),
    'head': (0.0, 0.0, 1.46),
    'armL_up': (-0.255, 0.0, 1.42),
    'armL_lo': (-0.255, 0.0, 1.09),
    'armR_up': (0.255, 0.0, 1.42),
    'armR_lo': (0.255, 0.0, 1.09),
    'legL_up': (-0.105, 0.0, 0.92),
    'legL_lo': (-0.105, 0.0, 0.50),
    'legR_up': (0.105, 0.0, 0.92),
    'legR_lo': (0.105, 0.0, 0.50),
}
NAMES = {
    'torso': 'SM_Survivor_Torso',
    'head': 'SM_Survivor_Head',
    'armL_up': 'SM_Survivor_ArmL',
    'armL_lo': 'SM_Survivor_ForearmL',
    'armR_up': 'SM_Survivor_ArmR',
    'armR_lo': 'SM_Survivor_ForearmR',
    'legL_up': 'SM_Survivor_LegL',
    'legL_lo': 'SM_Survivor_ShinL',
    'legR_up': 'SM_Survivor_LegR',
    'legR_lo': 'SM_Survivor_ShinR',
}

# ---------------------------------------------------------------------------
# Торс: пальто, бронежилет, ремень, рюкзак
# ---------------------------------------------------------------------------
t = groups['torso']
t.append(box('pelvis', (0.34, 0.24, 0.18), (0, 0, 0.95), bevel=0.03,
             material=M_PANTS, collection=C))
# Юбка пальто — из двух пол, чтобы шаг читался
for s in (-1, 1):
    t.append(box(f'coat_flap_{s}', (0.19, 0.28, 0.36), (s * 0.095, 0.01, 0.80),
                 bevel=0.035, segments=3, material=M_COAT, collection=C))
t.append(box('coat_back', (0.40, 0.10, 0.38), (0, -0.12, 0.80), bevel=0.03,
             material=M_COAT, collection=C))
# Корпус
t.append(box('torso', (0.40, 0.25, 0.44), (0, 0, 1.22), bevel=0.045,
             segments=3, material=M_COAT, collection=C))
# Бронепластина спереди
t.append(box('chest_plate', (0.30, 0.045, 0.27), (0, 0.135, 1.25),
             bevel=0.02, material=M_COAT_DARK, collection=C))
for i in range(3):
    t.append(box(f'chest_rib_{i}', (0.26, 0.02, 0.025), (0, 0.165, 1.16 + i * 0.075),
                 material=M_STRAP, collection=C))
# Молния/планка
t.append(box('zip', (0.035, 0.02, 0.40), (0, 0.152, 1.22),
             material=M_STRAP, collection=C))
# Ремень
t.append(box('belt', (0.40, 0.27, 0.075), (0, 0, 1.015), bevel=0.01,
             material=M_LEATHER, collection=C))
t.append(box('buckle', (0.085, 0.02, 0.06), (0, 0.145, 1.015),
             material=P['brass'], collection=C))
for s in (-1, 1):
    t.append(box(f'belt_pouch_{s}', (0.10, 0.075, 0.13), (s * 0.155, 0.14, 0.97),
                 bevel=0.015, material=M_LEATHER, collection=C))
    t.append(box(f'belt_pouch_flap_{s}', (0.105, 0.08, 0.035), (s * 0.155, 0.142, 1.03),
                 material=M_STRAP, collection=C))
# Плечевые накладки
for s in (-1, 1):
    t.append(box(f'shoulder_pad_{s}', (0.16, 0.26, 0.09), (s * 0.225, 0, 1.415),
                 bevel=0.025, material=M_COAT_DARK, collection=C))
# Воротник
t.append(cyl('collar', 0.135, 0.09, (0, -0.01, 1.455), verts=20,
             material=M_COAT_DARK, collection=C))
# Рюкзак
t.append(box('pack', (0.31, 0.19, 0.38), (0, -0.215, 1.24), bevel=0.03,
             segments=3, material=M_PACK, collection=C))
t.append(box('pack_lid', (0.32, 0.20, 0.10), (0, -0.215, 1.415), bevel=0.02,
             material=M_LEATHER, collection=C))
t.append(cyl('bedroll', 0.095, 0.36, (0, -0.23, 1.47),
             (0, math.radians(90), 0), verts=16, material=M_COAT, collection=C))
for s in (-1, 1):
    t.append(box(f'pack_strap_{s}', (0.035, 0.02, 0.40), (s * 0.09, -0.315, 1.24),
                 material=M_STRAP, collection=C))
    t.append(box(f'pack_side_pouch_{s}', (0.08, 0.10, 0.16),
                 (s * 0.185, -0.20, 1.15), bevel=0.015,
                 material=M_PACK, collection=C))
# Лямки через плечи
for s in (-1, 1):
    t.append(box(f'sling_front_{s}', (0.05, 0.02, 0.36), (s * 0.10, 0.14, 1.27),
                 material=M_STRAP, collection=C))
    t.append(box(f'sling_top_{s}', (0.05, 0.20, 0.025), (s * 0.10, 0.03, 1.44),
                 material=M_STRAP, collection=C))
# Нашивка на груди
t.append(box('patch', (0.07, 0.012, 0.05), (-0.11, 0.162, 1.33),
             material=P['amber'], collection=C))

# ---------------------------------------------------------------------------
# Голова: капюшон, маска, фильтр
# ---------------------------------------------------------------------------
h = groups['head']
h.append(cyl('neck', 0.075, 0.10, (0, 0, 1.49), verts=14,
             material=M_COAT_DARK, collection=C))
h.append(sphere('head', 0.102, (0, 0.005, 1.605), scale=(0.92, 0.95, 1.05),
                material=M_MASK, collection=C))
# Капюшон сзади и сверху
h.append(sphere('hood', 0.132, (0, -0.035, 1.615), scale=(1.0, 1.02, 1.0),
                material=M_COAT, collection=C))
h.append(box('hood_brim', (0.26, 0.09, 0.045), (0, -0.055, 1.705), bevel=0.02,
             material=M_COAT_DARK, collection=C))
# Маска
h.append(box('mask', (0.175, 0.09, 0.145), (0, 0.088, 1.595), bevel=0.03,
             segments=3, material=M_MASK, collection=C))
for s in (-1, 1):
    h.append(cyl(f'lens_{s}', 0.041, 0.030, (s * 0.047, 0.140, 1.620),
                 (math.radians(90), 0, 0), verts=18, material=M_LENS, collection=C))
    h.append(cyl(f'lens_rim_{s}', 0.050, 0.012, (s * 0.047, 0.127, 1.620),
                 (math.radians(90), 0, 0), verts=18, material=M_STRAP, collection=C))
h.append(cyl('filter', 0.043, 0.10, (0, 0.165, 1.535),
             (math.radians(90), 0, 0), verts=16, material=M_MASK, collection=C))
h.append(cyl('filter_cap', 0.049, 0.018, (0, 0.220, 1.535),
             (math.radians(90), 0, 0), verts=16, material=M_STRAP, collection=C))
for s in (-1, 1):
    h.append(box(f'mask_strap_{s}', (0.025, 0.14, 0.018), (s * 0.092, 0.015, 1.60),
                 material=M_STRAP, collection=C))
# Шарф
h.append(cyl('scarf', 0.13, 0.11, (0, -0.005, 1.505), verts=18,
             material=P['khaki'], collection=C))
h.append(box('scarf_tail', (0.10, 0.03, 0.26), (0.06, 0.115, 1.40), bevel=0.01,
             material=P['khaki'], collection=C))

# ---------------------------------------------------------------------------
# Руки: плечо (верхнее звено) -> локоть (нижнее звено)
# ---------------------------------------------------------------------------
for side, up_key, lo_key in ((-1, 'armL_up', 'armL_lo'), (1, 'armR_up', 'armR_lo')):
    a = groups[up_key]
    b = groups[lo_key]
    x = side * 0.255
    a.append(cyl(f'shoulder_{side}', 0.082, 0.16, (x - side * 0.01, 0, 1.36),
                 verts=14, material=M_COAT, collection=C))
    a.append(box(f'upper_arm_{side}', (0.125, 0.135, 0.30), (x, 0, 1.235),
                 bevel=0.03, material=M_COAT, collection=C))
    a.append(box(f'elbow_pad_{side}', (0.13, 0.135, 0.09), (x, 0, 1.10),
                 bevel=0.025, material=M_COAT_DARK, collection=C))
    a.append(box(f'arm_patch_{side}', (0.06, 0.012, 0.05),
                 (x + side * 0.062, 0.0, 1.33), material=P['teal'], collection=C))
    b.append(box(f'forearm_{side}', (0.11, 0.12, 0.25), (x, 0.01, 0.955),
                 bevel=0.025, material=M_COAT, collection=C))
    b.append(cyl(f'cuff_{side}', 0.062, 0.05, (x, 0.01, 0.83), verts=14,
                 material=M_STRAP, collection=C))
    b.append(box(f'glove_{side}', (0.10, 0.115, 0.14), (x, 0.015, 0.755),
                 bevel=0.02, material=M_LEATHER, collection=C))
    b.append(box(f'glove_fingers_{side}', (0.095, 0.10, 0.07), (x, 0.02, 0.675),
                 bevel=0.015, material=M_LEATHER, collection=C))

# ---------------------------------------------------------------------------
# Ноги: бедро (верхнее звено) -> колено (нижнее звено)
# ---------------------------------------------------------------------------
for side, up_key, lo_key in ((-1, 'legL_up', 'legL_lo'), (1, 'legR_up', 'legR_lo')):
    g = groups[up_key]
    s = groups[lo_key]
    x = side * 0.105
    g.append(box(f'thigh_{side}', (0.16, 0.18, 0.42), (x, 0, 0.71),
                 bevel=0.035, material=M_PANTS, collection=C))
    g.append(box(f'knee_pad_{side}', (0.15, 0.055, 0.13), (x, 0.085, 0.50),
                 bevel=0.02, material=M_COAT_DARK, collection=C))
    s.append(box(f'shin_{side}', (0.13, 0.15, 0.35), (x, 0.0, 0.32),
                 bevel=0.03, material=M_PANTS, collection=C))
    s.append(cyl(f'boot_cuff_{side}', 0.078, 0.08, (x, 0.0, 0.175), verts=14,
                 material=M_LEATHER, collection=C))
    s.append(box(f'boot_{side}', (0.155, 0.27, 0.14), (x, 0.045, 0.10),
                 bevel=0.025, material=M_RUBBER, collection=C))
    s.append(box(f'boot_toe_{side}', (0.15, 0.09, 0.09), (x, 0.155, 0.075),
                 bevel=0.03, material=M_RUBBER, collection=C))
    s.append(box(f'sole_{side}', (0.165, 0.29, 0.035), (x, 0.05, 0.022),
                 material=M_STRAP, collection=C))
    s.append(box(f'shin_strap_{side}', (0.135, 0.02, 0.03), (x, 0.078, 0.28),
                 material=M_STRAP, collection=C))

# ---------------------------------------------------------------------------
# Сборка: объединяем по звеньям, origin — ровно в суставе
# ---------------------------------------------------------------------------
final = {}
for key, objs in groups.items():
    if not objs:
        continue
    for o in objs:
        apply_modifiers(o)
    obj = glb_join(objs, NAMES[key])
    bpy.context.scene.cursor.location = JOINTS[key]
    bpy.ops.object.select_all(action='DESELECT')
    obj.select_set(True)
    bpy.context.view_layer.objects.active = obj
    bpy.ops.object.origin_set(type='ORIGIN_CURSOR')
    smooth(obj, 34)
    obj.parent = None
    final[key] = obj

# Иерархия звеньев: торс — корень, голова и бёдра/плечи на нём,
# предплечья и голени — на своих верхних звеньях. Так в Godot поворот
# плеча автоматически тащит локоть, а поворот локтя не ломает плечо.
HIERARCHY = {
    'head': 'torso',
    'armL_up': 'torso', 'armR_up': 'torso',
    'armL_lo': 'armL_up', 'armR_lo': 'armR_up',
    'legL_up': 'torso', 'legR_up': 'torso',
    'legL_lo': 'legL_up', 'legR_lo': 'legR_up',
}
for child, parent in HIERARCHY.items():
    if child not in final or parent not in final:
        continue
    ob = final[child]
    pa = final[parent]
    ob.parent = pa
    ob.matrix_parent_inverse = pa.matrix_world.inverted()

os.makedirs(OUT, exist_ok=True)
bpy.ops.object.select_all(action='DESELECT')
for obj in final.values():
    obj.select_set(True)
export_glb(os.path.join(OUT, 'survivor.glb'), selected_only=True)
print('SURVIVOR OK: %d joints' % len(final))

# ---------------------------------------------------------------------------
# Рендер-контроль (по флагу --render; в обычной сборке не нужен)
# ---------------------------------------------------------------------------
if WANT_RENDER:
    studio_setup()
    os.makedirs(RENDER, exist_ok=True)
    views = {
        'three_quarter': ((2.4, 2.9, 1.85), (0, 0, 0.95), 60),
        'front': ((0.0, 3.6, 1.25), (0, 0, 0.95), 60),
        'back': ((0.0, -3.6, 1.35), (0, 0, 0.95), 60),
        'closeup': ((0.85, 1.45, 1.75), (0, 0, 1.55), 75),
    }
    for name, (loc, look, lens) in views.items():
        cam = camera('CAM_' + name, loc, look, lens)
        render_to(os.path.join(RENDER, f'survivor_{name}.png'), cam, res=(900, 1000), samples=40)
    print('RENDERS OK')
