# G2 — native macOS acceptance artifacts (`d61a370`, 2026-11-28)

These are the native artifacts of the owner's G2 acceptance. They are **native evidence**, kept separate from the sandbox evidence. The analysis is in `docs/evidence/SUMMARY.md` (G2 closure); the filled checklist is `docs/acceptance/G2-macos.md`.

The files are stored outside Git and outside `build/`, in `native-evidence/g2-final-native-acceptance-d61a370-2026-11-28/`. The `make check` artifacts were copied unchanged (`cp -p`) from the owner's `build/` before any further sandbox run; the F8 recordings were copied there by the owner from the LÖVE save directory. `make evidence` copies the folder into the evidence package. Provenance per folder is in the folder's `README.txt`:

| Folder | Source | Content |
|---|---|---|
| `make-check-1834/` | `build/` (18:34–18:35) | the full native `make check` log (`native-g2-check.log`, ends `make check exit=0`), the 6 native smoke runs (logs, canvas and window PNGs) and the hidpi-sim run |
| `replays/` | owner, `~/Library/Application Support/LOVE/eagle-defense/replays/` | the two level-3 F8 recordings of the manual session (15:09) |
| `replay-verification/` | sandbox, 2026-11-28 | scripts and logs of the sandbox verification of `replays/` |

**HEAD of the native run:** `d61a3704e80f9c9782c7d535203233aa09e9d474`, the reviewed HEAD. The log does not print the commit. The shared working tree's reflog shows HEAD at `d61a370` from 15:24 with no later move, and no file outside `build/` and the toolchains was newer than the index (15:57) at the time of the copy. The log's content matches that commit (163 linted files, 430 tests, 18 pure files, 33 DPI-audited files, smoke hashes `581f15d4` and `ac2a42a0`).

Host: Apple M3 Pro, Retina DPI 2.00, renderer `OpenGL / 4.1 Metal - 91.7 / Apple / Apple M3 Pro`. hidpi-sim is SIMULATED resource DPI on a real DPI-2 window, not native fractional-DPI testing.

**F8 recordings, sandbox verification (not native).** Both recordings were saved at 15:09 with the F5 editor active: `debug_tuned = true`, tuning id `0eb75191`, terrain arena (`arena_id 8b30c45c`), `player_level 3`. A search over the F5-reachable values (2,136,420 candidates per recording and tree) finds exactly one tuning with that id: the committed values with brick 4 × 2, ice 192, `bullet_size` 34 and `fast_bullet_level` 3. With it, `replay.verify` passes for both recordings (tuning and arena id, every checkpoint, every-tick invariants) on `git archive a57a5e0` (the code at recording time) and on `git archive d61a370` (the reviewed HEAD):

| Recording | Ticks | Checkpoints | Final hash | Shots | Brick / steel cells destroyed |
|---|---|---|---|---|---|
| `arena-20261128-150914-t2575.lua` | 2575 | 43 | `bd6e4fbc` | 34 | 48 / 48 |
| `arena-20261128-150915-t2617.lua` | 2617 | 44 | `06d79b37` | 35 | 48 / 48 |

They are not recordings under the committed tuning `949c2b01`; native determinism under the committed tuning is shown by the golden replays in the native `make test` and by both smoke hashes.

**Cross-platform canvases.** The native (Metal) and sandbox (llvmpipe) smoke canvases of the same code have identical pixel-index data for both arenas; 5 palette entries differ by 1/255, as in G1. Not a gate.

`make evidence` checks each of these hashes against this file. The `SHA256SUMS` file itself has SHA-256 `d25d6107a70000282f708b4b11a3fd3f967ddabcc6448302ed0814807ddd63ae`.

