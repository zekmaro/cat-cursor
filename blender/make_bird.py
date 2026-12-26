"""Builds the bird that visits.  It faces -Y and stands on z=0.

Run:  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/make_bird.py

The app moves bird, wing_L, wing_R, leg_L, leg_R, tail and eye_* by name.
"""
import math, os, sys
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from clay import add, blob, material, noodle, save

BLUE = material("feather", "62B1EA")
DEEP = material("wing", "3E86C6")
BELLY = material("belly", "FFF0DA")
BEAK = material("beak", "F7A440")
EYE = material("eye", "231A18", 0.12)
SHINE = material("shine", "FFFFFF", 0.3)
PINK = material("pink", "F58F98")

C, R = Vector((0, 0, 0.47)), Vector((0.34, 0.37, 0.35))
HIP = (0, 0.02, 0.22)


def plump(p):  # rounder below, a little pointed behind
    k = 1 - 0.12 * max(0, p.z)
    return Vector((p.x * k, p.y * (1 + 0.18 * max(0, p.y)), p.z))


def front(x, z, lift=1.0):
    p = plump(Vector((x, -math.sqrt(max(0, 1 - x * x - z * z)), z))) * lift
    return C + Vector((p.x * R.x, p.y * R.y, p.z * R.z))


add("bird", blob(C, R, plump, 48), BLUE, HIP)
add("tummy", blob(C + Vector((0, -0.055, -0.075)), R * 0.90, plump, 48), BELLY, HIP, "bird")
add("beak", blob(front(0, 0.12, 1.08), (0.062, 0.095, 0.045), seg=20), BEAK, HIP, "bird")
for i, (x, lean) in enumerate(((-0.05, -0.5), (0.0, 0.0), (0.05, 0.5))):
    add(f"tuft_{i}", noodle([Vector((x + lean * 0.10 * t, 0.02 + 0.07 * t, 0.79 + 0.13 * t)) for t in (0, .3, .6, .85, 1)], 0.03), DEEP, HIP, "bird")
add("tail", blob((0, 0.50, 0.52), (0.11, 0.21, 0.045), rot=Matrix.Rotation(0.45, 3, "X"), seg=24), DEEP, (0, 0.34, 0.46), "bird")

for side, s in (("L", 1), ("R", -1)):
    e = front(s * 0.46, 0.27, 0.98)
    add(f"eye_{side}", blob(e, (0.042, 0.034, 0.052), seg=20), EYE, e, "bird")
    add(f"shine_{side}", blob(e + Vector((0.013, -0.028, 0.02)), (0.014, 0.01, 0.016), seg=12), SHINE, e, f"eye_{side}")
    add(f"cheek_{side}", blob(front(s * 0.60, 0.02, 0.97), (0.05, 0.03, 0.034), seg=16, rot=Matrix.Rotation(s * 0.7, 3, "Z")), PINK, HIP, "bird")
    shoulder = (s * 0.31, -0.02, 0.62)
    add(f"wing_{side}", blob((s * 0.345, 0.08, 0.46), (0.055, 0.23, 0.17), rot=Matrix.Rotation(-0.35, 3, "X"), seg=28), DEEP, shoulder, "bird")
    hip = (s * 0.13, 0.0, 0.20)
    add(f"leg_{side}", noodle([(s * 0.13, 0.0, z) for z in (0.22, 0.15, 0.08, 0.03)], 0.026, taper=False), BEAK, hip, "bird")
    for j, a in enumerate((-0.5, 0, 0.5)):
        add(f"toe_{side}{j}", noodle([(s * 0.13 + math.sin(a) * 0.13 * t, -math.cos(a) * 0.13 * t, 0.025) for t in (0, .4, .7, 1)], 0.026), BEAK, hip, f"leg_{side}")

save("bird", ("bird", "wing_", "leg_", "tail", "eye_"))
