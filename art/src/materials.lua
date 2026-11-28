-- Material ramps for role sprites (G3, Pipeline A). Data only: read with
-- src/core/serialize.decode by tools/lib/spritec.lua, never executed.
--
-- Each ramp lists five master-palette colour names, tone 1 (deepest) to
-- tone 5 (specular). Ramps are hue-shifted: shadows drift cool or purple,
-- highlights drift warm (ART_DIRECTION §1). `outline` names the colours a
-- sprite may use on pixels that border transparency (C1 outline rule).
return {
  ramps = {
    -- P1 "Lancer" hull (reserved warm gold, ART_DIRECTION §2.2)
    gold = { "gold1", "gold2", "gold3", "gold4", "gold5" },
    -- P2 "Lancer" hull (reserved green-teal)
    teal = { "teal1", "teal2", "teal3", "teal4", "teal5" },
    -- enemy hulls (reserved cool grey-steel)
    steel = { "steel1", "steel2", "steel3", "steel4", "steel5" },
    -- running gear, guns and fittings shared by every tank
    metal = { "ink", "asph4", "metal3", "metal4", "metal5" },
    darkmetal = { "void", "ink", "asph3", "metal3", "metal4" },
    -- armour hit stages (dedicated ramp, GAME_DESIGN §4.4): 4 = fresh
    armor4 = { "steel1", "violet1", "violet2", "steel4", "steel5" },
    armor3 = { "void", "violet1", "violet1", "violet2", "steel4" },
    armor2 = { "void", "steel1", "violet1", "steel3", "violet2" },
    armor1 = { "void", "crimson", "steel2", "steel3", "orange" },
    -- small lamps, sensors and optics
    lampwarm = { "gold2", "orange", "gold4", "gold5", "white" },
    lampcool = { "steel2", "water4", "water5", "foam", "white" },
    lampred = { "crimson", "red", "orange", "gold5", "white" },
    -- neutral emplacement (the G1 turret dummy) and the HQ plinth
    slate = { "ink", "steel1", "steel2", "steel3", "steel4" },
    ivory = { "steel2", "steel3", "steel4", "steel5", "white" },
  },
  outline = { "void", "ink" },
}
