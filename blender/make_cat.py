"""Builds the clay cat and exports it for the app.

Run:  /Applications/Blender.app/Contents/MacOS/Blender -b --factory-startup -P blender/make_cat.py

The cat faces -Y, Z is up, feet are at z=0. The app animates objects BY NAME
(body, head, leg_FL, tail_1, eye_L ...), rotating each around its origin, so
reshape and recolour freely but keep the names, parents and origins.
"""
import math, os, sys
from mathutils import Vector, Matrix

sys.path.insert(0, os.path.dirname(os.path.abspath(__file__)))
from clay import add, blob, material, noodle, save

COAT = material("coat", "F2994A")
STRIPE = material("stripe", "C9651F")
CREAM = material("cream", "FFF1DC")
PINK = material("pink", "F58F98")
EYE = material("eye", "231A18", 0.12)
SHINE = material("shine", "FFFFFF", 0.3)
GADGET = material("gadget", "4F7DF0", 0.4)
CUSHION = material("cushion", "2E3350")
WATER = material("water", "7CCBFF", 0.15)
ALERT = material("alert", "F2464B", 0.4)


# ---- body -----------------------------------------------------------------
BC, BR = Vector((0, 0.02, 0.62)), Vector((0.53, 0.70, 0.48))
HIP = (0, 0.36, 0.36)


def pear(p):  # chubbier behind, a bit saggy underneath
    k = 1 + 0.10 * p.y
    return Vector((p.x * k, p.y, p.z * k))


def on_body(y, ang, lift=1.0):
    """Point on the body surface; ang=0 is the spine, +-90deg the flanks."""
    s = math.sqrt(max(0, 1 - y * y))
    p = pear(Vector((math.sin(ang) * s, y, math.cos(ang) * s))) * lift
    return BC + Vector((p.x * BR.x, p.y * BR.y, p.z * BR.z))


add("body", blob(BC, BR, pear, 72), COAT, HIP)
add("belly", blob(BC + Vector((0, -0.09, -0.10)), BR * 0.91, pear, 72), CREAM, HIP, "body")
for i, y in enumerate((-0.12, 0.22, 0.54)):
    w = math.radians((62, 70, 60)[i])
    add(f"stripe_body_{i}", noodle([on_body(y + 0.05 * math.cos(3 * t), t, 0.995)
        for t in [w * (j / 12 - 1) for j in range(25)]], 0.062), STRIPE, HIP, "body")

# ---- legs -----------------------------------------------------------------
for name, x, y in (("FL", 0.27, -0.36), ("FR", -0.27, -0.36), ("BL", 0.31, 0.40), ("BR", -0.31, 0.40)):
    pivot = (x, y, 0.42)
    fat = 0.165 if name[0] == "F" else 0.19
    add(f"leg_{name}", blob((x, y, 0.29), (fat, fat, 0.27)), COAT, pivot, "body")
    add(f"paw_{name}", blob((x, y - 0.05, 0.105), (fat * 1.08, fat * 1.3, 0.115)), CREAM, pivot, f"leg_{name}")

# ---- tail: a chain, so it can curl -----------------------------------------
TAIL = [Vector((0, 0.62 + 0.15 * i, 0.74 + 0.035 * i * i)) for i in range(7)]
for i in range(6):
    a, b = TAIL[i], TAIL[i + 1]
    d = b - a
    add(f"tail_{i+1}", blob((a + b) / 2, (0.115, 0.115, d.length / 2 + 0.085), seg=24,
        rot=d.to_track_quat("Z", "Y").to_matrix()),
        CREAM if i == 5 else (STRIPE if i in (1, 3) else COAT), a, f"tail_{i}" if i else "body")

# ---- head -----------------------------------------------------------------
HC, HR = Vector((0, -0.62, 1.20)), Vector((0.62, 0.52, 0.50))
NECK = (0, -0.46, 0.92)


def cheeks(p):  # wide at the cheeks, flatter on top
    k = 1 + 0.09 * max(0, -p.z) * (1 - max(0, -p.z)) * 4 * 0.6
    return Vector((p.x * k, p.y, p.z * (0.96 if p.z > 0 else 1)))


def on_face(x, z, lift=1.0):
    """Point on the front of the head from unit x/z."""
    p = cheeks(Vector((x, -math.sqrt(max(0, 1 - x * x - z * z)), z))) * lift
    return HC + Vector((p.x * HR.x, p.y * HR.y, p.z * HR.z))


add("head", blob(HC, HR, cheeks, 56), COAT, NECK, "body")


def ear_shape(p):  # squashed ball pulled into a soft point
    t = (p.z + 1) / 2
    k = (1 - t) ** 0.62 * 1.25 + 0.10 * (1 - t) if t < 1 else 0
    r = math.hypot(p.x, p.y) or 1
    return Vector((p.x / r * k * min(1, r * 3), p.y / r * k * min(1, r * 3), p.z))


