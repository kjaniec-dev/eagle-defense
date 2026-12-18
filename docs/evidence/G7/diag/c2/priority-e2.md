# Campaign diagnostics: extended tier

Sandbox evidence: a pure simulation result, not native evidence.

- stages: 22, 28, 30, 40, 47, 48, 50
- players: 1, 2
- seeds: 1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 11, 12, 13, 14, 15, 16
- profiles: E2
- bots: 1P HUNT, GUARD; 2P HUNT, PAIR
- tick limit: per-stage budget
- 2P-solo (SOLO2P, GUARD): no
- chain (E2, HUNT, seed 1): no
- runs: 448 (plus 28 determinism reruns)
- chain runs: 0
- ticks simulated: 3053341
- CPU seconds: 57.8 (wall 58)
- tuning id (rules 3): cb459ac5
- instrument fingerprint: 849c24b8e826adfc82dcf3e16cfe8d1ea990f4f9338f81bb5053e1d43a31bcfe
- I5(b), enclosure cells destroyed by enemy bullets: NOT IMPLEMENTED

## Blocking failures: 0

## Flags (investigate, H3-H6): 30
- H4 stage 22 2P: long or frequent spawn deferrals under E2 (seeds 1, 2, 4, 6, 7, 8, 16, 10)
- H4 stage 28 2P: long or frequent spawn deferrals under E2 (seeds 2, 4, 9, 14, 10, 11)
- H4 stage 30 1P: long or frequent spawn deferrals under E2 (seeds 16, 4)
- H4 stage 30 2P: long or frequent spawn deferrals under E2 (seeds 2, 4, 11, 15, 16, 8, 9, 12)
- H4 stage 40 2P: long or frequent spawn deferrals under E2 (seeds 1, 2, 4)
- H4 stage 47 2P: long or frequent spawn deferrals under E2 (seeds 3, 2, 9, 14)
- H4 stage 48 2P: long or frequent spawn deferrals under E2 (seeds 2, 6, 10, 13, 16, 7, 8)
- H4 stage 50 2P: long or frequent spawn deferrals under E2 (seeds 5, 14, 4, 10)
- H5 stage 22 1P E2 HUNT seed 4: a stall without progress
- H5 stage 22 1P E2 HUNT seed 8: a stall without progress
- H5 stage 22 1P E2 HUNT seed 16: a stall without progress
- H5 stage 22 1P E2 GUARD seed 4: a stall without progress
- H5 stage 22 1P E2 GUARD seed 9: a stall without progress
- H5 stage 22 1P E2 GUARD seed 10: a stall without progress
- H5 stage 22 1P E2 GUARD seed 14: a stall without progress
- H5 stage 28 1P E2 HUNT seed 4: a stall without progress
- H5 stage 28 1P E2 GUARD seed 6: a stall without progress
- H5 stage 28 2P E2 HUNT seed 4: a stall without progress
- H5 stage 28 2P E2 HUNT seed 13: a stall without progress
- H5 stage 28 2P E2 HUNT seed 16: no outcome within the tick limit
- H5 stage 40 1P E2 HUNT seed 12: a stall without progress
- H5 stage 40 2P E2 HUNT seed 3: a stall without progress
- H5 stage 48 1P E2 GUARD seed 11: a stall without progress
- H5 stage 48 2P E2 HUNT seed 4: a stall without progress
- H5 stage 48 2P E2 HUNT seed 7: a stall without progress
- H5 stage 48 2P E2 HUNT seed 11: a stall without progress
- H5 stage 48 2P E2 PAIR seed 6: a stall without progress
- H5 stage 50 1P E2 HUNT seed 9: a stall without progress
- H5 stage 50 1P E2 GUARD seed 13: a stall without progress
- H5 stage 50 2P E2 HUNT seed 9: a stall without progress

## Soft flags (human review, S1-S7): 0

## Cells