```
9d7bd82bd6fcf887e7f938bff85c71e520fdb95727cd56e89718223b0580fa93  ./make-check-1834/hidpi-sim/fit-dpi1-window.png
9d7bd82bd6fcf887e7f938bff85c71e520fdb95727cd56e89718223b0580fa93  ./make-check-1834/hidpi-sim/fit-dpi1.25-window.png
e3d268d77d920e4adf7694cf60288c341b7281661a990a4fedcaad2dd9a60d63  ./make-check-1834/hidpi-sim/fit-dpi1.25.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/fit-dpi1.25.png
9d7bd82bd6fcf887e7f938bff85c71e520fdb95727cd56e89718223b0580fa93  ./make-check-1834/hidpi-sim/fit-dpi1.5-window.png
13b2ef921b2a4281613287b1c56115170967edd9684e51d8c7b0d37faa910fc6  ./make-check-1834/hidpi-sim/fit-dpi1.5.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/fit-dpi1.5.png
112e3d1832c72254d6b227dd2ef56fb973d60df02aab44734500cb3f75ae0d3b  ./make-check-1834/hidpi-sim/fit-dpi1.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/fit-dpi1.png
9d7bd82bd6fcf887e7f938bff85c71e520fdb95727cd56e89718223b0580fa93  ./make-check-1834/hidpi-sim/fit-dpi2-window.png
4c7da1e6d905e1c3b3a7852b174e5a50579eac45e2b487bfe9c31632332983cf  ./make-check-1834/hidpi-sim/fit-dpi2.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/fit-dpi2.png
b0019a52fab55e320a82e4837e7dd29a84a20caa3606f307a161c322e5b0dfa1  ./make-check-1834/hidpi-sim/integer-dpi1-window.png
b0019a52fab55e320a82e4837e7dd29a84a20caa3606f307a161c322e5b0dfa1  ./make-check-1834/hidpi-sim/integer-dpi1.25-window.png
492ec1ab12fb671b75e734fe292c45df597b382b47eda7644fa5342b986c15eb  ./make-check-1834/hidpi-sim/integer-dpi1.25.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/integer-dpi1.25.png
b0019a52fab55e320a82e4837e7dd29a84a20caa3606f307a161c322e5b0dfa1  ./make-check-1834/hidpi-sim/integer-dpi1.5-window.png
5b7c7f40cef32ddcf85ca8a3643c994c69fa0d06b251cd7acb3b33d025c71c2f  ./make-check-1834/hidpi-sim/integer-dpi1.5.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/integer-dpi1.5.png
a83e61d46a5af7f70e25742afe054abd4a4aae5ff8ec4eda254cdbb8c7c595b9  ./make-check-1834/hidpi-sim/integer-dpi1.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/integer-dpi1.png
b0019a52fab55e320a82e4837e7dd29a84a20caa3606f307a161c322e5b0dfa1  ./make-check-1834/hidpi-sim/integer-dpi2-window.png
ff4c118299103b5e0350541bf1527a2f1d52199eb777327bf4218af9cb6da195  ./make-check-1834/hidpi-sim/integer-dpi2.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/hidpi-sim/integer-dpi2.png
e7af03eb3de1d8d117afca827d91206dc5500c46b255c18323bb41bb63660710  ./make-check-1834/native-g2-check.log
7069322f3fd6efe14edac27b6c825f66159672074598ce3ae3749c72faac1f5d  ./make-check-1834/smoke-1024x640-window.png
fd1915714ef98f64cce77872ebf37ee1abad977c7ef52b5236ce8b556759fd64  ./make-check-1834/smoke-1024x640.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/smoke-1024x640.png
b0019a52fab55e320a82e4837e7dd29a84a20caa3606f307a161c322e5b0dfa1  ./make-check-1834/smoke-1280x720-window.png
998378426bba925486cf16412ef1ebc0abc81a71ea2f76bf807a37ead56ce92e  ./make-check-1834/smoke-1280x720.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/smoke-1280x720.png
682dc1500ab31df8556e00f0353e73ed46e7a729ad2d949ac4909fc581dbe3d3  ./make-check-1834/smoke-g2_terrain-1024x640-window.png
e7a3f4c69b311a2974ea5b9b4338f148df377e97af1452dfad86b23e8d96725a  ./make-check-1834/smoke-g2_terrain-1024x640.log
7121a90028f307b4fdf752faf7832e15d940d36d7bcd7cc4bfb5baac2ac66919  ./make-check-1834/smoke-g2_terrain-1024x640.png
75d05e1a6b77643be5de06638c6355f9225c53a8fff4c19ddeee4dd3b154c8ac  ./make-check-1834/smoke-g2_terrain-1280x720-window.png
936d275a1bd6ac751f3280c4cd789c3371b289b7027eb2eac37884cd9c3a8038  ./make-check-1834/smoke-g2_terrain-1280x720.log
7121a90028f307b4fdf752faf7832e15d940d36d7bcd7cc4bfb5baac2ac66919  ./make-check-1834/smoke-g2_terrain-1280x720.png
1352e875e89b2eb4c054d826e95546fbd7c516951592e9209438f37069503166  ./make-check-1834/smoke-g2_terrain-window.png
705453047d5ed9c1adba32f9f790e4e912b1191a904905da2b098a78be33ff29  ./make-check-1834/smoke-g2_terrain.log
7121a90028f307b4fdf752faf7832e15d940d36d7bcd7cc4bfb5baac2ac66919  ./make-check-1834/smoke-g2_terrain.png
7817a36da1a6a26818f0b18ab948cdc3a9d9192a40892176d6b1aba7909ee51e  ./make-check-1834/smoke-window.png
4bbf4f38da0efd293ded733df199342e736c9f7d2b019c59753a563986b5a843  ./make-check-1834/smoke.log
bcc76a98618b24ee14924a98a99aefce33616e4deb8a961b836319b8bc9f528d  ./make-check-1834/smoke.png
96c6ccfd8e4e8e86ac4321181656f016435a69c521abac05c093250a48ea506e  ./replay-verification/find_tuning.log
e7e5eab425121b83af10e7b50617afa8c28305eb181aa08c6c3580790a961dd1  ./replay-verification/find_tuning2.lua
086fe7ce79347318872083363a2a1d70b5381415bed04943538845294213cd70  ./replay-verification/probe_terrain.log
4c90edcd8061e8327111762239ef9ff16961459e8170a3679288634e2364477c  ./replay-verification/probe_terrain.lua
f9e812f9cc3a4c053ceb9776c3b16704470058b2ca6fb5a8b8a0e4c4ded081a3  ./replay-verification/verify.log
1135f93b770dfd2dc2fa14378ffe7412b1b7430beeaec89dd1a6629178713001  ./replay-verification/verify_native_replays.lua
2ce38c037c6f5be3d4184b27d39a3f7509663cc967fdbbe21bb24b3ed33e90fe  ./replays/arena-20261128-150914-t2575.lua
1a33879d86785162b2c9872f1b7543588758e483cc1a4c3f50f136dcddf9b122  ./replays/arena-20261128-150915-t2617.lua
```
