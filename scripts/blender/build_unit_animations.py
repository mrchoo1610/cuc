"""
Blender 5.2 script for Combat Urban City - rifle / combat animation set for the
SWAT & Soldier rigs (both share the same bone names).

Authors upper-body animations procedurally (analytic FK + 2-bone arm IK, baked to
quaternion keyframes) on the unit skeleton and exports them as a GLB animation library.

Animations (30 fps):
  Rifle_Aim           loop   shouldered two-hand rifle hold with breathing sway
  Rifle_Shoot         shot   recoil kick (fire as one-shot over Rifle_Aim)
  Rifle_Reload        shot   mag out -> pouch -> mag in -> slap
  Rifle_Aim_Injured   loop   sagging, trembling one-arm-weak hold
  Bandage_Loop        loop   hunched, hands wrapping a bandage in front of the belly

Run:
  blender -b -P build_unit_animations.py            # build + export
  blender -b -P build_unit_animations.py -- preview <out_dir>   # also render preview stills
"""

import math
import os
import sys

import bpy
from mathutils import Quaternion, Vector

SRC = r"D:/Games/CUC/assets/models/units/swat.glb"
SRC_SOLDIER = r"D:/Games/CUC/assets/models/units/soldier.glb"
OUT_BLEND = r"D:/Games/CUC/assets/blender/unit_animations.blend"
OUT_GLB = r"D:/Games/CUC/assets/animations/RifleAnimations.glb"
FPS = 30

WX = Vector((1, 0, 0))  # character left (+X), right is -X
WY = Vector((0, 1, 0))  # backwards (character faces -Y)
WZ = Vector((0, 0, 1))
BONE_Y = Vector((0, 1, 0))  # every limb bone in this rig points along its local +Y

# Bones we key (everything else is left to the base locomotion layer)
KEYED = [
    "Torso", "Chest", "Neck", "Head",
    "Shoulder.L", "UpperArm.L", "LowerArm.L", "Hand.L",
    "Shoulder.R", "UpperArm.R", "LowerArm.R", "Hand.R",
]


def rotq(axis, deg):
    return Quaternion(axis, math.radians(deg))


# ----------------------------------------------------------------------------
# Rest data + analytic FK
# ----------------------------------------------------------------------------
class Rest:
    def __init__(self, arm):
        mw = arm.matrix_world
        rot = mw.to_3x3().normalized()
        self.order, self.par, self.R, self.H = [], {}, {}, {}

        def visit(b):
            self.order.append(b.name)
            self.par[b.name] = b.parent.name if b.parent else None
            self.R[b.name] = (rot @ b.matrix_local.to_3x3().normalized()).to_quaternion()
            self.H[b.name] = mw @ b.head_local
            for c in b.children:
                visit(c)

        for b in arm.data.bones:
            if b.parent is None:
                visit(b)


class Pose:
    def __init__(self, rest):
        self.r = rest
        self.Rd, self.P = {}, {}

    def _inh(self, n):
        p = self.r.par[n]
        if p is None:
            return self.r.R[n].copy()
        return self.Rd[p] @ self.r.R[p].inverted() @ self.r.R[n]

    def pos(self, n):
        p = self.r.par[n]
        if p is None:
            return self.r.H[n].copy()
        rel = self.Rd[p] @ self.r.R[p].inverted()
        return self.P[p] + rel @ (self.r.H[n] - self.r.H[p])

    def delta(self, n, dq):
        """Apply a world-frame rotation on top of what the bone inherits."""
        self.Rd[n] = dq @ self._inh(n)
        self.P[n] = self.pos(n)

    def inherit(self, n):
        self.delta(n, Quaternion())

    def aim(self, n, direction, twist=0.0):
        inh = self._inh(n)
        cur = inh @ BONE_Y
        r = cur.rotation_difference(direction.normalized()) @ inh
        if twist:
            r = Quaternion(r @ BONE_Y, math.radians(twist)) @ r
        self.Rd[n] = r
        self.P[n] = self.pos(n)

    def local(self, n):
        p = self.r.par[n]
        if p is None:
            return self.r.R[n].inverted() @ self.Rd[n]
        return self.r.R[n].inverted() @ self.r.R[p] @ self.Rd[p].inverted() @ self.Rd[n]

    def arm_ik(self, side, target, pole, hand_dir=None, tw_ua=0.0, tw_la=0.0, tw_h=0.0):
        ua, la, h = "UpperArm." + side, "LowerArm." + side, "Hand." + side
        S = self.pos(ua)
        l1 = (self.r.H[la] - self.r.H[ua]).length
        l2 = (self.r.H[h] - self.r.H[la]).length
        d = target - S
        dist = min(max(d.length, abs(l1 - l2) + 1e-3), (l1 + l2) * 0.995)
        u = d.normalized()
        T = S + u * dist
        a = (l1 * l1 - l2 * l2 + dist * dist) / (2 * dist)
        hgt = math.sqrt(max(l1 * l1 - a * a, 0.0))
        pv = pole - u * pole.dot(u)
        pv.normalize()
        E = S + u * a + pv * hgt
        self.aim(ua, E - S, tw_ua)
        self.aim(la, T - E, tw_la)
        self.aim(h, hand_dir if hand_dir is not None else (T - E), tw_h)
        return T


