-- Faction styling of the HUD (G3 R2): P1 warm gold, P2 green-teal
-- (ART_DIRECTION §2.2). Shared by src/ui/hud.lua and src/ui/overlays.lua.
-- Each entry names palette colours only.

return {
  {
    name = "PLAYER ONE",
    badge = "p1",
    star = "p1",
    hi = "gold5",
    mid = "gold4",
    lo = "gold3",
    dim = "gold2",
    deep = "gold1",
    label = "gold3", -- secondary labels in the faction tint (R2-05)
  },
  {
    name = "PLAYER TWO",
    badge = "p2",
    star = "p2",
    hi = "teal5",
    mid = "teal4",
    lo = "teal3",
    dim = "teal2",
    deep = "teal1",
    label = "teal3", -- secondary labels in the faction tint (R2-05)
  },
}
