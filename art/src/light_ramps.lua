-- Lighting chains for the palette-ramp LUT (G3_PLAN §10.3, clarification
-- C2; R3). Data only: read with src/core/serialize.decode by
-- tools/lib/lightlut.lua, never executed.
--
-- Every master-palette colour appears exactly once in the `colors` list of
-- one chain (its home chain), ordered darkest to brightest. Lighting a
-- colour by s steps moves it s places along its home chain; past either
-- end it continues into `below` (nearest first) or `above` (nearest
-- first) and then clamps. So every lit colour is a master-palette colour
-- and the lit frame stays palette-pure. A chain with an empty `above` list
-- clamps at its brightest colour. Light is neutral (white): no chain
-- changes a colour's family except at the very ends, where a highlight
-- may reach white and a shadow void.
return {
  chains = {
    -- the outline colours (ART_DIRECTION §2.1, C1): light never brightens
    -- them, so every gameplay silhouette keeps its dark 1 px outline under
    -- any light; ink may still deepen to void in shade
    { name = "outline", no_brighten = true, below = {}, colors = { "void", "ink" }, above = {} },
    -- asphalt and neutral metal
    {
      name = "grey",
      below = { "ink", "void" },
      colors = { "asph1", "asph2", "asph3", "asph4", "metal3", "metal4", "metal5" },
      above = { "steel4", "steel5", "white" },
    },
    -- enemy steel and terrain steel plates; white is its top
    {
      name = "steel",
      below = { "ink", "void" },
      colors = { "steel1", "steel2", "steel3", "steel4", "steel5", "white" },
      above = {},
    },
    {
      name = "gold",
      below = { "void" },
      colors = { "gold1", "gold2", "gold3", "gold4", "gold5" },
      above = { "white" },
    },
    {
      name = "teal",
      below = { "void" },
      colors = { "teal1", "teal2", "teal3", "teal4", "teal5" },
      above = { "white" },
    },
    -- brick never brightens out of its family (no reserved hue reached)
    {
      name = "brick",
      below = { "void" },
      colors = { "brick1", "brick2", "brick3", "brick4", "brick5" },
      above = {},
    },
    {
      name = "water",
      below = { "void" },
      colors = { "water1", "water2", "water3", "water4", "water5", "foam" },
      above = { "white" },
    },
    {
      name = "leaf",
      below = { "void" },
      colors = { "leaf1", "leaf2", "leaf3", "leaf4", "leaf5" },
      above = {},
    },
    {
      name = "ice",
      below = { "steel3", "steel2", "steel1" },
      colors = { "ice2", "ice3" },
      above = { "foam", "white" },
    },
    -- warm effect colours
    {
      name = "warm",
      below = { "brick1", "void" },
      colors = { "crimson", "red", "orange" },
      above = { "gold4", "gold5", "white" },
    },
    {
      name = "violet",
      below = { "ink", "void" },
      colors = { "violet1", "violet2" },
      above = { "steel4", "steel5" },
    },
  },
}
