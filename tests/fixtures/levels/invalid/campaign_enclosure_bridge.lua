-- Test fixture (G5 plan 5.6.8, F2): a steel wall splits the map into a left and a right region, joined
-- only by tank positions that overlap the HQ enclosure (row 22, columns 10-14). A spawn lies in each
-- region, so a union of reachability from the spawns passes; closing the enclosure splits them (V-S).
-- expect: enclosure: closing the HQ enclosure disconnects tank positions
return {
  id = 7,
  env = "winter",
  name = "fixture_campaign",
  roster = { basic = 12, fast = 4, power = 2, armor = 2 },
  map = {
    "EE..EE......SS......EE....",
    "EE..EE......SS......EE....",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "............SS............",
    "..........................",
    "...........BBBB...........",
    "........11.BHHB.22........",
    "........11.BHHB.22........",
  },
}
