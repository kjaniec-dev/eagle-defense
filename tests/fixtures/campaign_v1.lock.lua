-- Production identity lock of campaign version 1 (G7_PLAN §2.3, F2). Append-only:
-- written by tools/freeze_campaign.lua --lock; a locked entry is never changed.
-- stylua: ignore
return {
  version = 1,
  stages = {
    [1] = {
      env = "classic",
      file_sha256 = "3de24b0385025265712bcbd093fa5aa8d9b21b7158010e4c2cabd106afac07ea",
      name = "Opening Gate",
      stage_id_1p = "8ecf0892",
      stage_id_2p = "3ef58a5c",
    },
    [2] = {
      env = "classic",
      file_sha256 = "3e51aaaaf1b8aacd431b3710c18433cdd23d8760a73abd50a02349deefd0a82a",
      name = "Frost Line",
      stage_id_1p = "d32e7fe8",
      stage_id_2p = "6d3df3ab",
    },
  },
}
