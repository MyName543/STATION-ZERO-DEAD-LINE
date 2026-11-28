"""
STATION ZERO: DEAD LINE — производственная библиотека Blender.
Все размеры в метрах, ось Z — вверх, путь идёт вдоль X.
Скрипт рассчитан на headless-запуск Blender 5.x:
  blender -b --python script.py
"""
import bpy
import bmesh
import math
import os
import random
from mathutils import Vector, Matrix


# ----------------------------------------------------------------------------
# Сцена и материалы
# ----------------------------------------------------------------------------
def reset_scene():
    bpy.ops.object.select_all(action='SELECT')
    bpy.ops.object.delete(use_global=False)
    for block in (bpy.data.meshes, bpy.data.materials, bpy.data.lights,
                  bpy.data.cameras, bpy.data.curves):
        for item in list(block):
            if item.users == 0:
                block.remove(item)
    random.seed(7)


def _set_input(node, name, value):
    if name in node.inputs:
        node.inputs[name].default_value = value


def mat(name, color, rough=0.7, metal=0.0, emission=None, emission_strength=0.0,
        alpha=1.0, noise=0.0):
    """PBR-материал. noise добавляет процедурную грязь для рендеров;
    для glTF всё равно экспортируется базовый цвет."""
    m = bpy.data.materials.get(name)
    if m:
        return m
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    m.diffuse_color = (color[0], color[1], color[2], alpha)
    nt = m.node_tree
    bsdf = nt.nodes.get('Principled BSDF')
    _set_input(bsdf, 'Base Color', (color[0], color[1], color[2], 1.0))
    _set_input(bsdf, 'Roughness', rough)
    _set_input(bsdf, 'Metallic', metal)
    _set_input(bsdf, 'Alpha', alpha)
    if emission:
        _set_input(bsdf, 'Emission Color', (emission[0], emission[1], emission[2], 1.0))
        _set_input(bsdf, 'Emission Strength', emission_strength)
    if alpha < 1.0:
        m.surface_render_method = 'BLENDED' if hasattr(m, 'surface_render_method') else m.surface_render_method
    # Процедурные карты в glTF не экспортируются: держим PBR-факторы плоскими,
    # а грязь и вариации добавляем геометрией и будущими запечёнными текстурами.
    return m


def palette():
    """Единая палитра проекта (согласована с арт-брифом 01)."""
    return {
        'steel':      mat('M_Steel', (0.20, 0.21, 0.22), 0.55, 0.85, noise=18),
        'steel_dark': mat('M_SteelDark', (0.09, 0.10, 0.11), 0.62, 0.75, noise=22),
        'rust':       mat('M_Rust', (0.33, 0.15, 0.09), 0.88, 0.35, noise=26),
        'paint':      mat('M_PaintOlive', (0.20, 0.22, 0.14), 0.78, 0.15, noise=14),
        'paint_rust': mat('M_PaintRust', (0.30, 0.11, 0.06), 0.85, 0.2, noise=24),
        'amber':      mat('M_Amber', (0.85, 0.45, 0.08), 0.35, 0.0, (1.0, 0.42, 0.05), 3.0),
        'teal':       mat('M_Teal', (0.05, 0.35, 0.36), 0.45, 0.2),
        'glass':      mat('M_Glass', (0.02, 0.03, 0.035), 0.08, 0.2),
        'warm_glass': mat('M_WarmGlass', (0.85, 0.42, 0.12), 0.3, 0.0, (1.0, 0.38, 0.07), 1.3),
        'rubber':     mat('M_Rubber', (0.035, 0.035, 0.035), 0.92, 0.0),
        'brass':      mat('M_Brass', (0.55, 0.32, 0.10), 0.35, 0.9),
        'concrete':   mat('M_Concrete', (0.42, 0.41, 0.38), 0.9, 0.0, noise=9),
        'concrete_d': mat('M_ConcreteDark', (0.22, 0.22, 0.21), 0.92, 0.0, noise=11),
        'wood':       mat('M_Wood', (0.24, 0.145, 0.075), 0.88, 0.0, noise=30),
        'khaki':      mat('M_Khaki', (0.28, 0.26, 0.18), 0.9, 0.0, noise=40),
        'white':      mat('M_White', (0.72, 0.72, 0.68), 0.6, 0.0),
        'red':        mat('M_Red', (0.45, 0.08, 0.06), 0.6, 0.0),
        'green_leaf': mat('M_Leaf', (0.10, 0.25, 0.07), 0.8, 0.0),
        'black':      mat('M_Black', (0.02, 0.02, 0.02), 0.55, 0.3),
    }


# ----------------------------------------------------------------------------
# Примитивы с деталями
# ----------------------------------------------------------------------------
def set_material(obj, m):
    obj.data.materials.clear()
    obj.data.materials.append(m)
    return obj


