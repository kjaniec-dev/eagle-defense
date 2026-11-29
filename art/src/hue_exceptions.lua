-- Reserved-hue rule exceptions for terrain (G3_PLAN §11.1.4, ART_DIRECTION
-- §2.2). Data only. STATUS: PENDING EXPLICIT OWNER APPROVAL (G3 R2).
--
-- The rule (tools/lib/artrules.lua) forbids terrain colours in a reserved
-- faction hue band with HSV saturation >= 0.45. R2 is the first round that
-- builds terrain, and five colours of the approved master palette (the
-- G1 concept A brick and water, which the G1 art review named strengths)
-- fall inside two bands by hue angle:
--   brick1 (42,21,23)   hue 354.3, sat 0.50   power-up red band (350-8)
--   brick2 (90,39,35)   hue   4.4, sat 0.61   power-up red band (350-8)
--   water1 (11,23,54)   hue 223.3, sat 0.80   enemy steel band (210-235)
--   water2 (18,47,102)  hue 219.3, sat 0.82   enemy steel band (210-235)
--   water3 (27,78,150)  hue 215.1, sat 0.82   enemy steel band (210-235)
-- They are dark mortar and brick shade, and deep saturated water: none reads
-- as the power-up red/white pulse or as the low-saturation enemy grey-steel.
-- The rule is NOT relaxed: art-check still fails for any other colour or
-- sprite, every use below is printed on every run as an exception pending
-- approval, and an exception that no longer matches a pixel is an error.
-- If the owner rejects these, the alternative is a palette change (also an
-- owner decision): recolour brick1/brick2 and water1-3 outside the bands.
return {
  status = "PENDING OWNER APPROVAL (G3 R2)",
  exceptions = {
    {
      colors = { "brick1", "brick2" },
      sprites = { "brick", "brick_edge", "brick_chip", "rubble" },
      band = "powerup_red",
      reason = "brick mortar and shade of the approved concept A brick",
    },
    {
      colors = { "water1", "water2", "water3" },
      sprites = { "water", "shore" },
      band = "enemy_steel",
      reason = "deep water of the approved concept A water",
    },
  },
}