def ss(x):
    x = min(max(x, 0.0), 1.0)
    return x * x * (3 - 2 * x)


def path(keys, t):
    """Piecewise smoothstep through (time, Vector) keys."""
    if t <= keys[0][0]:
        return keys[0][1].copy()
    for (t0, v0), (t1, v1) in zip(keys, keys[1:]):
        if t <= t1:
            return v0.lerp(v1, ss((t - t0) / max(t1 - t0, 1e-6)))
    return keys[-1][1].copy()


# ----------------------------------------------------------------------------
# Pose builders. All offsets are in meters, world axes (X left, -Y forward, Z up)
# relative to the *posed* chest origin so the weapon follows the torso.
# ----------------------------------------------------------------------------
WEAPON_OFF = Vector((-0.127, -0.506, 0.212))   # weapon centre rel. chest
R_GRIP = Vector((0.018, 0.153, -0.131))        # right hand rel. weapon centre
L_FORE = Vector((0.0, 0.056, -0.100))          # left hand rel. weapon centre (fore-end)
STANCE_YAW = -36.0                             # body turned so left shoulder leads


def build_pose(rest, p):
    """p: dict of parameters -> Pose. Missing keys use defaults."""
    g = lambda k, d=0.0: p.get(k, d)
    pose = Pose(rest)
    for n in rest.order:
        if n == "Torso":
            pose.delta(n, rotq(WZ, g("yaw") * 0.4) @ rotq(WX, g("pitch") * 0.45) @ rotq(WY, g("roll") * 0.4))
        elif n == "Chest":
            pose.delta(n, rotq(WZ, g("yaw") * 0.6) @ rotq(WX, g("pitch") * 0.55) @ rotq(WY, g("roll") * 0.6))
        elif n == "Neck":
            pose.delta(n, rotq(WZ, g("head_yaw") * 0.4) @ rotq(WX, g("head_pitch") * 0.4) @ rotq(WY, g("head_roll") * 0.4))
        elif n == "Head":
            pose.delta(n, rotq(WZ, g("head_yaw") * 0.6) @ rotq(WX, g("head_pitch") * 0.6) @ rotq(WY, g("head_roll") * 0.6))
        elif n.startswith("Shoulder."):
            side = n[-1]
            sgn = 1.0 if side == "L" else -1.0
            pose.delta(n, rotq(WZ, sgn * g("shrug_fwd")) @ rotq(WY, sgn * g("shrug_up")))
        elif n.startswith("UpperArm."):
            continue  # handled by IK below once Chest/Shoulders are posed
        elif n in ("LowerArm.L", "LowerArm.R", "Hand.L", "Hand.R"):
            continue
        else:
            pose.inherit(n)
        # arms are solved right after their shoulder so children order stays valid
        if n.startswith("Shoulder."):
            side = n[-1]
            origin = pose.P["Chest"]
            tgt = origin + g("L_t" if side == "L" else "R_t", Vector((0, 0, 0)))
            pole = g("L_pole" if side == "L" else "R_pole", Vector((0.7, 0.4, -0.6) if side == "L" else (-0.7, 0.4, -0.6)))
            hdir = g("L_hand" if side == "L" else "R_hand", None)
            pose.arm_ik(
                side, tgt, pole, hdir,
                g(side + "_tw_ua"), g(side + "_tw_la"), g(side + "_tw_h"),
            )
    return pose


