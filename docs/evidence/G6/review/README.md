# G6 sandbox review sheet

Frames of the real presentation (`tools/g6_review_sheet`, 640 x 360, 1 texel per pixel). **SANDBOX EVIDENCE: Linux, Xvfb, software GL. Not native.** The stun cue, the HUD row and the controller notices are judged here at a glance; native feel and readability are the owner session's (`docs/acceptance/G6-macos.md`).

| File | What it shows | SHA-256 |
|---|---|---|
| `stun-full.png` | The stun cue, flash mode full: P2 (right) wears the steady ice tint; its HUD panel reads STUNNED (not READY) and the effect row reads STUN with its draining bar. | `40819bcaa600d478767e84efe0a283d77f0486e22475600088c715030192949c` |
| `stun-reduced.png` | Flash mode reduced: identical (the cue is steady in every mode). | `40819bcaa600d478767e84efe0a283d77f0486e22475600088c715030192949c` |
| `stun-off.png` | Flash mode off: identical (essential feedback, never removed). | `40819bcaa600d478767e84efe0a283d77f0486e22475600088c715030192949c` |
| `stun-half.png` | Half way through the stun: the HUD bar is half drained. | `9b7ff3f447aedf04a2fdb79cc070ca2ad1295c35133dda718cf14da4ad3f7d38` |
| `stun-forest.png` | Stunned P2 under a forest canopy: the tank is hidden as always, only the HUD (STUNNED status, STUN row) shows the stun. | `4dfb7f0ace6b81c7778f0cfdf4d8e42086afb772b00f363a11718c9f7e460389` |
| `notice-lost.png` | Controller notice in the status strip (F9 strip): P1 PAD LOST. | `b69da6a93b8e44b93a6f31d2556ed41fa02cdfa20fea4c9c86019c0b732f0eec` |
| `notice-burst.png` | Six notices arriving in one tick: the strip shows a bounded, prioritised line (lost, join, ready first) and counts the rest with +N; it never runs past the 312 px strip. | `25c95394446d5ade01645978759f5f95821952804fe3d62b74024cf56c9b9aa9` |
| `notice-join.png` | Controller notice: a spare pad waiting to claim a vacant slot. | `93e71c63a742416cff3cbe9c77b4a9f10396b4ea2e5475b490251b5809b5c1f4` |
