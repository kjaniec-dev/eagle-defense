# G3 R1 bounded Blender MCP experiment (G3_PLAN §8.2, G3-D8). NOT shipped,
# never a runtime or build dependency of the game.
#
# Builds low-poly models of two tanks from scratch (the player "Lancer" and
# the Armor "Bastion"; no downloaded models, textures, HDRIs or add-on
# assets), renders them top-down with a fixed orthographic camera and ONE
# fixed key light from the top-left (the model rotates for the four
# directions, the light does not), at 8x (192 x 192) in two passes:
#   - a material-ID pass (Workbench, flat colours, no anti-aliasing)
#   - a shading pass (EEVEE, white diffuse, one sun lamp + dim ambient)
# then downsamples each 8 x 8 block deterministically into a 24 x 24 grid of
# (material, tone 1..5) and writes it as a data-only Lua table to
# art/blender/ab-r1/<subject>.lua. The game-side tool
# (love tools/build_sprites --ab) maps that grid onto the same palette
# ramps as the hand-authored sprites, adds the 1 px outline and builds the
# blind A/B review sheet. Hand corrections, if any, are recorded there.
#
# Run inside Blender (via the Blender MCP `execute_blender_code`):
#   exec(open(REPO + "/art/blender/tank_ab.py").read()); result = run_all(REPO)
# It works in its own scene "EagleAB" and restores the previously active
# scene afterwards; the user's other scenes and objects are not touched.

import math
import os

import bpy

SCENE = "EagleAB"
RES = 192  # 8 x 24
FRAMES = 3
DIRS = {"up": 0.0, "right": -math.pi / 2, "down": math.pi, "left": math.pi / 2}
# material IDs (flat colours of the ID pass)
IDS = {
    "body": (1.0, 0.0, 0.0, 1.0),
    "metal": (0.0, 1.0, 0.0, 1.0),
    "accent": (0.0, 0.0, 1.0, 1.0),
    "armor": (1.0, 1.0, 0.0, 1.0),
}
ID_CHAR = {"body": "b", "metal": "m", "accent": "a", "armor": "r"}


def get_scene():
    sc = bpy.data.scenes.get(SCENE) or bpy.data.scenes.new(SCENE)
    for ob in list(sc.objects):
        bpy.data.objects.remove(ob, do_unlink=True)
    return sc


def material(name, mid):
    m = bpy.data.materials.get("AB_" + name) or bpy.data.materials.new("AB_" + name)
    m.diffuse_color = IDS[mid]  # Workbench ID pass colour
    m.use_nodes = True
    nt = m.node_tree
    bsdf = nt.nodes.get("Principled BSDF")
    if bsdf:
        bsdf.inputs["Base Color"].default_value = (0.8, 0.8, 0.8, 1.0)
        bsdf.inputs["Roughness"].default_value = 1.0
        if "Specular IOR Level" in bsdf.inputs:
            bsdf.inputs["Specular IOR Level"].default_value = 0.0
    m["ab_id"] = mid
    return m


def box(sc, rig, name, x0, x1, y0, y1, z0, z1, mat, bevel=0.0):
    """Axis-aligned box in pixel units (1 BU = 1 sprite px); y up = forward."""
    import bmesh

    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cube(bm, size=1.0)
    for v in bm.verts:
        v.co.x = x0 if v.co.x < 0 else x1
        v.co.y = y0 if v.co.y < 0 else y1
        v.co.z = z0 if v.co.z < 0 else z1
    if bevel > 0:
        bmesh.ops.bevel(bm, geom=list(bm.edges), offset=bevel, segments=1, affect="EDGES")
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    ob.data.materials.append(mat)
    sc.collection.objects.link(ob)
    ob.parent = rig
    return ob


def cylinder(sc, rig, name, x, y, z0, z1, r, mat, verts=16, axis="Z", length=None):
    import bmesh

    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_cone(bm, cap_ends=True, segments=verts, radius1=r, radius2=r, depth=1.0)
    for v in bm.verts:
        if axis == "Z":
            v.co.z = z0 if v.co.z < 0 else z1
            v.co.x += x
            v.co.y += y
        else:  # along +Y from y to y + length, centred at height (z0 + z1) / 2
            zz = v.co.z
            v.co.z = (z0 + z1) / 2 + v.co.y
            v.co.y = y if zz < 0 else y + length
            v.co.x += x
    bm.to_mesh(me)
    bm.free()
    ob = bpy.data.objects.new(name, me)
    ob.data.materials.append(mat)
    sc.collection.objects.link(ob)
    ob.parent = rig
    return ob