def aim_targets(sway=Vector((0, 0, 0)), drop=0.0, kick=0.0, extra=Vector((0, 0, 0))):
    """Right/left hand targets (chest relative) for the shouldered rifle."""
    w = WEAPON_OFF + sway + Vector((0, kick, -drop)) + extra
    return w + R_GRIP, w + L_FORE


# default parameter set for the shouldered rifle hold
def aim_params(sway=Vector((0, 0, 0)), drop=0.0, kick=0.0, pitch=0.0, yaw=0.0, extra=None):
    rt, lt = aim_targets(sway, drop, kick, extra or Vector((0, 0, 0)))
    fwd = Vector((0.04, -1.0, -0.03))
    return {
        "yaw": STANCE_YAW + yaw, "pitch": pitch,
        "head_yaw": -STANCE_YAW * 0.92, "head_pitch": 0.0, "head_roll": -5.0,
        "R_t": rt, "L_t": lt, "R_hand": fwd, "L_hand": Vector((-0.20, -1.0, -0.05)),
        "R_pole": Vector((-0.55, 0.6, -0.8)), "L_pole": Vector((0.45, 0.4, -0.9)),
        "shrug_fwd": 0.0,
    }


# ----------------------------------------------------------------------------
# Animation definitions: name -> (frames, loop, fn(t_sec) -> params)
# ----------------------------------------------------------------------------
def anim_aim(t):
    ph = t / 2.0 * 2 * math.pi
    breath = math.sin(ph)
    sway = Vector((0.004 * math.sin(ph * 0.5), 0.003 * breath, 0.004 * breath))
    return aim_params(sway=sway, pitch=0.6 * breath, yaw=0.5 * math.sin(ph * 0.5))


def anim_aim_up(t):
    p = aim_params(drop=-0.025, pitch=-30.0)
    p["head_pitch"] = -18.0
    p["L_t"] = p["L_t"] + Vector((0.0, 0.03, 0.16))
    p["R_t"] = p["R_t"] + Vector((0.0, 0.02, 0.08))
    return p


def anim_aim_down(t):
    p = aim_params(drop=0.03, pitch=30.0)
    p["head_pitch"] = 16.0
    p["L_t"] = p["L_t"] + Vector((0.0, 0.03, -0.15))
    p["R_t"] = p["R_t"] + Vector((0.0, 0.02, -0.07))
    return p


def anim_aim_left(t):
    p = aim_params(yaw=26.0)
    p["head_yaw"] = p["head_yaw"] - 14.0
    return p


def anim_aim_right(t):
    p = aim_params(yaw=-26.0)
    p["head_yaw"] = p["head_yaw"] + 14.0
    return p


def anim_shoot(t):
    # 0.30s: sharp kick back + muzzle climb, ease out
    k = math.exp(-t * 14.0) * (1 - math.exp(-t * 140.0))
    p = aim_params(kick=0.045 * k, pitch=-2.2 * k, extra=Vector((0, 0, 0.018 * k)))
    p["head_pitch"] = -1.2 * k
    p["shrug_fwd"] = 2.0 * k
    return p


def anim_reload(t):
    T = 1.75
    base = aim_params()
    L = lambda v: WEAPON_OFF + v  # noqa: E731  (kept for readability)
    keys = [
        (0.00, WEAPON_OFF + L_FORE),
        (0.18, Vector((-0.13, -0.40, 0.02))),
        (0.40, Vector((-0.10, -0.34, -0.17))),
        (0.62, Vector((0.10, -0.22, -0.12))),
        (0.84, Vector((0.12, -0.20, -0.10))),
        (1.15, Vector((-0.12, -0.38, -0.04))),
        (1.30, Vector((-0.13, -0.40, 0.00))),
        (1.38, Vector((-0.13, -0.40, -0.03))),
        (1.46, Vector((-0.13, -0.40, 0.00))),
        (T, WEAPON_OFF + L_FORE),
    ]
    base["L_t"] = path(keys, t)
    # rifle dips and cants toward the shooter while the mag is swapped
    dip = ss(t / 0.25) - ss((t - 1.45) / 0.30)
    base["R_t"] = base["R_t"] + Vector((0.0, 0.03 * dip, -0.07 * dip))
    base["pitch"] = 5.0 * dip
    base["head_pitch"] = 14.0 * dip
    base["head_yaw"] = base["head_yaw"] - 8.0 * dip
    base["R_tw_la"] = -14.0 * dip
    base["R_tw_h"] = -10.0 * dip
    base["L_hand"] = Vector((0.0, -1.0, 0.0)) if 0.2 < t < 1.35 else base["L_hand"]
    return base


