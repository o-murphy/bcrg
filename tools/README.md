# stinger_lead

Small C calculator for [`templates/stinger-psr-lead.lua`](../templates/stinger-psr-lead.lua).
For a given sensor size, click values, target speed and distance it returns
the reticle angles. All angles are in radians, all values are 32-bit `float`.

## Output

| Value | Meaning |
| --- | --- |
| `elevation` | Vertical angle between the center of ring B and the top line of the canoes (B is `elevation / 2` above the center, the canoes `elevation / 2` below). Always 10°; if the vertical FOV is too small, the reticle is squeezed to fit the image: vertical FOV minus a 1° gap. |
| `lead` | Horizontal lead (canoe offset from the center): at most 10° to each side. If the screen does not allow that, the largest lead that still fits into the field of view. |
| `qmax` | Maximum course angle (aspect) for this click, at which `lead` is reached. |

## Model

- FOV = `pixels * click * 1e-4` rad (click is in cm@100m per pixel, 1 cm@100m = 0.1 mrad).
- Lead for the course angle `q`: `alpha = atan(V * t * sin(q) / D)`, with `t = 1 s`.
- `elevation = min(10°, vFOV - 1°)`.
- `lead = min(10°, FOV_x / 2 - canoe radius, atan(V * t / D))`.
- `qmax = asin(D * tan(lead) / (V * t))`, or 90° if the argument is >= 1.

The constants are the same as in the Lua template. The lead formula and its
reference values come from an unverified source.

| C | Lua | Value |
| --- | --- | --- |
| `ELEVATION_MAX` | `ELEVATION_DEG` | 10° |
| `ELEVATION_GAP` | `ELEVATION_GAP_DEG` | 1° |
| `LEAD_MAX` | `LEAD_MAX_DEG` | 10° |
| `CANOE_DIAMETER` | `C_DIAMETER_DEG` | 1° |
| `LEAD_TIME_S` | `LEAD_TIME_S` | 1 s |

If you change one of them, change it in both places.

## Library

```c
#include "stinger_lead.h"

stinger_lead_t r = stinger_lead_calc(width_px, height_px,
                                     click_x, click_y,
                                     speed_kmh, dist_m);
/* r.elevation, r.lead, r.qmax */
```

Non-positive arguments give an all-zero result. Build the object with
`cc -O2 -c stinger_lead.c` (links against `libm`).

## Executable

`main()` is compiled only with `-DSTINGER_LEAD_MAIN`:

```
cc -O2 -DSTINGER_LEAD_MAIN -o stinger_lead stinger_lead.c -lm
./stinger_lead <width_px> <height_px> <click_x> <click_y> <speed_kmh> <dist_m>
```

Example, 720x540, clicks 2.13 / 2.13, 600 km/h, 1420 m:

```
$ ./stinger_lead 720 540 2.13 2.13 600 1420
elevation 0.097567 rad    5.5902 deg
lead      0.067953 rad    3.8934 deg
qmax      0.618551 rad   35.4404 deg
```

The executable prints each value in radians and degrees; the library returns radians only.

`width_px` and `height_px` must be the pixel size the clicks refer to.