def box(name, size, loc=(0, 0, 0), rot=(0, 0, 0), bevel=0.0, segments=2,
        material=None, collection=None):
    bpy.ops.mesh.primitive_cube_add(size=1, location=loc, rotation=rot)
    ob = bpy.context.object
    ob.name = name
    ob.scale = (size[0], size[1], size[2])
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if bevel > 0:
        md = ob.modifiers.new('Bevel', 'BEVEL')
        md.width = bevel
        md.segments = segments
        md.limit_method = 'ANGLE'
        md.angle_limit = math.radians(40)
    if material:
        set_material(ob, material)
    if collection:
        link_to(ob, collection)
    return ob


def cyl(name, radius, depth, loc=(0, 0, 0), rot=(0, 0, 0), verts=24,
        material=None, bevel=0.0, collection=None):
    bpy.ops.mesh.primitive_cylinder_add(radius=radius, depth=depth,
                                        vertices=verts, location=loc,
                                        rotation=rot)
    ob = bpy.context.object
    ob.name = name
    if bevel > 0:
        md = ob.modifiers.new('Bevel', 'BEVEL')
        md.width = bevel
        md.segments = 2
    if material:
        set_material(ob, material)
    if collection:
        link_to(ob, collection)
    return ob


def cone(name, r1, r2, depth, loc=(0, 0, 0), rot=(0, 0, 0), verts=24,
         material=None, collection=None):
    bpy.ops.mesh.primitive_cone_add(radius1=r1, radius2=r2, depth=depth,
                                    vertices=verts, location=loc, rotation=rot)
    ob = bpy.context.object
    ob.name = name
    if material:
        set_material(ob, material)
    if collection:
        link_to(ob, collection)
    return ob


def sphere(name, radius, loc=(0, 0, 0), scale=(1, 1, 1), material=None,
           segments=16, rings=8, collection=None):
    bpy.ops.mesh.primitive_uv_sphere_add(radius=radius, segments=segments,
                                         ring_count=rings, location=loc)
    ob = bpy.context.object
    ob.name = name
    ob.scale = scale
    bpy.ops.object.transform_apply(location=False, rotation=False, scale=True)
    if material:
        set_material(ob, material)
    if collection:
        link_to(ob, collection)
    return ob


def link_to(obj, coll):
    for c in list(obj.users_collection):
        c.objects.unlink(obj)
    coll.objects.link(obj)


def new_collection(name):
    coll = bpy.data.collections.new(name)
    bpy.context.scene.collection.children.link(coll)
    return coll


def join(objs, name):
    objs = [o for o in objs if o and o.name in bpy.data.objects]
    if not objs:
        return None
    bpy.ops.object.select_all(action='DESELECT')
    for o in objs:
        o.select_set(True)
    bpy.context.view_layer.objects.active = objs[0]
    bpy.ops.object.join()
    ob = bpy.context.object
    ob.name = name
    return ob


def apply_modifiers(obj):
    bpy.context.view_layer.objects.active = obj
    for md in list(obj.modifiers):
        try:
            bpy.ops.object.modifier_apply(modifier=md.name)
        except Exception:
            pass


def smooth(obj, angle=35):
    bpy.context.view_layer.objects.active = obj
    obj.select_set(True)
    try:
        bpy.ops.object.shade_auto_smooth(angle=math.radians(angle))
    except Exception:
        bpy.ops.object.shade_smooth()


def rivet_row(prefix, start, end, count, radius=0.025, mat_=None, coll=None,
              axis='X', normal='Y'):
    """Ряд заклёпок вдоль произвольной линии. Возвращает объекты."""
    out = []
    start = Vector(start)
    end = Vector(end)
    for i in range(count):
        t = i / max(1, count - 1)
        p = start.lerp(end, t)
        rot = (math.radians(90), 0, 0) if normal == 'Y' else (0, math.radians(90), 0)
        if normal == 'Z':
            rot = (0, 0, 0)
        ob = cyl(prefix + str(i), radius, 0.018, loc=tuple(p), rot=rot,
                 verts=8, material=mat_, collection=coll)
        out.append(ob)
    return out


def bolt(prefix, loc, radius=0.03, mat_=None, coll=None):
    return cyl(prefix, radius, 0.03, loc=loc, rot=(math.radians(90), 0, 0),
               verts=6, material=mat_, collection=coll)


def glb_join(objs, name):
    """Объединяет только меши; curves и прочее игнорирует."""
    meshes = [o for o in objs if o and o.type == 'MESH' and o.name in bpy.data.objects]
    if not meshes:
        return None
    if len(meshes) == 1:
        meshes[0].name = name
        return meshes[0]
    bpy.ops.object.select_all(action='DESELECT')
    for o in meshes:
        o.select_set(True)
    bpy.context.view_layer.objects.active = meshes[0]
    bpy.ops.object.join()
    ob = bpy.context.object
    ob.name = name
    return ob