def anim_reload_crouch(t):
    # Compact reload tucked closer to the torso for crouching/cover posture
    p = anim_reload(t)
    dip = ss(t / 0.25) - ss((t - 1.45) / 0.30)
    p["pitch"] = p.get("pitch", 0.0) + 6.0 * dip
    p["L_t"] = p["L_t"] + Vector((0.02 * dip, 0.05 * dip, 0.04 * dip))
    p["R_t"] = p["R_t"] + Vector((0.0, 0.04 * dip, 0.03 * dip))
    return p


def anim_injured(t):
    ph = t / 2.0 * 2 * math.pi
    tremor = Vector((0.004 * math.sin(ph * 7.0), 0.0, 0.005 * math.sin(ph * 5.0 + 1.0)))
    sway = Vector((0.006 * math.sin(ph * 0.5), 0, 0.007 * math.sin(ph)))
    p = aim_params(sway=sway + tremor, drop=0.085, pitch=7.0 + 0.8 * math.sin(ph), yaw=6.0)
    p["head_pitch"] = 6.0
    p["head_roll"] = 7.0
    return p


def anim_bandage(t):
    T = 1.4
    ph = t / T * 2 * math.pi
    c = Vector((0.00, -0.30, -0.05))
    # right hand wraps in small ellipses around the left hand
    wrap = Vector((0.050 * math.cos(2 * ph), 0.010 * math.sin(2 * ph), 0.035 * math.sin(2 * ph)))
    lhand = Vector((0.07, -0.30, -0.03)) + Vector((0.006 * math.sin(ph), 0, 0.006 * math.cos(ph)))
    rhand = c + Vector((-0.04, 0, 0)) + wrap
    return {
        "yaw": 0.0, "pitch": 16.0 + 1.5 * math.sin(ph), "roll": 0.0,
        "head_pitch": 20.0, "head_yaw": 4.0 * math.sin(ph * 0.5),
        "R_t": rhand, "L_t": lhand,
        "R_hand": Vector((0.4, -1.0, -0.15)), "L_hand": Vector((-0.5, -1.0, -0.15)),
        "R_pole": Vector((-1.0, 0.3, -0.7)), "L_pole": Vector((1.0, 0.3, -0.7)),
        "shrug_fwd": 4.0,
    }


def _lerp_params(p0, p1, k):
    out = {}
    keys = set(p0.keys()) | set(p1.keys())
    for key in keys:
        v0 = p0.get(key, 0.0)
        v1 = p1.get(key, 0.0)
        if isinstance(v0, Vector) or isinstance(v1, Vector):
            a = v0 if isinstance(v0, Vector) else Vector((0, 0, 0))
            b = v1 if isinstance(v1, Vector) else Vector((0, 0, 0))
            out[key] = a.lerp(b, k)
        else:
            out[key] = float(v0) + (float(v1) - float(v0)) * k
    return out


def anim_aim_crawl(t):
    # Counter-pitch Torso/Chest AND hand orientation against horizontal prone Spine so barrel aims level forward
    p = aim_params(drop=0.0, pitch=-56.0)
    p["head_pitch"] = -28.0
    p["R_t"] = Vector((-0.10, -0.18, 0.36))
    p["L_t"] = Vector((-0.10, -0.26, 0.44))
    p["R_hand"] = Vector((0.04, -0.56, 0.83))
    p["L_hand"] = Vector((-0.16, -0.56, 0.83))
    p["L_pole"] = Vector((0.75, 0.35, -0.75))
    p["R_pole"] = Vector((-0.75, 0.35, -0.75))
    return p


def anim_bandage_enter(t):
    # 0.45s: sling rifle -> reach pouch at hip -> bring bandage to belly
    T = 0.45
    a = aim_params()
    b = anim_bandage(0.0)
    if t < 0.22:
        k = ss(t / 0.22)
        p = _lerp_params(a, b, k * 0.55)
        p["R_t"] = a["R_t"].lerp(Vector((-0.20, -0.10, -0.18)), k)
        return p
    k = ss((t - 0.22) / (T - 0.22))
    mid = _lerp_params(a, b, 0.55)
    mid["R_t"] = Vector((-0.20, -0.10, -0.18))
    return _lerp_params(mid, b, k)


