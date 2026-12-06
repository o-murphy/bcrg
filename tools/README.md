# stinger_lead

Small C calculator for the Stinger PSR reticle.
For a given sensor size, click values, target speed and distance it returns
the reticle angles. All angles are in radians, all values are 32-bit `float`.

## Output

| Value | Meaning |
| --- | --- |
| `elevation` | Vertical angle between the center of ring B and the top line of the canoes (B is `elevation / 2` above the center, the canoes `elevation / 2` below). Always 10°; if the vertical FOV is too small, the reticle is squeezed to fit the image: vertical FOV. |
| `circle` | Radius of the large circle: the largest lead the screen allows, at most 10°. Depends only on the field of view. |
| `canoe` | Canoe offset from the center, to each side: the same as `circle`. |
| `lead` | Lead of the target on the crossing course (q = 90°): `atan(V * t / D)`. |
| `qmax` | Maximum course angle (aspect) at which the lead of the fastest target (`TARGET_VMAX`, 1000 km/h) still fits into the circle. Depends only on the field of view and the distance, not on the target speed. |
| `reachable` | 1 if `lead` fits into the circle, 0 otherwise. |

## Model

- FOV = `pixels * click * 1e-4` rad (click is in cm@100m per pixel, 1 cm@100m = 0.1 mrad).
- Lead for the course angle `q` (the angle between the target velocity and the line of sight: 90° is crossing, 0° moving away, 180° coming straight at the shooter): `alpha = atan2(V * t * sin(q), D + V * t * cos(q))`, with `t = 1 s`. The formula is exact: it takes the target motion along the line of sight into account too.
- `elevation = min(10°, vFOV)`.
- `circle = min(10°, FOV_x / 2 - canoe radius)`; the canoes stand at the same offset.
- `lead = alpha(90°) = atan(V * t / D)`: the largest lead for the courses up to 90°.
- `qmax = circle + asin(D * sin(circle) / (Vmax * t))` (from the triangle: `sin(q - circle) = D * sin(circle) / (Vmax * t)`), at most 90°, for the fastest target `Vmax = TARGET_VMAX`. For the courses up to `qmax` the lead of the fastest target fits the screen.

The lead formula is exact (checked against a numeric simulation). The only value
confirmed by the manual (FM 44-18-1, "Superelevation and Lead") is the built-in
10° superelevation. The manual gives no numeric lead angles or lead time: the
operator just puts the target into the left, center or right lower reticle by the
direction of its motion. So the lead time and the lead limit are assumptions of
this model.

| Constant | Value | Meaning | Source |
| --- | --- | --- | --- |
| `ELEVATION_MAX` | 10° | vertical angle between ring B and the canoes' top line (the superelevation) | FM 44-18-1: built-in superelevation |
| `ELEVATION_GAP` | 0° | margin to the image edge when the vertical FOV is too small | own margin |
| `LEAD_MAX` | 10° | largest canoe offset from the center, to each side | assumption, not in the manual |
| `CANOE_DIAMETER` | 0.5° | diameter of the half-circles C and E; also sets how far from the screen edge the canoe center stays (half of it). It should not exceed the angle in which the seeker can acquire the target | own choice; the seeker angle is not in the manual |
| `TARGET_VMAX_KMH` | 1000 km/h | the fastest target, for `qmax` | assumption; keep in sync with `TARGET_VMAX_KMH` in templates/stinger-psr-lead-qmax.lua |
| `LEAD_TIME_S` | 1 s | lead time `t`: the time over which the target displacement is counted, i.e. the lead is the angle the target moves through as seen from the shooter in `t` seconds | assumption, not in the manual |

## Library

```c
#include "stinger_lead.h"

stinger_lead_t r = stinger_lead_calc(width_px, height_px,
                                     click_x, click_y,
                                     speed_kmh, dist_m);
/* r.elevation, r.circle, r.canoe, r.lead, r.qmax, r.reachable */
```

Non-positive arguments give an all-zero result. Build the object with
`cc -O2 -c stinger_lead.c` (links against `libm`).

The same header provides the exact lead angle, the curve over the speeds and the speed limit:

```c
/* lead angle (rad) for the course angle: atan2(V*t*sin(q), D + V*t*cos(q)) */
float alpha = stinger_lead_angle(speed_kmh, dist_m, course_rad);

/* maximum course angle (rad) for the fastest target: depends on FOV and distance only */
float qmax = stinger_lead_qmax(width_px, click_x, dist_m);

/* maximum speed (km/h) at q = 90 deg whose full lead fits into the screen */
float vmax = stinger_lead_vmax(width_px, click_x, dist_m);

/* the same result as stinger_lead_calc() for each of the n speeds */
stinger_lead_curve(width_px, height_px, click_x, click_y, dist_m,
                   speeds_kmh, out, n);
```

## Executable

`main()` is compiled only with `-DSTINGER_LEAD_MAIN`:

```
cc -O2 -DSTINGER_LEAD_MAIN -o stinger_lead stinger_lead.c -lm
./stinger_lead <width_px> <height_px> <click_x> <click_y> <speed_kmh> <dist_m> [table_speed_kmh ...]
```

Example, 640x512, clicks 2.13 / 2.13, 600 km/h, 1500 m:

```
$ ./stinger_lead 640 512 2.13 2.13 600 1500
hfov      0.136320 rad    7.8106 deg
vfov      0.109056 rad    6.2484 deg
elevation 0.109056 rad    6.2484 deg
circle    0.063797 rad    3.6553 deg
canoe     0.063797 rad    3.6553 deg
lead      0.110657 rad    6.3402 deg
qmax      0.415256 rad   23.7924 deg
reachable no (lead exceeds circle)

distance 1500 m, vmax at q = 90 deg: 345.0 km/h
qmax for 1000 km/h: 23.792 deg (does not depend on the target speed)
speed km/h | lead deg  | reachable
      1000 |   10.4915 | no
       800 |    8.4270 | no
       600 |    6.3402 | no
       400 |    4.2364 | no
```

After the result for the given speed the executable prints `vmax`, `qmax` (which
does not depend on the target speed) and a table of the lead for 1000, 800, 600 and
400 km/h at the same distance. Other table speeds can be listed after the distance:
`./stinger_lead 640 512 2.13 2.13 600 1500 900 700 500` (up to 32).
The executable prints each value in radians and degrees; the library returns radians only.

`width_px` and `height_px` must be the pixel size the clicks refer to.