def sphere_cap(sc, rig, name, x, y, z, rx, ry, rz, mat):
    import bmesh

    me = bpy.data.meshes.new(name)
    bm = bmesh.new()
    bmesh.ops.create_uvsphere(bm, u_segments=24, v_segments=12, radius=1.0)
    for v in bm.verts:
        v.co.x = x + v.co.x * rx
        v.co.y = y + v.co.y * ry
        v.co.z = z + max(v.co.z, 0.0) * rz
    bm.to_mesh(me)
    bm.free()
    for poly in me.polygons:
        poly.use_smooth = True
    ob = bpy.data.objects.new(name, me)
    ob.data.materials.append(mat)
    sc.collection.objects.link(ob)
    ob.parent = rig
    return ob


def track(sc, rig, name, x0, x1, y0, y1, frame, mats, pitch=3.0):
    """A track run: dark base plus raised tread bars at `pitch`, shifted
    forward by pitch/3 per frame (the top run moves with travel)."""
    box(sc, rig, name + "_base", x0, x1, y0, y1, 0.0, 2.2, mats["metal"])
    off = (frame % 3) * (pitch / 3.0)
    y = y0 + off
    i = 0
    while y + 1.0 <= y1:
        box(sc, rig, "%s_t%d" % (name, i), x0, x1, y, y + 1.4, 2.2, 2.9, mats["metal"])
        y += pitch
        i += 1


def px_x(c0, c1):
    """Pixel columns c0..c1 (inclusive) -> BU x range (sprite centre x = 12)."""
    return c0 - 12.0, c1 + 1 - 12.0


def px_y(r0, r1):
    """Pixel rows r0..r1 (inclusive, row 0 at the top/front) -> BU y range."""
    return 12.0 - (r1 + 1), 12.0 - r0


def build_lancer(sc, rig, frame, mats):
    # tracks: cols 3..6 and 17..20, rows 3..20 (as the hand-authored Lancer)
    for side, (c0, c1) in (("L", (3, 6)), ("R", (17, 20))):
        x0, x1 = px_x(c0, c1)
        y0, y1 = px_y(3, 20)
        track(sc, rig, "lancer_track" + side, x0, x1, y0, y1, frame, mats)
    # hull: cols 7..16, rows 6..20, sloped glacis to row 5
    x0, x1 = px_x(7, 16)
    y0, y1 = px_y(7, 20)
    box(sc, rig, "lancer_hull", x0, x1, y0, y1, 1.0, 4.0, mats["body"], bevel=0.4)
    gx0, gx1 = px_x(8, 15)
    gy0, gy1 = px_y(5, 7)
    box(sc, rig, "lancer_glacis", gx0, gx1, gy0, gy1, 1.0, 3.2, mats["body"], bevel=0.6)
    # engine deck louvres (rear)
    for i, r in enumerate((17, 19)):
        ly0, ly1 = px_y(r, r)
        box(sc, rig, "lancer_louvre%d" % i, -4.0, 4.0, ly0 + 0.2, ly1 - 0.2, 4.0, 4.15, mats["metal"])
    # turret: squashed dome centred like the hand-authored one (12, 12.75)
    sphere_cap(sc, rig, "lancer_turret", 0.0, 12.0 - 12.75, 4.0, 4.0, 4.0, 3.2, mats["body"])
    # cupola (right rear of the turret)
    cylinder(sc, rig, "lancer_cupola", 2.0, -1.5, 5.5, 7.6, 1.0, mats["metal"])
    # gun with muzzle brake (to row 1)
    cylinder(sc, rig, "lancer_gun", 0.0, 2.5, 5.6, 7.2, 0.95, mats["metal"], axis="Y", length=7.5)
    bx0, bx1 = px_x(10, 13)
    by0, by1 = px_y(1, 3)
    box(sc, rig, "lancer_brake", bx0, bx1, by0, by1, 6.0, 8.0, mats["metal"], bevel=0.3)
    # headlights
    for x in (-4.5, 4.5):
        cylinder(sc, rig, "lancer_lamp", x, 12.0 - 7.5, 3.6, 4.4, 0.6, mats["accent"])


