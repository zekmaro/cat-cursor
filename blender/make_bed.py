"""Builds the cat bed.  The bed's front faces -Y, it stands on z=0 and is centred on the origin.

Run:  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/make_bed.py
"""
import math, os, sys
import bpy, bmesh
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from clay import add, blob, material, save

WOOL = material("wool", "5E9FA3")
CUSHION = material("cushion", "FBE6CF")
PATCH = material("patch", "FFF6E8")

WIDE, DEEP = 1.22, 1.12     # centre line of the rim


def rim_height(a):  # low at the front so the cat shows, high at the back
    return 0.27 + 0.11 * (0.5 + 0.5 * math.sin(a)) ** 1.5


def rim(a, b, puff=1.0):
    """Point on the rim: a goes round the bed (-90deg is the front), b round the roll."""
    h, thick = rim_height(a), 0.24
    lump = 1 + 0.035 * math.cos(a * 14)
    out = math.cos(b) * thick * lump * puff
    return Vector(((WIDE + out) * math.cos(a), (DEEP + out) * math.sin(a), h + math.sin(b) * h * lump * puff))


bm = bmesh.new()
N, M = 168, 20
grid = [[bm.verts.new(rim(math.tau * i / N, math.tau * j / M)) for j in range(M)] for i in range(N)]
for i in range(N):
    for j in range(M):
        bm.faces.new((grid[i][j], grid[(i + 1) % N][j], grid[(i + 1) % N][(j + 1) % M], grid[i][(j + 1) % M]))
bmesh.ops.recalc_face_normals(bm, faces=bm.faces)
me = bpy.data.meshes.new("rim")
bm.to_mesh(me)
bm.free()
add("bed", me, WOOL, (0, 0, 0))
add("pillow", blob((0, 0, 0.0), (1.14, 1.04, 0.11), seg=48), CUSHION, (0, 0, 0), "bed")

# paw print on the front
for i, (x, up, r) in enumerate(((0, 0.0, 0.105), (-0.13, 0.62, 0.05), (0, 0.82, 0.055), (0.13, 0.62, 0.05))):
    a = -math.pi / 2 + x / WIDE
    p = rim(a, -0.12 + up, 1.0)
    tilt = Matrix.Rotation(-(-0.12 + up), 3, "X")
    add(f"print_{i}", blob(p, (r * 1.15, 0.03, r * 0.9 if i == 0 else r * 1.2), seg=20, rot=tilt), PATCH, (0, 0, 0), "bed")

save("bed", ("bed",))
