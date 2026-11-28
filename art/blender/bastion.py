# G3 R1 fix pass: the SHIPPED Armor "Bastion" (owner decision after the
# blind A/B: the Blender pipeline won for Bastion). Never a runtime or build
# dependency of the game: the build reads only the generated data file
# art/blender/out/bastion.lua.
#
# Reuses the helpers of art/blender/tank_ab.py (box, cylinder, track,
# setup_render, render_pass, quantize, ...). Run inside Blender via the
# Blender MCP `execute_blender_code`, one stage per call (each call renders
# 4 directions x 3 frames x 2 passes), then finalise:
#
#   g = {"__name__": "eagle_ab"}
#   exec(open(REPO + "/art/blender/tank_ab.py").read(), g)
#   exec(open(REPO + "/art/blender/bastion.py").read(), g)
#   g["run_stage"](REPO, "s4")  # ... s3, s2, s1
#   g["finalise"](REPO)         # -> art/blender/out/bastion.lua
#
# R1 fix (independent review R1-05): the flat side strips are replaced by
# segmented armour skirts (three thick bevelled plates per side on a dark
# rail, separated by gaps that show the running gear), and the four armour hit
# stages differ STRUCTURALLY, not only in colour (the palette ramps add the
# luminance cue on top):
#   s4 fresh     : all six skirt plates, both applique blocks
#   s3 one hit   : front-left plate torn off (track exposed), a dent
#   s2 two hits  : also rear-right plate gone, front-right plate hanging
#                  (tilted), scorch on the glacis
#   s1 last hit  : also the rear-left plate hanging, left applique blown
#                  off, and a crack across the turret roof
# (Damage is spread over both sides: losing three plates on one side made
# that side's direction fail the top-left light rule.)
# The hull, turret, gun and mantlet are the A/B model (owner choice X),
# unchanged. Damage is modelled asymmetrically on the model itself, so it
# rotates with the tank; the light stays fixed top-left.

import json
import math
import os

STAGES = ("s4", "s3", "s2", "s1")
# skirt plates per side: (first row, last row); gaps at rows 10 and 15
PLATES = ((6, 9), (11, 14), (16, 19))
MISSING = {
    "s4": (),
    "s3": (("L", 0),),
    "s2": (("L", 0), ("R", 2)),
    "s1": (("L", 0), ("R", 2)),
}
HANGING = {"s2": (("R", 0),), "s1": (("R", 0), ("L", 2))}


HULL_ALBEDO = 0.5


def hull_material():
    m = material("body_hull", "body")
    bsdf = m.node_tree.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (HULL_ALBEDO, HULL_ALBEDO, HULL_ALBEDO, 1.0)
    return m


def skirt_plate(sc, rig, name, side, x0, x1, r0, r1, mats, tilt=0.0):
    """One armour skirt plate: a thick bevelled slab (the bevel gives each
    plate a lit front edge and a shaded rear edge at 1x)."""
    y0, y1 = px_y(r0, r1)
    ob = box(sc, rig, name, x0, x1, y0 + 0.1, y1 - 0.1, 0.5, 4.2, mats["armor"], bevel=0.6)
    if tilt:
        # hanging plate: rotates about its inner long edge, the outer edge drops
        import mathutils

        pivot = x1 if side == "L" else x0
        ang = -tilt if side == "L" else tilt
        m = (
            mathutils.Matrix.Translation((pivot, 0.0, 4.2))
            @ mathutils.Matrix.Rotation(ang, 4, "Y")
            @ mathutils.Matrix.Translation((-pivot, 0.0, -4.2))
        )
        ob.data.transform(m)
    return ob


