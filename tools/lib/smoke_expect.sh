# shellcheck shell=bash
# Expected outcomes of the scripted 120-tick smoke runs (src/app/args.lua
# smoke_frame), one per arena: player positions in simulation units and the
# sim state hash. Sourced by tools/smoke.sh and tools/hidpi_sim.sh;
# tests/app/arena_spec.lua checks that the pure simulation gives exactly
# these, so the real app must agree. A tuning or arena change updates them
# together with the golden replays.
# shellcheck disable=SC2034 # used by the sourcing scripts
# G1 arena (--arena=g1_arena): unchanged since the G1 tuning approval.
SMOKE_EXPECT_120="p1=1408,2688 p2=1664,2652 hash=581f15d4"
# G2 terrain arena (--arena=g2_terrain): P1 slides on ice into the water
# column, P2 shoots its brick wall point-blank. Updated for the owner brick
# tuning (4 x 2, 2026-11-28; was hash=4b7aaef1 at 2 x 1).
SMOKE_EXPECT_G2_120="p1=512,2688 p2=2304,3072 hash=ac2a42a0"
# G3 showcase arena (--arena=g3_showcase): P1 fires up at the steel wall and
# drives up its lane, P2 drives into the brick wall and shoots it
# point-blank; the turret fires through the forest (G3 plan §8.4).
SMOKE_EXPECT_G3_120="p1=1024,2652 p2=2176,2816 hash=615951bb"
# G4 stage 01 in 2P (--stage=1 --players=2; src/app/args.lua
# stage_smoke_frame): both players drive out of their spawns, P1 fires
# twice; the spawner places the first enemy (a Basic) at tick 61 and its AI
# drives it (G4_PLAN §15.8).
SMOKE_EXPECT_STAGE01_120="p1=744,2816 p2=2328,2816 hash=f6f0f0c0"
# G5 stage 01 in 2P under rules 2 (--stage=1 --rules=2 --players=2, the app's
# stage default): the same script. Lives, spawn shields and the carrier and
# item streams run, so the hash differs from the rules-1 pin above, which stays
# frozen (G5_PLAN §10).
SMOKE_EXPECT_STAGE01_R2_120="p1=744,2816 p2=2328,2816 hash=ba390cdb"
# G6 stage 01 in 2P under rules 3 (--stage=1 --rules=3 --players=2, the app's
# stage default since G6): the same script. The profile participates in the state
# hash, so it differs from both pins above, which stay frozen (G6_PLAN §6.4).
SMOKE_EXPECT_STAGE01_R3_120="p1=744,2816 p2=2328,2816 hash=45a24c9c"
# G7 Stronghold direct entry (--stage=41 --rules=3 --players=2).
SMOKE_EXPECT_STAGE41_R3_120="p1=744,2816 p2=2328,2816 hash=cc1e64dd"