def anim_bandage_exit(t):
    # 0.45s: finish wrap -> lift rifle back from sling to shoulder
    T = 0.45
    return _lerp_params(anim_bandage(0.0), aim_params(), ss(t / T))


def anim_aim_smg(t):
    # Compact CQB SMG hold: tucked closer along -Y/+Y barrel axis so Soldier elbows bend while keeping barrel straight
    ph = t / 2.0 * 2 * math.pi
    breath = math.sin(ph)
    sway = Vector((0.003 * math.sin(ph * 0.5), 0.002 * breath, 0.003 * breath))
    p = aim_params(sway=sway, drop=0.020, pitch=0.6 * breath, yaw=0.5 * math.sin(ph * 0.5), extra=Vector((0.0, 0.080, -0.015)))
    p["L_t"] = p["L_t"] + Vector((0.0, 0.030, 0.006))
    return p


def anim_sprint(t):
    # 0.67s loop matching mocap Sprint cadence: low-ready CQB carry across chest with subtle pump
    ph = t / 0.67 * 2 * math.pi
    pump = math.sin(ph)
    sway = Vector((0.015 * math.cos(ph), 0.020 + 0.012 * abs(pump), -0.095 + 0.014 * pump))
    p = aim_params(sway=sway, pitch=12.0 + 2.0 * pump, yaw=18.0 + 3.0 * math.cos(ph))
    p["head_yaw"] = -14.0
    p["head_pitch"] = -4.0
    p["R_t"] = Vector((-0.05, -0.26, -0.06)) + Vector((0.01 * math.cos(ph), 0.01 * pump, 0.015 * pump))
    p["L_t"] = Vector((0.12, -0.34, -0.09)) + Vector((0.01 * math.cos(ph), 0.01 * pump, -0.012 * pump))
    p["R_hand"] = Vector((0.45, -0.82, -0.35))
    p["L_hand"] = Vector((0.35, -0.85, -0.35))
    return p


def anim_peek_left(t):
    p = aim_params(yaw=8.0)
    p["roll"] = -14.0
    p["head_roll"] = -10.0
    p["R_tw_h"] = -16.0
    p["L_tw_h"] = -14.0
    p["R_t"] = p["R_t"] + Vector((0.04, 0.01, 0.02))
    p["L_t"] = p["L_t"] + Vector((0.04, 0.01, 0.02))
    return p


def anim_peek_right(t):
    p = aim_params(yaw=-8.0)
    p["roll"] = 14.0
    p["head_roll"] = 10.0
    p["R_tw_h"] = 16.0
    p["L_tw_h"] = 14.0
    p["R_t"] = p["R_t"] + Vector((-0.04, 0.01, 0.02))
    p["L_t"] = p["L_t"] + Vector((-0.04, 0.01, 0.02))
    return p


ANIMS = {
    "Rifle_Aim": (2.0, anim_aim, "swat"),
    "Rifle_Aim_SMG": (2.0, anim_aim_smg, "soldier"),
    "Rifle_Aim_Up": (0.2, anim_aim_up, "swat"),
    "Rifle_Aim_Down": (0.2, anim_aim_down, "swat"),
    "Rifle_Aim_Left": (0.2, anim_aim_left, "swat"),
    "Rifle_Aim_Right": (0.2, anim_aim_right, "swat"),
    "Rifle_Aim_Crawl": (0.2, anim_aim_crawl, "swat"),
    "Rifle_Sprint": (0.67, anim_sprint, "swat"),
    "Rifle_Peek_L": (0.2, anim_peek_left, "swat"),
    "Rifle_Peek_R": (0.2, anim_peek_right, "swat"),
    "Rifle_Shoot": (0.30, anim_shoot, "swat"),
    "Rifle_Reload": (1.75, anim_reload, "swat"),
    "Rifle_Reload_Crouch": (1.75, anim_reload_crouch, "swat"),
    "Rifle_Aim_Injured": (2.0, anim_injured, "swat"),
    "Bandage_Enter": (0.45, anim_bandage_enter, "swat"),
    "Bandage_Loop": (1.4, anim_bandage, "swat"),
    "Bandage_Exit": (0.45, anim_bandage_exit, "swat"),
}