| stage | players | profile | bot | runs | won | lost | none | mean destroyed | median win s | HQ losses | max life s | max deferral | drops |
|---|---|---|---|---|---|---|---|---|---|---|---|---|---|
| 22 | 1 | E2 | HUNT | 16 | 5 | 11 | 0 | 12.9 | 114 | 11 | 359 | 172 | 3.0 |
| 22 | 1 | E2 | GUARD | 16 | 10 | 6 | 0 | 17.6 | 205 | 6 | 259 | 260 | 2.9 |
| 22 | 2 | E2 | HUNT | 16 | 10 | 6 | 0 | 17.6 | 98 | 6 | 109 | 611 | 2.9 |
| 22 | 2 | E2 | PAIR | 16 | 11 | 5 | 0 | 16.4 | 78 | 5 | 90 | 223 | 2.9 |
| 28 | 1 | E2 | HUNT | 16 | 12 | 4 | 0 | 17.4 | 118 | 2 | 318 | 265 | 2.9 |
| 28 | 1 | E2 | GUARD | 16 | 7 | 9 | 0 | 14.5 | 181 | 9 | 131 | 180 | 3.0 |
| 28 | 2 | E2 | HUNT | 16 | 15 | 0 | 1 | 19.9 | 103 | 0 | 259 | 613 | 3.0 |
| 28 | 2 | E2 | PAIR | 16 | 15 | 1 | 0 | 18.9 | 86 | 1 | 91 | 247 | 3.0 |
| 30 | 1 | E2 | HUNT | 16 | 4 | 12 | 0 | 11.9 | 167 | 12 | 166 | 336 | 3.0 |
| 30 | 1 | E2 | GUARD | 16 | 0 | 16 | 0 | 6.1 | - | 16 | 118 | 153 | 2.0 |
| 30 | 2 | E2 | HUNT | 16 | 2 | 14 | 0 | 10.3 | 95 | 14 | 73 | 158 | 2.5 |
| 30 | 2 | E2 | PAIR | 16 | 6 | 10 | 0 | 13.3 | 101 | 10 | 99 | 710 | 2.9 |
| 40 | 1 | E2 | HUNT | 16 | 11 | 5 | 0 | 17.7 | 117 | 4 | 116 | 126 | 2.9 |
| 40 | 1 | E2 | GUARD | 16 | 7 | 9 | 0 | 13.3 | 266 | 9 | 165 | 179 | 3.0 |
| 40 | 2 | E2 | HUNT | 16 | 13 | 3 | 0 | 18.9 | 71 | 3 | 243 | 295 | 3.0 |
| 40 | 2 | E2 | PAIR | 16 | 12 | 4 | 0 | 17.5 | 81 | 4 | 142 | 145 | 2.9 |
| 47 | 1 | E2 | HUNT | 16 | 1 | 15 | 0 | 8.0 | 94 | 15 | 85 | 663 | 2.7 |
| 47 | 1 | E2 | GUARD | 16 | 0 | 16 | 0 | 4.4 | - | 16 | 66 | 102 | - |
| 47 | 2 | E2 | HUNT | 16 | 1 | 15 | 0 | 7.9 | 84 | 15 | 49 | 268 | 3.0 |
| 47 | 2 | E2 | PAIR | 16 | 1 | 15 | 0 | 6.9 | 54 | 15 | 61 | 569 | 2.0 |
| 48 | 1 | E2 | HUNT | 16 | 8 | 8 | 0 | 16.3 | 161 | 7 | 174 | 286 | 2.8 |
| 48 | 1 | E2 | GUARD | 16 | 3 | 13 | 0 | 11.9 | 220 | 13 | 185 | 286 | 2.6 |
| 48 | 2 | E2 | HUNT | 16 | 16 | 0 | 0 | 20.0 | 82 | 0 | 121 | 429 | 3.0 |
| 48 | 2 | E2 | PAIR | 16 | 16 | 0 | 0 | 20.0 | 103 | 0 | 263 | 319 | 3.0 |
| 50 | 1 | E2 | HUNT | 16 | 9 | 7 | 0 | 15.5 | 176 | 6 | 196 | 185 | 2.8 |
| 50 | 1 | E2 | GUARD | 16 | 4 | 12 | 0 | 12.4 | 250 | 12 | 255 | 186 | 2.9 |
| 50 | 2 | E2 | HUNT | 16 | 11 | 5 | 0 | 17.6 | 119 | 5 | 198 | 240 | 2.8 |
| 50 | 2 | E2 | PAIR | 16 | 13 | 3 | 0 | 17.5 | 97 | 3 | 132 | 673 | 3.0 |

## Static geometry (I12)

| stage | path E-HQ, brick passable | brick blocking | drop tiles | B/S/W/F/I % |
|---|---|---|---|---|
| 22 | 31, 39, 31 | none, none, none | 120 | 5.6 / 8.9 / 0.0 / 0.0 / 0.0 |
| 28 | 33, 23, 33 | none, none, none | 115 | 8.9 / 5.6 / 1.2 / 0.0 / 0.0 |
| 30 | 31, 35, 31 | 31, 41, 31 | 103 | 6.2 / 9.8 / 3.6 / 0.0 / 0.0 |
| 40 | 31, 25, 31 | 31, 31, 31 | 141 | 4.4 / 2.4 / 5.9 / 7.1 / 10.1 |
| 47 | 31, 21, 31 | none, 41, none | 108 | 14.8 / 2.4 / 0.0 / 0.0 / 0.0 |
| 48 | 31, 27, 31 | 31, 31, 31 | 118 | 14.2 / 1.5 / 5.3 / 4.4 / 1.2 |
| 50 | 31, 35, 31 | 39, 43, 39 | 92 | 12.7 / 5.3 / 6.5 / 1.8 / 1.2 |