def build_bastion_ship(sc, rig, frame, mats, stage):
    missing = set(MISSING[stage])
    hanging = set(HANGING.get(stage, ()))
    # tracks (cols 1..4 / 19..22, rows 4..21) and a dark skirt rail (col 5 / 18)
    for side, (c0, c1) in (("L", (1, 4)), ("R", (19, 22))):
        x0, x1 = px_x(c0, c1)
        y0, y1 = px_y(4, 21)
        track(sc, rig, "bastion_track" + side, x0, x1, y0, y1, frame, mats)
    for side, c in (("L", 5), ("R", 18)):
        x0, x1 = px_x(c, c)
        y0, y1 = px_y(6, 19)
        box(sc, rig, "bastion_rail" + side, x0, x1, y0, y1, 0.0, 2.6, mats["metal"])
    # segmented armour skirts
    for side, (c0, c1) in (("L", (1, 5)), ("R", (18, 22))):
        x0, x1 = px_x(c0, c1)
        for i, (r0, r1) in enumerate(PLATES):
            if (side, i) in missing:
                continue
            tilt = math.radians(28) if (side, i) in hanging else 0.0
            skirt_plate(sc, rig, "bastion_skirt%s%d" % (side, i), side, x0, x1, r0, r1, mats, tilt)
    # hull (darker albedo than the turret in the shading pass, same material
    # ID: the flat hull deck and the flat turret roof face the sun the same
    # way, so without it the turret would not separate from the hull)
    x0, x1 = px_x(6, 17)
    y0, y1 = px_y(6, 20)
    box(sc, rig, "bastion_hull", x0, x1, y0, y1, 1.0, 4.0, hull_material(), bevel=0.4)
    # broad square turret with applique blocks
    tx0, tx1 = px_x(7, 16)
    ty0, ty1 = px_y(7, 14)
    box(sc, rig, "bastion_turret", tx0, tx1, ty0, ty1, 4.0, 7.0, mats["body"], bevel=0.8)
    for side, (c0, c1) in (("L", (7, 8)), ("R", (15, 16))):
        if stage == "s1" and side == "L":
            continue
        ax0, ax1 = px_x(c0, c1)
        ay0, ay1 = px_y(7, 10)
        box(sc, rig, "bastion_applique" + side, ax0, ax1, ay0, ay1, 6.6, 7.6, mats["armor"], bevel=0.3)
    # cupola
    cylinder(sc, rig, "bastion_cupola", 2.0, 12.0 - 11.5, 7.0, 8.2, 1.3, mats["metal"])
    # heavy mantlet and short thick gun (to row 2)
    mx0, mx1 = px_x(9, 14)
    my0, my1 = px_y(5, 6)
    box(sc, rig, "bastion_mantlet", mx0, mx1, my0, my1, 4.5, 7.5, mats["metal"], bevel=0.4)
    cylinder(sc, rig, "bastion_gun", 0.0, 12.0 - 5.0, 5.2, 7.6, 1.6, mats["metal"], axis="Y", length=3.0)
    # rear engine grille
    for i, r in enumerate((16, 18)):
        ly0, ly1 = px_y(r, r)
        box(sc, rig, "bastion_grille%d" % i, -4.0, 4.0, ly0 + 0.2, ly1 - 0.2, 4.0, 4.15, mats["metal"])
    # damage (structural cues; dark metal reads as scorch / exposed steel)
    if stage in ("s3", "s2", "s1"):
        # dent: a sunken dark gouge on the left hull side
        gx0, gx1 = px_x(6, 7)
        gy0, gy1 = px_y(15, 16)
        box(sc, rig, "bastion_dent", gx0, gx1, gy0, gy1, 3.6, 4.05, mats["metal"])
    if stage in ("s2", "s1"):
        # scorch across the right glacis
        sx0, sx1 = px_x(14, 16)
        sy0, sy1 = px_y(6, 6)
        box(sc, rig, "bastion_scorch", sx0, sx1, sy0, sy1, 3.9, 4.05, mats["metal"])
    if stage == "s1":
        # crack across the turret roof (diagonal run of dark blocks)
        for i, (c, r) in enumerate(((9, 12), (10, 11), (11, 11), (12, 10))):
            cx0, cx1 = px_x(c, c)
            cy0, cy1 = px_y(r, r)
            box(sc, rig, "bastion_crack%d" % i, cx0, cx1, cy0, cy1, 6.9, 7.05, mats["metal"])


def stage_dir(repo):
    d = os.path.join(repo, "build", "blender", "bastion_ship")
    os.makedirs(d, exist_ok=True)
    return d


def run_stage(repo, stage):
    """Renders one hit stage (4 directions x 3 frames x ID + shading passes)
    and stores the per-cell (material, mean luminance) grids as JSON."""
    prev = bpy.context.window_manager.windows[0].scene
    sc = get_scene()
    mats = {k: material(k, k) for k in IDS}
    out_dir = stage_dir(repo)
    grids = {}
    try:
        for frame in range(FRAMES):
            for ob in list(sc.objects):
                bpy.data.objects.remove(ob, do_unlink=True)
            setup_render(sc)
            rig = bpy.data.objects.new("AB_rig", None)
            sc.collection.objects.link(rig)
            build_bastion_ship(sc, rig, frame, mats, stage)
            for dname, ang in DIRS.items():
                rig.rotation_euler = (0.0, 0.0, ang)
                bpy.context.view_layer.update()
                idp = os.path.join(out_dir, "%s_%s_%d_id.png" % (stage, dname, frame))
                shp = os.path.join(out_dir, "%s_%s_%d_shade.png" % (stage, dname, frame))
                render_pass(sc, idp, "id")
                render_pass(sc, shp, "shade")
                grids["%s/%d" % (dname, frame)] = quantize(idp, shp)
        if stage == "s4":
            blend = os.path.join(repo, "art", "blender", "bastion_ship.blend")
            bpy.data.libraries.write(blend, {sc}, fake_user=True)
    finally:
        bpy.context.window_manager.windows[0].scene = prev
    with open(os.path.join(out_dir, stage + ".json"), "w") as f:
        json.dump(grids, f, sort_keys=True)
    return {"stage": stage, "cells": len(grids)}