def build_bastion(sc, rig, frame, mats):
    # track ends (front row 4..5, rear 20..21) under full-length skirts
    for side, (c0, c1) in (("L", (1, 4)), ("R", (19, 22))):
        x0, x1 = px_x(c0, c1)
        y0, y1 = px_y(4, 21)
        track(sc, rig, "bastion_track" + side, x0, x1, y0, y1, frame, mats)
    # armour skirts (cols 1..5 / 18..22, rows 6..19) with rivets
    for side, (c0, c1) in (("L", (1, 5)), ("R", (18, 22))):
        x0, x1 = px_x(c0, c1)
        y0, y1 = px_y(6, 19)
        box(sc, rig, "bastion_skirt" + side, x0, x1, y0, y1, 0.5, 4.2, mats["armor"], bevel=0.35)
        for r in (7, 10, 13, 16, 19):
            ry0, _ = px_y(r, r)
            for cx in (x0 + 1.0, x1 - 1.0):
                cylinder(sc, rig, "bastion_rivet", cx, ry0 + 0.5, 4.2, 4.5, 0.35, mats["metal"], verts=8)
    # hull
    x0, x1 = px_x(6, 17)
    y0, y1 = px_y(6, 20)
    box(sc, rig, "bastion_hull", x0, x1, y0, y1, 1.0, 4.0, mats["body"], bevel=0.4)
    # broad square turret with applique blocks
    tx0, tx1 = px_x(7, 16)
    ty0, ty1 = px_y(7, 14)
    box(sc, rig, "bastion_turret", tx0, tx1, ty0, ty1, 4.0, 7.0, mats["body"], bevel=0.8)
    for side, (c0, c1) in (("L", (7, 8)), ("R", (15, 16))):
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


BUILDERS = {"lancer": build_lancer, "bastion": build_bastion}


def setup_render(sc):
    cam_data = bpy.data.cameras.get("AB_cam") or bpy.data.cameras.new("AB_cam")
    cam_data.type = "ORTHO"
    cam_data.ortho_scale = 24.0
    cam = bpy.data.objects.new("AB_cam", cam_data)
    sc.collection.objects.link(cam)
    cam.location = (0.0, 0.0, 60.0)
    cam.rotation_euler = (0.0, 0.0, 0.0)
    sc.camera = cam
    sun_data = bpy.data.lights.get("AB_sun") or bpy.data.lights.new("AB_sun", "SUN")
    sun_data.energy = 4.0
    sun_data.angle = math.radians(1.0)
    sun = bpy.data.objects.new("AB_sun", sun_data)
    sc.collection.objects.link(sun)
    # fixed key light from the top-left and above (screen -x, +y, +z);
    # the sun shines along its local -Z axis
    direction = (1.0, -1.0, -1.25)  # light travel direction
    import mathutils

    sun.rotation_euler = mathutils.Vector(direction).to_track_quat("-Z", "Y").to_euler()
    world = bpy.data.worlds.get("AB_world") or bpy.data.worlds.new("AB_world")
    world.use_nodes = True
    bg = world.node_tree.nodes.get("Background")
    if bg:
        bg.inputs["Color"].default_value = (1.0, 1.0, 1.0, 1.0)
        bg.inputs["Strength"].default_value = 0.12
    sc.world = world
    r = sc.render
    r.resolution_x = RES
    r.resolution_y = RES
    r.resolution_percentage = 100
    r.film_transparent = True
    r.image_settings.file_format = "PNG"
    r.image_settings.color_mode = "RGBA"
    sc.view_settings.view_transform = "Standard"
    sc.view_settings.look = "None"
    return cam, sun


def render_pass(sc, path, kind):
    if kind == "id":
        sc.render.engine = "BLENDER_WORKBENCH"
        sh = sc.display.shading
        sh.light = "FLAT"
        sh.color_type = "MATERIAL"
        sh.show_shadows = False
        sh.show_cavity = False
        sc.display.render_aa = "OFF"
    else:
        sc.render.engine = "BLENDER_EEVEE"
        try:
            sc.eevee.taa_render_samples = 16
        except AttributeError:
            pass
    sc.render.filepath = path
    win = bpy.context.window_manager.windows[0]
    with bpy.context.temp_override(window=win, scene=sc):
        bpy.ops.render.render(write_still=True, scene=sc.name)


def load_pixels(path):
    img = bpy.data.images.load(path, check_existing=False)
    w, h = img.size
    px = list(img.pixels)
    bpy.data.images.remove(img)
    return w, h, px


def nearest_id(r, g, b):
    best, bd = None, 1e9
    for name, c in IDS.items():
        d = (r - c[0]) ** 2 + (g - c[1]) ** 2 + (b - c[2]) ** 2
        if d < bd:
            best, bd = name, d
    return best