def track(name, start_x=-20.0, end_x=20.0, y=0.0, gauge=1.52, coll=None,
          ballast=True):
    """Участок пути: балласт, шпалы, два рельса. Возвращает один объект."""
    P = palette()
    parts = []
    length = end_x - start_x
    cx = (start_x + end_x) / 2
    if ballast:
        parts.append(box(name + '_ballast', (length, gauge + 2.6, 0.16),
                         (cx, y, -0.11), bevel=0.03,
                         material=P['concrete_d'], collection=coll))
    n = max(2, int(length / 0.68))
    for i in range(n):
        x = start_x + (i + 0.5) * length / n
        parts.append(box(f'{name}_sleeper{i}', (0.24, gauge + 1.1, 0.14),
                         (x, y, 0.03), bevel=0.01,
                         material=P['wood'], collection=coll))
    for side in (-1, 1):
        parts.append(box(f'{name}_rail_web{side}', (length, 0.055, 0.14),
                         (cx, y + side * gauge / 2, 0.20),
                         material=P['steel_dark'], collection=coll))
        parts.append(box(f'{name}_rail_head{side}', (length, 0.075, 0.05),
                         (cx, y + side * gauge / 2, 0.295),
                         material=P['steel'], collection=coll))
        parts.append(box(f'{name}_rail_foot{side}', (length, 0.14, 0.035),
                         (cx, y + side * gauge / 2, 0.135),
                         material=P['rust'], collection=coll))
    return glb_join(parts, name)


def pipe(name, points, radius=0.05, mat_=None, coll=None, resolution=3):
    """Труба как набор цилиндров и сфер в стыках. Меш, а не curve:
    предсказуемо экспортируется в glTF и корректно объединяется."""
    pts = [Vector(p) for p in points]
    parts = []
    for i in range(len(pts) - 1):
        a, b = pts[i], pts[i + 1]
        d = b - a
        length = d.length
        if length < 1e-5:
            continue
        mid = (a + b) / 2
        rot = d.to_track_quat('Z', 'Y').to_euler()
        parts.append(cyl(f'{name}_seg{i}', radius, length, tuple(mid), tuple(rot),
                         verts=10, material=mat_, collection=coll))
    for i, p in enumerate(pts):
        parts.append(sphere(f'{name}_joint{i}', radius * 1.05, tuple(p),
                            material=mat_, segments=10, rings=6, collection=coll))
    if not parts:
        return None
    if coll is None:
        return parts[0]
    # Все части уже в одной коллекции; возвращаем общий объект для удобства.
    return join(parts, name)


def cable(name, points, radius=0.018, mat_=None, coll=None):
    return pipe(name, points, radius, mat_ or palette()['rubber'], coll)


def ladder(name, loc, height, width=0.42, rails=2, rungs=7, mat_=None, coll=None):
    """Приставная/навесная лестница в плоскости XZ, стоит вдоль Z."""
    x, y, z = loc
    parts = []
    for side in (-1, 1):
        parts.append(box(name + '_rail', (0.05, 0.05, height),
                         (x + side * width / 2, y, z + height / 2), material=mat_, collection=coll))
    for i in range(rungs):
        t = (i + 0.5) / rungs
        parts.append(box(name + '_rung', (width, 0.035, 0.035),
                         (x, y, z + t * height), material=mat_, collection=coll))
    return parts


def panel_grid(name, area_size, cols, rows, thickness=0.012, mat_=None,
               coll=None, loc=(0, 0, 0), rot=(0, 0, 0)):
    """Набор выступающих панелей: создаёт ощущение сборной брони."""
    parts = []
    w, h = area_size
    for i in range(cols):
        for j in range(rows):
            px = -w / 2 + (i + 0.5) * w / cols
            pz = -h / 2 + (j + 0.5) * h / rows
            parts.append(box(name + f'_{i}_{j}',
                             (w / cols - 0.02, thickness, h / rows - 0.02),
                             (loc[0] + px, loc[1], loc[2] + pz), rot=rot,
                             bevel=0.006, material=mat_, collection=coll))
    return parts


def grille(name, loc, size, cols=8, mat_=None, coll=None, rot=(0, 0, 0)):
    """Решётка: рамка + вертикальные ламели."""
    w, h, d = size
    parts = [box(name + '_frame', (w, d, 0.04), (loc[0], loc[1], loc[2] + h / 2),
                 rot=rot, material=mat_, collection=coll),
             box(name + '_frame2', (w, d, 0.04), (loc[0], loc[1], loc[2] - h / 2),
                 rot=rot, material=mat_, collection=coll)]
    for i in range(cols):
        px = -w / 2 + (i + 0.5) * w / cols
        parts.append(box(name + f'_slat{i}', (w / cols * 0.45, d * 0.8, h),
                         (loc[0] + px, loc[1], loc[2]), rot=rot,
                         material=mat_, collection=coll))
    return parts