for side, s in (("L", 1), ("R", -1)):
    tilt = Matrix.Rotation(s * 0.36, 3, "Y")
    base = (s * 0.36, -0.60, 1.54)
    add(f"ear_{side}", blob((s * 0.41, -0.60, 1.68), (0.20, 0.12, 0.25), ear_shape, rot=tilt), COAT, base, "head")
    add(f"ear_in_{side}", blob((s * 0.405, -0.665, 1.665), (0.125, 0.085, 0.18), ear_shape, rot=tilt), PINK, base, f"ear_{side}")

    e = on_face(s * 0.42, 0.05, 0.97)
    add(f"eye_{side}", blob(e, (0.088, 0.055, 0.118)), EYE, e, "head")
    add(f"shine_{side}", blob(e + Vector((0.030, -0.048, 0.045)), (0.030, 0.016, 0.034), seg=16), SHINE, e, f"eye_{side}")
    # closed eyelid: a happy little arc, hidden by the app unless asleep
    add(f"shut_{side}", noodle([on_face(s * 0.42 + 0.15 * math.cos(t), 0.04 - 0.09 * math.sin(t), 1.005)
        for t in [math.pi * j / 12 for j in range(13)]], 0.024), EYE, e, "head")

    add(f"blush_{side}", blob(on_face(s * 0.66, -0.24, 0.965), (0.095, 0.05, 0.058), seg=24,
        rot=Matrix.Rotation(s * 0.75, 3, "Z")), PINK, NECK, "head")
    add(f"muzzle_{side}", blob(on_face(s * 0.125, -0.30, 0.955), (0.125, 0.085, 0.095), seg=28), CREAM, NECK, "head")
    for j, dz in enumerate((0.05, -0.05)):
        a = on_face(s * 0.74, -0.16 + dz, 1.0)
        add(f"whisker_{side}{j}", noodle([a + Vector((s * 0.27 * t, -0.05 * t, dz * 1.3 * t)) for t in (0, .25, .5, .75, 1)],
            0.013, sides=8), CREAM, NECK, "head")
    add(f"stripe_cheek_{side}", noodle([on_face(s * x, 0.12 + 0.10 * (x - .7), 1.0) for x in (.78, .83, .88, .93, .965)],
        0.036), STRIPE, NECK, "head")

add("nose", blob(on_face(0, -0.17, 1.035), (0.055, 0.04, 0.038), seg=20), PINK, NECK, "head")
for i, x in enumerate((-0.24, 0, 0.24)):
    top = 0.90 if i == 1 else 0.84
    bot = 0.46 if i == 1 else 0.58
    add(f"stripe_head_{i}", noodle([on_face(x * (0.75 + 0.25 * j / 10), bot + (top - bot) * j / 10, 1.0) for j in range(11)],
        0.045), STRIPE, NECK, "head")

# ---- things the app shows when the laptop is busy, tired or musical ----------
BAND = 0.42  # behind the ears
band = [Vector((0.625 * math.cos(t), -BAND, HC.z + 0.56 * math.sin(t))) for t in [math.pi * j / 32 for j in range(33)]]
add("headphones", noodle(band, 0.05, taper=False), GADGET, NECK, "head")
for side, s in (("L", 1), ("R", -1)):
    add(f"cup_{side}", blob((s * 0.665, -0.48, 1.17), (0.085, 0.17, 0.19), seg=28), GADGET, NECK, "headphones")
    add(f"pad_{side}", blob((s * 0.615, -0.49, 1.17), (0.075, 0.195, 0.215), seg=28), CUSHION, NECK, "headphones")


def drop(p):  # teardrop, point up
    k = 1 if p.z < 0 else (1 - p.z) ** 0.55
    r = math.hypot(p.x, p.y) or 1
    w = math.sqrt(max(0, 1 - p.z * p.z)) * k
    return Vector((p.x / r * w, p.y / r * w, p.z * (1.5 if p.z > 0 else 1)))


for i, (x, z) in enumerate(((0.62, 0.52), (-0.66, 0.44), (0.22, 0.72))):
    at = on_face(x, z, 1.10)
    add(f"sweat_{i+1}", blob(at, (0.10, 0.08, 0.105), drop, 24), WATER, at, "head")


def brick(p):  # ball squared off into a rounded box
    return Vector([math.copysign(abs(c) ** 0.35, c) for c in p])


SIGN = Vector((0, -0.45, 2.12))
add("battery", blob(SIGN, (0.27, 0.07, 0.145), brick, 32), SHINE, SIGN)
add("sign_nub", blob(SIGN + Vector((0.30, 0, 0)), (0.04, 0.05, 0.065), brick, 16), SHINE, SIGN, "battery")
add("sign_well", blob(SIGN + Vector((0, -0.035, 0)), (0.225, 0.05, 0.10), brick, 32), CUSHION, SIGN, "battery")
add("sign_bar", blob(SIGN + Vector((-0.145, -0.07, 0)), (0.055, 0.035, 0.075), brick, 20), ALERT, SIGN, "battery")

save("cat", ("body", "head", "leg_", "tail_", "ear_L", "ear_R", "eye_", "shut_", "headphones", "sweat_", "battery"))
