-- Atlas layout for `love tools/build_sprites` (G3-D1). Data only.
-- Each atlas lists its sources (paths under art/src/) in packing order.
return {
  order = { "units", "terrain", "fx", "ui" },
  atlases = {
    units = {
      width = 256,
      -- R1 hero baseline, frozen by the owner's final R1 approval
      -- (G3_PLAN §18.12): art-check fails when the rebuild differs.
      frozen_rgba_sha256 = "31473cca6e45dc99e9a0b349fc18658648061d889427199bca4c9e27a1e20aee",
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
    terrain = {
      width = 1024,
      sources = { "terrain.lua" },
    },
    fx = {
      width = 256,
      sources = { "fx.lua" },
    },
    ui = {
      width = 128,
      sources = { "ui.lua" },
    },
  },
}
