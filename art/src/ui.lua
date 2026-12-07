-- HUD sprites (G3 R2). Data only: read with src/core/serialize.decode by
-- tools/lib/artbuild.lua, never executed. Generators in
-- tools/lib/artgen/ui.lua; `love tools/build_sprites` renders them into the
-- ui atlas (assets/sprites/ui.png + ui.lua). Glyphs are white and tinted
-- at draw time with exact palette colours (src/ui/text.lua).
return {
  name = "ui",
  kind = "genset",
  class = "ui",
  sprites = {
    { name = "glyph_big", gen = "ui.glyphs", face = "big", w = 5, h = 7 },
    { name = "glyph_small", gen = "ui.glyphs", face = "small", w = 3, h = 5 },
    { name = "glyph_num", gen = "ui.glyphs", face = "num", w = 6, h = 9 },
    { name = "star", gen = "ui.star", w = 9, h = 9 },
    { name = "shell", gen = "ui.shell", w = 9, h = 9 },
    { name = "icon", gen = "ui.icon", w = 9, h = 9 },
    { name = "badge", gen = "ui.badge", w = 30, h = 13 },
  },
}
