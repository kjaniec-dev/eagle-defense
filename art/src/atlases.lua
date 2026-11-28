-- Atlas layout for `love tools/build_sprites` (G3-D1). Data only.
-- Each atlas lists its sources (paths under art/src/) in packing order.
return {
  order = { "units" },
  atlases = {
    units = {
      width = 256,
      sources = {
        "units/lancer.lua",
        "units/sentinel.lua",
        "units/wasp.lua",
        "units/hammer.lua",
        "units/bastion.lua",
        "units/emplacement.lua",
        "units/target.lua",
        "units/hq.lua",
      },
    },
  },
}