def quantize(id_path, sh_path):
    """8 x 8 blocks -> (material char, mean luminance); row 0 = top."""
    w, h, idp = load_pixels(id_path)
    _, _, shp = load_pixels(sh_path)
    cells = []
    for cy in range(24):
        row = []
        for cx in range(24):
            counts, lum = {}, {}
            covered = 0
            for sy in range(8):
                for sx in range(8):
                    x = cx * 8 + sx
                    y = (h - 1) - (cy * 8 + sy)  # Blender pixels are bottom-up
                    i = (y * w + x) * 4
                    if idp[i + 3] > 0.5:
                        covered += 1
                        mid = nearest_id(idp[i], idp[i + 1], idp[i + 2])
                        counts[mid] = counts.get(mid, 0) + 1
                        l = 0.2126 * shp[i] + 0.7152 * shp[i + 1] + 0.0722 * shp[i + 2]
                        lum.setdefault(mid, []).append(l)
            if covered < 32:
                row.append(None)
            else:
                mid = sorted(counts.items(), key=lambda kv: (-kv[1], kv[0]))[0][0]
                vals = lum[mid]
                row.append((mid, sum(vals) / len(vals)))
        cells.append(row)
    return cells


def run_subject(repo, name):
    prev = bpy.context.window_manager.windows[0].scene
    sc = get_scene()
    mats = {k: material(k, k) for k in IDS}
    out_dir = os.path.join(repo, "build", "blender", name)
    os.makedirs(out_dir, exist_ok=True)
    grids = {}
    try:
        for frame in range(FRAMES):
            for ob in list(sc.objects):
                bpy.data.objects.remove(ob, do_unlink=True)
            setup_render(sc)
            rig = bpy.data.objects.new("AB_rig", None)
            sc.collection.objects.link(rig)
            BUILDERS[name](sc, rig, frame, mats)
            for dname, ang in DIRS.items():
                rig.rotation_euler = (0.0, 0.0, ang)
                bpy.context.view_layer.update()
                idp = os.path.join(out_dir, "%s_%s_%d_id.png" % (name, dname, frame))
                shp = os.path.join(out_dir, "%s_%s_%d_shade.png" % (name, dname, frame))
                render_pass(sc, idp, "id")
                render_pass(sc, shp, "shade")
                grids[(dname, frame)] = quantize(idp, shp)
        # keep the experiment scene as a .blend source (datablocks of this scene only)
        blend = os.path.join(repo, "art", "blender", name + ".blend")
        bpy.data.libraries.write(blend, {sc}, fake_user=True)
    finally:
        bpy.context.window_manager.windows[0].scene = prev
    return grids


def tones(grids):
    """Deterministic per-subject tone cut-offs: luminance quantiles over every
    opaque cell of every direction and frame, per material."""
    per = {}
    for g in grids.values():
        for row in g:
            for c in row:
                if c:
                    per.setdefault(c[0], []).append(c[1])
    cuts = {}
    for mid, vals in per.items():
        vals = sorted(vals)
        q = lambda f: vals[min(len(vals) - 1, int(f * len(vals)))]
        cuts[mid] = (q(0.08), q(0.30), q(0.70), q(0.93))
    return cuts


def to_lua(name, grids):
    cuts = tones(grids)
    lines = [
        "-- GENERATED by art/blender/tank_ab.py (G3 R1 Blender MCP experiment).",
        "-- Data only. mat: '.' empty, b body, m metal, a accent, r armour;",
        "-- tone: 1 (deepest) .. 5 (specular), from the 8x shading render.",
        "return {",
        '  name = "%s",' % name,
        "  frames = {",
    ]
    for dname in ("up", "right", "down", "left"):
        lines.append("    %s = {" % dname)
        for frame in range(FRAMES):
            g = grids[(dname, frame)]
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
            lines.append("      {")
            lines.append("        mat = {")
            lines += ['          "%s",' % r for r in mat_rows]
            lines.append("        },")
            lines.append("        tone = {")
            lines += ['          "%s",' % r for r in tone_rows]
            lines.append("        },")
            lines.append("      },")
        lines.append("    },")
    lines += ["  },", "}", ""]
    return "\n".join(lines)


def run_all(repo):
    out = {}
    os.makedirs(os.path.join(repo, "art", "blender", "ab-r1"), exist_ok=True)
    for name in ("lancer", "bastion"):
        grids = run_subject(repo, name)
        path = os.path.join(repo, "art", "blender", "ab-r1", name + ".lua")
        with open(path, "w") as f:
            f.write(to_lua(name, grids))
        out[name] = path
    return out