def tones_kmeans(grids, k=5, iters=100):
    """Deterministic tone cut-offs per material: 1D k-means (k = 5 tones)
    over every opaque cell of every stage, direction and frame, seeded at
    fixed quantiles; the cuts are the midpoints between cluster centres.
    Unlike plain quantiles (tank_ab.tones, used by the A/B), a cut never
    lands on a large flat face (its many equal values pull a centre onto
    themselves), so a flat roof cannot flicker between two tones."""
    per = {}
    for g in grids.values():
        for row in g:
            for c in row:
                if c:
                    per.setdefault(c[0], []).append(c[1])
    cuts = {}
    for mid in sorted(per):
        vals = sorted(per[mid])
        n = len(vals)
        centres = [vals[min(n - 1, int(f * n))] for f in (0.04, 0.2, 0.5, 0.8, 0.96)]
        for _ in range(iters):
            bounds = [(centres[i] + centres[i + 1]) / 2.0 for i in range(k - 1)]
            groups = [[] for _ in range(k)]
            for v in vals:
                groups[sum(1 for b in bounds if v >= b)].append(v)
            new = [sum(gr) / len(gr) if gr else centres[i] for i, gr in enumerate(groups)]
            new.sort()
            if new == centres:
                break
            centres = new
        cuts[mid] = tuple((centres[i] + centres[i + 1]) / 2.0 for i in range(k - 1))
    return cuts


def finalise(repo):
    """Tone cut-offs over ALL stages (so one geometry gets one tone in every
    stage), then the data-only Lua file the game-side build reads."""
    out_dir = stage_dir(repo)
    all_grids = {}
    for stage in STAGES:
        with open(os.path.join(out_dir, stage + ".json")) as f:
            g = json.load(f)
        for key, grid in g.items():
            all_grids[(stage, key)] = [[(c[0], c[1]) if c else None for c in row] for row in grid]
    cuts = tones_kmeans(all_grids)
    lines = [
        "-- GENERATED by art/blender/bastion.py (G3 R1 fix pass; the shipped Armor",
        "-- \"Bastion\", Blender pipeline per the owner's blind A/B choice). Data only.",
        "-- mat: '.' empty, b body, m metal, a accent, r armour; tone: 1 (deepest)",
        "-- .. 5 (specular), from the 8x shading render. Per hit stage, direction",
        "-- and track frame.",
        "return {",
        '  name = "bastion",',
        "  stages = {",
    ]
    for stage in STAGES:
        lines.append("    %s = {" % stage)
        for dname in ("up", "right", "down", "left"):
            lines.append("      %s = {" % dname)
            for frame in range(FRAMES):
                g = all_grids[(stage, "%s/%d" % (dname, frame))]
                mat_rows, tone_rows = [], []
                for row in g:
                    m, t = "", ""
                    for c in row:
                        if c is None:
                            m, t = m + ".", t + "0"
                        else:
                            k = cuts[c[0]]
                            tone = 1 + sum(1 for cut in k if c[1] >= cut)
                            m, t = m + ID_CHAR[c[0]], t + str(tone)
                    mat_rows.append(m)
                    tone_rows.append(t)
                lines.append("        {")
                lines.append("          mat = {")
                lines += ['            "%s",' % r for r in mat_rows]
                lines.append("          },")
                lines.append("          tone = {")
                lines += ['            "%s",' % r for r in tone_rows]
                lines.append("          },")
                lines.append("        },")
            lines.append("      },")
        lines.append("    },")
    lines += ["  },", "}", ""]
    path = os.path.join(repo, "art", "blender", "out", "bastion.lua")
    with open(path, "w") as f:
        f.write("\n".join(lines))
    return {"path": path, "cuts": {k: list(v) for k, v in cuts.items()}}
