-- Item sprites (G5 WP6a, G5_PLAN §8.3). Data only: read with
-- src/core/serialize.decode by tools/lib/artbuild.lua, never executed.
-- Generators in tools/lib/artgen/items.lua; `love tools/build_sprites`
-- renders them into the items atlas (assets/sprites/items.png + items.lua).
-- Everything is original procedural pixel art drawn from scratch for this
-- project (ART_DIRECTION §5: no reference sprite is traced or reproduced);
-- every colour is one of the 48 master-palette names.
--
-- QUAD CONTRACT (for presentation code; the metadata is
-- assets/sprites/items.lua, loaded like the other atlases through
-- src/render/atlas.lua with path atlas.ITEMS). A quad is addressed as
--   atlas.quad(<sprite>, <variant>, "up", <frame>, atlas.ITEMS)
-- (frame is 1-based, direction is always "up"). The flat quad names used in
-- the plan are <sprite>_<variant>_<frame>, e.g. powerup_star_2.
--
--   sprite "powerup"    20 x 20 px, class "powerup", frames 1..2
--     variants, in this fixed order (= the PowerUp kind order of the sim):
--       star, grenade, helmet, clock, shovel, tank
--     frame 1 and frame 2 are the two PULSE frames of one icon. The
--     silhouette, outline and glyph are identical; only the plate highlight
--     differs (frame 1: orange bevel light, frame 2: white bevel light and
--     glints). Alternate them on a presentation timer derived from
--     world.tick (for example frame = floor(tick / 12) % 2 + 1).
--     Quads: powerup_<kind>_1, powerup_<kind>_2 (12 in all).
--
--   sprite "shield"     24 x 24 px, class "shield", variant "ring",
--     frames 1..3 = three shimmer frames (the bright dashes advance one
--     sector per frame and the sparkles move). Cool neutral palette (ice,
--     foam, white; never P1 gold or P2 teal). Draw it centred over a 24 x 24
--     tank at the tank's pixel position, cycling 1, 2, 3, 1, ... .
--     Quads: shield_ring_1 .. shield_ring_3.
--
--   sprite "hud_effect" 9 x 9 px, class "hud_icon", one frame per variant,
--     variants: helmet, clock, shovel. 1 px dark outline.
--     Quads: hud_effect_helmet_1, hud_effect_clock_1, hud_effect_shovel_1.
--     (The life and star icons already exist in the frozen ui atlas:
--      sprite "icon" variants life_p1 / life_p2 and sprite "star".)
--
-- Atlas layout: 128 px wide, packed by tools/lib/artbuild.lua (the quad
-- positions come from the metadata, never from this file).
return {
  name = "items",
  kind = "genset",
  class = "powerup",
  sprites = {
    {
      name = "powerup",
      gen = "items.powerup",
      class = "powerup",
      w = 20,
      h = 20,
      -- Red is reserved for power-ups and carriers (ART_DIRECTION §2.2).
      -- The plate silhouette is the HQ plinth's chamfered octagon.
      plate = {
        chamfer = 4,
        outline = "void",
        body = "red",
        dark = "crimson",
        light = { "orange", "white" },
        glint = "white",
        glints = { { 4, 4 }, { 3, 6 }, { 6, 3 } },
      },
      glyph_at = { 3, 3 },
      shadow = "void",
      shade = { lit = "white", fill = "steel5", edge = "steel4" },
      legend = {
        w = "white",
        s = "steel5",
        S = "steel4",
        t = "steel3",
        u = "steel2",
        k = "void",
        i = "ink",
        m = "metal3",
        M = "metal4",
        N = "metal5",
        o = "orange",
        y = "gold5",
      },
      kinds = {
        {
          name = "star",
          shade = "w",
          rows = {
            "..............",
            "......ww......",
            ".....wwww.....",
            ".....wwww.....",
            "wwwwwwwwwwwwww",
            ".wwwwwwwwwwww.",
            "..wwwwwwwwww..",
            "...wwwwwwww...",
            "...wwwwwwww...",
            "..wwww..wwww..",
            "..www....www..",
            ".www......www.",
            ".ww........ww.",
            "..............",
          },
        },
        {
          name = "grenade",
          rows = {
            ".....yyyy.....",
            ".....y..y.....",
            ".....yyyy.....",
            "....kkiikkkk..",
            "....kiiiikssk.",
            "...kkkkkkkkssk",
            "..kwssSssSsksk",
            "..kwsSSSSSSksk",
            "..kwssSssSsksk",
            "..kwssSssSskk.",
            "..kwSSSSSSSSk.",
            "..kwsssSssssk.",
            "...kkssssskk..",
            "..............",
          },
        },
        {
          name = "helmet",
          rows = {
            "....kkkkkk....",
            "..kkwwwssskk..",
            ".kwwwssssssSk.",
            ".kwwsssssssSk.",
            ".ksssssssssSk.",
            ".kkkkkkkkkkkk.",
            ".kittiiiiiiik.",
            ".kiiiiiiiiiik.",
            ".kkkkkkkkkkkk.",
            ".ksssssssssSk.",
            "..kssssssSSk..",
            "..kkssSSSSkk..",
            "....kkkkkk....",
            "..............",
          },
        },
        {
          name = "clock",
          rows = {
            "..ss......ss..",
            ".ssss....ssss.",
            "....SSSSSS....",
            "...SwwwwwwS...",
            "..SwwwiwwwwS..",
            ".SwwwwiwwwwwS.",
            ".SwwwwiwwwwwS.",
            ".SwwwwiiiiwwS.",
            ".SwwwwwwwwwtS.",
            ".SwwwwwwwwwtS.",
            "..StwwwwwwtS..",
            "...StwwwwtS...",
            "....SSSSSS....",
            "..............",
          },
        },
        {
          name = "shovel",
          rows = {
            "....ssssss....",
            "....sSSSSS....",
            "......sS......",
            "......sS......",
            "......sS......",
            ".....SSSS.....",
            "....wwwwww....",
            "...wwwwwwww...",
            "...wwwwwwww...",
            "...wwwwwwww...",
            "....wwwwww....",
            "....wwwwww....",
            ".....wwww.....",
            "......ww......",
          },
          shade = "w",
        },
        {
          name = "tank",
          rows = {
            ".....kwwk.....",
            ".....ksSk.....",
            ".....ksSk.....",
            ".....ksSk.....",
            "kkkkkksskkkkkk",
            "kskssksskssksk",
            "kikskkkkkkSkik",
            "kskskwssskSksk",
            "kikskssssksSki",
            "kskskkkkkkSksk",
            "kikssssssSSkik",
            "kskssssssSSksk",
            "kkkkkkkkkkkkkk",
            "..............",
          },
        },
      },
    },
    {
      name = "shield",
      gen = "items.shield",
      class = "shield",
      w = 24,
      h = 24,
      frames = 3,
      variant = "ring",
      radius = 11,
      thickness = 0.6,
      cols = { ring = "ice2", bright = "foam", spark = "white" },
      sparks = {
        { { 6, 6 }, { 17, 17 } },
        { { 17, 6 }, { 6, 17 } },
        { { 12, 4 }, { 11, 19 } },
      },
    },
    {
      name = "hud_effect",
      gen = "items.hud",
      class = "hud_icon",
      w = 9,
      h = 9,
      kinds = {
        {
          name = "helmet",
          legend = { o = "void", w = "white", s = "steel5", S = "steel4", i = "ink", t = "steel3" },
          rows = {
            "..ooooo..",
            ".owwssSo.",
            "owwsssSSo",
            "oittiiiio",
            "oiiiiiiio",
            "osssssSSo",
            ".osssSSo.",
            "..oSSSo..",
            "...ooo...",
          },
        },
        {
          name = "clock",
          legend = { o = "void", w = "white", S = "steel4", i = "ink" },
          rows = {
            "..ooooo..",
            ".owwwwwo.",
            "owwwiwwwo",
            "owwwiwwwo",
            "owwwiiiwo",
            "owwwwwwSo",
            "owwwwwwSo",
            ".oSwwwSo.",
            "..ooooo..",
          },
        },
        {
          name = "shovel",
          legend = { o = "void", s = "steel5", S = "steel4", N = "metal5", M = "metal4" },
          rows = {
            "..ooooo..",
            "..oNNNo..",
            "...oMo...",
            "...oMo...",
            "..ooMoo..",
            ".ossSSso.",
            ".ossSSso.",
            "..ossSo..",
            "...ooo...",
          },
        },
      },
    },
  },
}
