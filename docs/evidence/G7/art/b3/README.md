# G7 consolidated environment art review

All images show the registered production terrain atlases and frozen shared sprites rendered with LÖVE 11.5 on Linux aarch64, Xvfb, and Mesa llvmpipe. A 1× battlefield capture displays each game texel at one image pixel. The 3× captures are nearest-neighbour exports. Terrain detail panels contain magnified crops. [Capture hashes](captures.sha256)

## Start here

| Sheet | 1× | 3× |
|---|---|---|
| Stage 02 Frost Line with Classic Brick and all four candidates, each in Post Off, Balanced, and Cinematic | [1×](stage02-1x.png) | [3×](stage02-3x.png) |
| Five representative battlefields with the same shared units and items | [1×](representatives-1x.png) | [3×](representatives-3x.png) |
| Terrain, concealed and exposed tanks, and fixture removal | [1×](terrain-details-1x.png) | [3×](terrain-details-3x.png) |
| Winter snow, ice, and steel at 24 px tile scale, with a projectile and pickup | [1×](winter-surface-test-1x.png) | [3×](winter-surface-test-3x.png) |
| Cinematic projectile silhouettes on twelve patches per environment | [1×](projectile-readability-1x.png) | [3×](projectile-readability-3x.png) |
| Units, HQ, and all six power-ups on production backgrounds | [1×](units-and-pickups-1x.png) | [3×](units-and-pickups-3x.png) |
| Full, Reduced, and Off in all five environments | [1×](accessibility-1x.png) | [3×](accessibility-3x.png) |
| Stronghold brick-mounted brazier at four ticks in each flash mode | [1×](stronghold-brazier-1x.png) | [3×](stronghold-brazier-3x.png) |

The common layout uses Stage 02 at tick 120 via the presentation override. All other battlefields are labelled test-only compositions. The shared terrain close-ups show both the Industrial lamp and the Stronghold brazier before and after a simulated shell destroys their support. Review Industrial hazard paint beside the shell sample in the projectile sheet.

## Individual battlefields and motion

| Environment | Representative 1× | Representative 3× | Terrain animation |
|---|---|---|---|
| Classic Brick | [Masonry Depot](classic-representative-1x.png) | [3×](classic-representative-3x.png) | [APNG](classic-animation.png) |
| Countryside | [Mill Pond](countryside-representative-1x.png) | [3×](countryside-representative-3x.png) | [APNG](countryside-animation.png) |
| Industrial | [Cooling Yard](industrial-representative-1x.png) | [3×](industrial-representative-3x.png) | [APNG](industrial-animation.png) |
| Winter | [Frost Basin](winter-representative-1x.png) | [3×](winter-representative-3x.png) | [APNG](winter-animation.png) |
| Stronghold | [Burnt Gate](stronghold-representative-1x.png) | [3×](stronghold-representative-3x.png) | [APNG](stronghold-animation.png) |

The previews sample terrain every six ticks over 24 frames. Stronghold uses full flash to show flame motion and light modulation. The remaining previews use flash off.

Run from the repository root to reproduce the sheets.

```sh
mkdir -p build/g7-b3-review
LIBGL_ALWAYS_SOFTWARE=1 xvfb-run -a love tools/g7_review_sheet build/g7-b3-review
```
