# G7-B2 production art review

Captured on Linux aarch64 with LÖVE 11.5, Xvfb and Mesa llvmpipe. The 1× comparison and representative sheets show one game texel per pixel. Detail panels contain magnified crops. Every 3× sheet is a nearest-neighbour export of its 1× sheet. Two runs produced byte-identical images and animation previews. [Capture hashes](captures.sha256)

The common layout uses Stage 02 Frost Line at tick 120 via the development environment override. Each row uses the same 2P inputs with the registered production atlas. The columns show Post off, Balanced and Cinematic. [1× comparison](stage02-1x.png) · [3× comparison](stage02-3x.png)

The representative layouts and diagnostic panels are test-only battlefields. They use the actual Countryside and Industrial atlases, frozen shared sprites, and game presentation. The Industrial details include a steel lamp anchor before and after a simulated power-shell hit.

| View | Countryside | Industrial |
|---|---|---|
| Representative, Balanced | [1×](countryside-representative-1x.png) · [3×](countryside-representative-3x.png) | [1×](industrial-representative-1x.png) · [3×](industrial-representative-3x.png) |
| Units, HQ, pickups and tints | [1×](countryside-readability-1x.png) · [3×](countryside-readability-3x.png) | [1×](industrial-readability-1x.png) · [3×](industrial-readability-3x.png) |
| Projectile samples, Cinematic | [1×](countryside-projectiles-1x.png) · [3×](countryside-projectiles-3x.png) | [1×](industrial-projectiles-1x.png) · [3×](industrial-projectiles-3x.png) |
| Full, reduced and off | [1×](countryside-flash-1x.png) · [3×](countryside-flash-3x.png) | [1×](industrial-flash-1x.png) · [3×](industrial-flash-3x.png) |
| Terrain and concealment close-ups | [1×](countryside-details-1x.png) · [3×](countryside-details-3x.png) | [1×](industrial-details-1x.png) · [3×](industrial-details-3x.png) |
| Terrain animation, Balanced with flash off | [24-frame APNG](countryside-animation.png) | [24-frame APNG](industrial-animation.png) |

To reproduce the sheets from the repository root:

```sh
mkdir -p build/g7-b2-review
LIBGL_ALWAYS_SOFTWARE=1 xvfb-run -a love tools/g7_review_sheet build/g7-b2-review
```

These captures support independent review. Consolidated owner art approval follows B3.