def wheel(name, loc, radius=0.62, width=0.16, mat_=None, coll=None, spokes=10):
    """Колесо с ободом, диском, спицами и ступицей."""
    x, y, z = loc
    parts = []
    parts.append(cyl(name + '_tyre', radius, width,
                     (x, y, z), (math.radians(90), 0, 0), verts=32,
                     material=mat_, bevel=0.02, collection=coll))
    parts.append(cyl(name + '_disc', radius * 0.82, width * 0.55,
                     (x, y + 0.01, z), (math.radians(90), 0, 0), verts=24,
                     material=mat_, collection=coll))
    for s in range(spokes):
        a = s / spokes * math.tau
        parts.append(box(name + f'_spoke{s}', (radius * 0.7, 0.05, 0.06),
                         (x + math.cos(a) * radius * 0.38, y,
                          z + math.sin(a) * radius * 0.38),
                         rot=(0, -a, 0), material=mat_, collection=coll))
    parts.append(cyl(name + '_hub', radius * 0.18, width * 1.5,
                     (x, y, z), (math.radians(90), 0, 0), verts=16,
                     material=mat_, collection=coll))
    return parts


# ----------------------------------------------------------------------------
# Свет, камеры, рендер
# ----------------------------------------------------------------------------
def studio_setup(floor=True, bg=(0.045, 0.05, 0.055)):
    scn = bpy.context.scene
    world = bpy.data.worlds.new('W_Studio')
    scn.world = world
    world.use_nodes = True
    world.node_tree.nodes['Background'].inputs['Color'].default_value = (*bg, 1)
    world.node_tree.nodes['Background'].inputs['Strength'].default_value = 0.35

    if floor:
        bpy.ops.mesh.primitive_plane_add(size=200, location=(0, 0, -0.001))
        fl = bpy.context.object
        fl.name = 'StudioFloor'
        set_material(fl, mat('M_StudioFloor', (0.09, 0.09, 0.095), 0.55, 0.0))

    def area(name, loc, rot, energy, size, color=(1, 1, 1)):
        ld = bpy.data.lights.new(name, 'AREA')
        ld.energy = energy
        ld.shape = 'RECTANGLE'
        ld.size = size[0]
        ld.size_y = size[1]
        ld.color = color
        ob = bpy.data.objects.new(name, ld)
        ob.location = loc
        ob.rotation_euler = rot
        scn.collection.objects.link(ob)
        return ob

    key = area('KeyLight', (6, -8, 9), (math.radians(52), 0, math.radians(35)),
               4200, (7, 5), (1.0, 0.86, 0.68))
    fill = area('FillLight', (-8, -4, 4), (math.radians(70), 0, math.radians(-60)),
                1500, (6, 6), (0.55, 0.75, 0.95))
    rim = area('RimLight', (2, 9, 6), (math.radians(-65), 0, math.radians(15)),
               3200, (5, 3), (1.0, 0.62, 0.35))
    return key, fill, rim


def camera(name, loc, look_at=(0, 0, 1.5), lens=52):
    cd = bpy.data.cameras.new(name)
    cd.lens = lens
    cam = bpy.data.objects.new(name, cd)
    bpy.context.scene.collection.objects.link(cam)
    cam.location = loc
    d = Vector(look_at) - Vector(loc)
    cam.rotation_euler = d.to_track_quat('-Z', 'Y').to_euler()
    return cam


def render_to(path, cam, res=(1100, 720), samples=48):
    scn = bpy.context.scene
    for eng in ('BLENDER_EEVEE_NEXT', 'BLENDER_EEVEE'):
        try:
            scn.render.engine = eng
            break
        except Exception:
            continue
    try:
        scn.eevee.taa_render_samples = samples
        scn.eevee.use_raytracing = True
    except Exception:
        pass
    scn.render.resolution_x, scn.render.resolution_y = res
    scn.render.resolution_percentage = 100
    scn.render.film_transparent = False
    scn.render.filepath = path
    scn.render.image_settings.file_format = 'PNG'
    scn.camera = cam
    try:
        scn.view_settings.view_transform = 'AgX'
        scn.view_settings.look = 'AgX - Punchy'
        scn.view_settings.exposure = 0.35
    except Exception:
        pass
    bpy.ops.render.render(write_still=True)


def export_glb(path, selected_only=False):
    os.makedirs(os.path.dirname(path), exist_ok=True)
    if not selected_only:
        bpy.ops.object.select_all(action='DESELECT')
    bpy.ops.export_scene.gltf(
        filepath=path,
        export_format='GLB',
        use_selection=selected_only,
        export_apply=True,
        export_yup=True,
        export_cameras=False,
        export_lights=False,
    )
