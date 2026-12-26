"""Tools for modelling with clay-like blobs and noodles. Importing this starts an empty scene."""
import math, os, sys
import bpy, bmesh
from mathutils import Vector, Matrix

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
bpy.ops.wm.read_factory_settings(use_empty=True)
scene = bpy.context.scene


def material(name, hex_, rough=0.75):
    m = bpy.data.materials.new(name)
    m.use_nodes = True
    rgb = [int(hex_[i:i + 2], 16) / 255 for i in (0, 2, 4)]
    lin = [c / 12.92 if c <= 0.04045 else ((c + 0.055) / 1.055) ** 2.4 for c in rgb]
    b = next(n for n in m.node_tree.nodes if n.type == "BSDF_PRINCIPLED")
    b.inputs["Base Color"].default_value = (*lin, 1)
    b.inputs["Roughness"].default_value = rough
    m.diffuse_color = (*lin, 1)
    return m


objects = {}


def add(name, mesh, mat, pivot, parent=None):
    """Mesh is in world coordinates; pivot becomes the object's origin."""
    pivot = Vector(pivot)
    mesh.transform(Matrix.Translation(-pivot))
    mesh.materials.append(mat)
    for p in mesh.polygons:
        p.use_smooth = True
    ob = bpy.data.objects.new(name, mesh)
    scene.collection.objects.link(ob)
    ob["pivot"] = tuple(pivot)
    if parent:
        ob.parent = objects[parent]
        ob.location = pivot - Vector(objects[parent]["pivot"])
    else:
        ob.location = pivot
    objects[name] = ob
    return ob


def blob(center, radii, shape=None, seg=40, rot=None):
    """Sphere scaled to radii; shape(v) can push unit-sphere points around."""
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=seg, v_segments=seg // 2, radius=1)
    for v in bm.verts:
        p = shape(v.co.copy()) if shape else v.co
        p = Vector((p.x * radii[0], p.y * radii[1], p.z * radii[2]))
        v.co = (rot @ p if rot else p) + Vector(center)
    me = bpy.data.meshes.new("m")
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    bm.to_mesh(me)
    bm.free()
    return me


def noodle(points, radius, taper=True, sides=12):
    """A rolled strand of clay through the points."""
    pts = [Vector(p) for p in points]
    bm = bmesh.new()
    rings, n = [], len(pts)
    for i, p in enumerate(pts):
        t = (pts[min(i + 1, n - 1)] - pts[max(i - 1, 0)]).normalized()
        a = t.orthogonal().normalized() if not rings else (prev - t * prev.dot(t)).normalized()
        prev = a
        b = t.cross(a)
        u = i / (n - 1)
        r = radius * (max(0.0, math.sin(math.pi * (0.04 + 0.92 * u))) ** 0.55 if taper else 1)
        rings.append([bm.verts.new(p + (a * math.cos(k * math.tau / sides) + b * math.sin(k * math.tau / sides)) * r)
                      for k in range(sides)])
    for r0, r1 in zip(rings, rings[1:]):
        for k in range(sides):
            bm.faces.new((r0[k], r0[(k + 1) % sides], r1[(k + 1) % sides], r1[k]))
    bm.faces.new(rings[0])
    bm.faces.new(rings[-1])
    bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
    me = bpy.data.meshes.new("m")
    bm.to_mesh(me)
    bm.free()
    return me


def merge(names):
    """Join pieces that never move on their own into the named parents, so there is less to draw."""
    keep = lambda n: n.startswith(names)
    for ob in [o for o in objects.values() if keep(o.name)]:
        kids = [c for c in ob.children if not keep(c.name)]
        if kids:
            with bpy.context.temp_override(active_object=ob, object=ob, selected_objects=[ob] + kids,
                                           selected_editable_objects=[ob] + kids):
                bpy.ops.object.join()


def save(name, moving):
    """Write blender/<name>.blend with every piece separate, then Resources/<name>.usdc merged."""
    for ob in objects.values():
        del ob["pivot"]
    bpy.ops.wm.save_as_mainfile(filepath=os.path.join(ROOT, "blender", name + ".blend"))
    merge(moving)
    bpy.ops.wm.usd_export(filepath=os.path.join(ROOT, "Resources", name + ".usdc"),
                          export_animation=False, export_materials=True, generate_preview_surface=True,
                          convert_orientation=False, root_prim_path="/" + name)
    print("EXPORTED", name, len(scene.objects), "parts,", sum(len(o.data.polygons) for o in scene.objects), "faces")
