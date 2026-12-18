-- Atlas layout for `love tools/build_sprites` (G3-D1). Data only.
-- Each atlas lists its sources (paths under art/src/) in packing order.
return {
  order = {
    "units",
    "terrain",
    "fx",
    "ui",
    "items",
    "terrain_countryside",
    "terrain_industrial",
    "terrain_winter",
    "terrain_stronghold",
  },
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
    -- R2 environment, effects and HUD baseline, frozen by the owner's final
    -- R2 approval (G3_PLAN §18.14): art-check fails when a rebuild differs.
    terrain = {
      width = 1024,
      frozen_rgba_sha256 = "7b44ca7c451f252e5cbce0ad582903e176f58fd21b1641d06031e3d5e1284f44",
      sources = { "terrain.lua" },
    },
    fx = {
      width = 256,
      frozen_rgba_sha256 = "f49a24a75b9a003c04c4bb3c81ab0d17e12e460fe6242d69b451e587a3b8f7d1",
      sources = { "fx.lua" },
    },
    ui = {
      width = 128,
      frozen_rgba_sha256 = "8a3d355b7e8ce5cc0db5329b1cd61226f2d84f191f66052a40db750909631845",
      sources = { "ui.lua" },
    },
    terrain_countryside = {
      width = 1024,
      frozen_rgba_sha256 = "4893c8b0550d6b82e6dfdce0e7f12406059807703563ead2ce6cac2f014750ef",
      sources = { "terrain_countryside.lua" },
    },
    terrain_industrial = {
      width = 1024,
      frozen_rgba_sha256 = "db845f0fbeecd282868b8edf1039aeef90adc8344186265fbb6f91ae48f5ccf5",
      sources = { "terrain_industrial.lua" },
    },
    terrain_winter = {
      width = 1024,
      frozen_rgba_sha256 = "f0d0abf765ed0615005277ff11e725648b067c810b974f397172dc7043943f74",
      sources = { "terrain_winter.lua" },
    },
    terrain_stronghold = {
      width = 1024,
      frozen_rgba_sha256 = "61f9cf376153836112384cced3e4a2e5e0e951a653a0b3818633da6175d4af1f",
      sources = { "terrain_stronghold.lua" },
    },
    -- G5 items atlas (power-up icons, shield overlay, HUD effect icons).
    -- Not frozen: the G5 art review may change it (G5_PLAN §8.7).
    items = {
      width = 128,
      sources = { "items.lua" },
    },
  },
}
