-- Enemy Armor "Bastion": wide assault tank. Owner decision after the G3 R1
-- blind A/B (X = the Blender candidate): Bastion ships from the Blender
-- pipeline. The low-poly model (art/blender/bastion.py, helpers in
-- art/blender/tank_ab.py) is rendered top-down at 8x with the fixed
-- top-left sun and quantised to a material + tone grid per hit stage,
-- direction and track frame (art/blender/out/bastion.lua, generated). The
-- build maps it onto the palette ramps below and adds the 1 px outline.
--
-- R1 fix (R1-05): segmented armour skirts (three bevelled plates per side
-- on a dark rail); the hit stages differ structurally (plates torn off or
-- hanging, dent, scorch, applique blown off, turret crack) AND in
-- luminance (the armour ramp darkens stage by stage). s4 = fresh.
return {
  name = "bastion",
  kind = "blender",
  class = "tank",
  w = 24,
  h = 24,
  frames = 3,
  data = "art/blender/out/bastion.lua",
  anchors = { muzzle = { 12, 2 } },
  variant_order = { "s4", "s3", "s2", "s1" },
  variants = {
    s4 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor4" },
    s3 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor3" },
    s2 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor2" },
    s1 = { body = "steel", metal = "metal", accent = "lampcool", armor = "armor1" },
  },
}