# ----------------------------------------------------------------------------
# Blender plumbing
# ----------------------------------------------------------------------------
def load_rig(filepath=SRC):
    bpy.ops.wm.read_factory_settings(use_empty=True)
    bpy.ops.import_scene.gltf(filepath=filepath)
    for o in list(bpy.data.objects):
        if o.name == "Icosphere" or (o.type == "EMPTY" and o.name.endswith("_end")):
            bpy.data.objects.remove(o, do_unlink=True)
    bpy.context.scene.render.fps = FPS
    arm = next(o for o in bpy.data.objects if o.type == "ARMATURE")
    bpy.context.view_layer.objects.active = arm
    arm.select_set(True)
    return arm


def load_soldier_rest():
    bpy.ops.import_scene.gltf(filepath=SRC_SOLDIER)
    sol_arm = next(o for o in bpy.data.objects if o.type == "ARMATURE" and o.name != "Armature") if len([o for o in bpy.data.objects if o.type == "ARMATURE"]) > 1 else None
    # Collect new objects added by second import and extract Rest before removing them
    arms = [o for o in bpy.data.objects if o.type == "ARMATURE"]
    sol_arm = arms[-1]
    sol_rest = Rest(sol_arm)
    return sol_rest


def apply_pose(arm, pose, bones=None):
    for n in bones or pose.r.order:
        pb = arm.pose.bones[n]
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = pose.local(n)


def key_action(arm, name, length, fn, rest_override=None):
    act = bpy.data.actions.new(name)
    act.use_fake_user = True
    if arm.animation_data is None:
        arm.animation_data_create()
    arm.animation_data.action = act
    n_frames = max(2, int(round(length * FPS)))
    rest = rest_override if rest_override is not None else Rest(arm)
    for f in range(n_frames + 1):
        t = min(f / FPS, length)
        pose = build_pose(rest, fn(t))
        for n in KEYED:
            pb = arm.pose.bones[n]
            pb.rotation_mode = "QUATERNION"
            pb.rotation_quaternion = pose.local(n)
            pb.keyframe_insert("rotation_quaternion", frame=f, group=n)
    act.frame_range = (0, n_frames)
    return act


def reset_pose(arm):
    for pb in arm.pose.bones:
        pb.rotation_mode = "QUATERNION"
        pb.rotation_quaternion = Quaternion()
        pb.location = Vector((0, 0, 0))


def verify_fk(arm):
    rest = Rest(arm)
    pose = build_pose(rest, anim_aim(0.3))
    reset_pose(arm)
    apply_pose(arm, pose)
    bpy.context.view_layer.update()
    worst = 0.0
    for n in ("Chest", "Head", "UpperArm.R", "LowerArm.R", "Hand.R", "Hand.L"):
        w = arm.matrix_world @ arm.pose.bones[n].head
        worst = max(worst, (w - pose.P[n]).length)
    print("FK_VERIFY max head error (m):", round(worst, 5))
    ok_r = (pose.P["Hand.R"] - (pose.P["Chest"] + aim_params(sway=Vector((0.004 * math.sin(0.3 / 2 * 2 * math.pi * 0.5), 0.003 * math.sin(0.3 / 2 * 2 * math.pi), 0.004 * math.sin(0.3 / 2 * 2 * math.pi))))["R_t"])).length
    print("FK_VERIFY right hand IK error (m):", round(ok_r, 4))
    return pose


def export(arm):
    # keep only armature + character meshes selected
    bpy.ops.object.select_all(action="DESELECT")
    for o in bpy.data.objects:
        if o.type in {"ARMATURE", "MESH"}:
            o.select_set(True)
    os.makedirs(os.path.dirname(OUT_GLB), exist_ok=True)
    bpy.ops.export_scene.gltf(
        filepath=OUT_GLB,
        export_format="GLB",
        use_selection=True,
        export_animations=True,
        export_animation_mode="ACTIONS",
        export_force_sampling=True,
        export_skins=True,
        export_yup=True,
        export_apply=False,
    )
    print("EXPORTED", OUT_GLB)


# ----------------------------------------------------------------------------
# Preview rendering (optional)
# ----------------------------------------------------------------------------
def make_weapon_proxy():
    bpy.ops.mesh.primitive_cube_add(size=1.0)
    w = bpy.context.active_object
    w.name = "WeaponProxy"
    w.dimensions = (0.075, 1.04, 0.30)
    mat = bpy.data.materials.new("proxy")
    mat.diffuse_color = (0.9, 0.5, 0.1, 1)
    w.data.materials.append(mat)
    return w


def render_previews(arm, outdir):
    from mathutils import Matrix
    os.makedirs(outdir, exist_ok=True)
    scn = bpy.context.scene
    scn.render.engine = "BLENDER_WORKBENCH"
    scn.render.resolution_x, scn.render.resolution_y = 480, 600
    scn.display.shading.light = "STUDIO"
    scn.display.shading.color_type = "TEXTURE"
    cam_data = bpy.data.cameras.new("cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 2.0
    cam = bpy.data.objects.new("cam", cam_data)
    scn.collection.objects.link(cam)
    scn.camera = cam
    proxy = make_weapon_proxy()
    rest = Rest(arm)
    # weapon offset relative to right hand, derived from the aim pose
    aim_pose = build_pose(rest, anim_aim(0.0))
    wc = aim_pose.P["Chest"] + WEAPON_OFF
    wrot = Quaternion(Vector((0, 0, 1)), 0.0)  # barrel along -Y, up +Z (cube dims already match)
    off_pos = aim_pose.Rd["Hand.R"].inverted() @ (wc - aim_pose.P["Hand.R"])
    off_rot = aim_pose.Rd["Hand.R"].inverted() @ wrot
    shots = [
        ("aim", "Rifle_Aim", 0.0), ("smg_aim", "Rifle_Aim_SMG", 0.0), ("sprint", "Rifle_Sprint", 0.16),
        ("peek_l", "Rifle_Peek_L", 0.0), ("peek_r", "Rifle_Peek_R", 0.0), ("crawl_aim", "Rifle_Aim_Crawl", 0.0),
        ("shoot", "Rifle_Shoot", 0.07), ("reload1", "Rifle_Reload", 0.4),
        ("reload2", "Rifle_Reload", 0.75), ("reload3", "Rifle_Reload", 1.2), ("injured", "Rifle_Aim_Injured", 0.5),
        ("band_enter", "Bandage_Enter", 0.22), ("band0", "Bandage_Loop", 0.0), ("band_exit", "Bandage_Exit", 0.22),
    ]
    views = {
        "front": ((0.0, -3.0, 1.2), (math.radians(90), 0, 0)),          # camera in front (character faces -Y)
        "right": ((-3.0, 0.0, 1.2), (math.radians(90), 0, math.radians(-90))),
        "top": ((0.0, 0.0, 4.0), (0, 0, 0)),
    }
    for name, anim, t in shots:
        length, fn, _rig = ANIMS[anim]
        pose = build_pose(rest, fn(t))
        reset_pose(arm)
        apply_pose(arm, pose)
        proxy.rotation_mode = "QUATERNION"
        proxy.location = pose.P["Hand.R"] + pose.Rd["Hand.R"] @ off_pos
        proxy.rotation_quaternion = pose.Rd["Hand.R"] @ off_rot
        proxy.hide_render = name.startswith("band")
        bpy.context.view_layer.update()
        for vname, (loc, rot) in views.items():
            cam.location = Vector(loc)
            cam.rotation_euler = rot
            if vname == "top":
                cam.location = Vector((0.0, 0.0, 4.0))
                cam.data.ortho_scale = 1.6
            else:
                cam.data.ortho_scale = 2.1
            scn.render.filepath = os.path.join(outdir, "%s_%s.png" % (name, vname))
            bpy.ops.render.render(write_still=True)
    reset_pose(arm)


def main():
    argv = sys.argv[sys.argv.index("--") + 1:] if "--" in sys.argv else []
    arm = load_rig(SRC)
    verify_fk(arm)
    if argv[:1] == ["preview"]:
        render_previews(arm, argv[1])
        return
    reset_pose(arm)
    for name, (length, fn, _rig_kind) in ANIMS.items():
        key_action(arm, name, length, fn)
    reset_pose(arm)
    arm.animation_data.action = None
    os.makedirs(os.path.dirname(OUT_BLEND), exist_ok=True)
    bpy.ops.wm.save_as_mainfile(filepath=OUT_BLEND)
    export(arm)


if __name__ == "__main__":
    main()
