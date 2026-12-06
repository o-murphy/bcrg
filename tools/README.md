# stinger_lead

Small C calculator for the Stinger PSR reticle.
For a given sensor size, click values, target speed and distance it returns
the reticle angles. All angles are in radians, all values are 32-bit `float`.

## Output

| Value | Meaning |
| --- | --- |
| `elevation` | Vertical angle between the center of ring B and the top line of the U brackets. Always 10°; if the vertical FOV is too small, the reticle is squeezed so that the top of ring B and the bottom of the brackets fit the image (vertical FOV minus half of B and the bracket depth). |
| `circle` | Radius of the large circle (L MAX): half of the angle between the centers of brackets C and E, at most 10°. Depends only on the field of view. |
| `canoe_c`, `canoe_e` | Offsets of the centers of brackets C (left) and E (right) from the screen center. The row C..E spans the screen width, at most 20°; C and E touch its edges. |
| `d_offset` | Shift of ring B and the center bracket D to the right of the screen center (0.6°). |
| `lead` | Lead of the target on the crossing course (q = 90°): `atan(V * t / D)`. |
| `qmax` | Maximum course angle (aspect) at which the lead of the fastest target (`TARGET_VMAX`, 1000 km/h) still fits into the circle. Depends only on the field of view and the distance, not on the target speed. |
| `reachable` | 1 if `lead` fits into the circle, 0 otherwise. |

## Model

- FOV = `pixels * click * 1e-4` rad (click is in cm@100m per pixel, 1 cm@100m = 0.1 mrad).
- Lead for the course angle `q` (the angle between the target velocity and the line of sight: 90° is crossing, 0° moving away, 180° coming straight at the shooter): `alpha = atan2(V * t * sin(q), D + V * t * cos(q))`, with `t = 1 s`. The formula is exact: it takes the target motion along the line of sight into account too.
- `elevation = min(10°, vFOV - B/2 - bracket depth)`.
- The row C..E has the width `min(FOV_x, 20°)`; C and E touch its edges: `canoe_c = row / 2 - C_width / 2`, `canoe_e = row / 2 - E_width / 2`.
- `circle = min(10°, (canoe_c + canoe_e) / 2)`.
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
| `ELEVATION_MAX` | 10° | vertical angle between the center of ring B and the top line of the brackets (the superelevation) | FM 44-18-1: built-in superelevation |
| `ELEVATION_GAP` | 0° | margin to the image edge when the vertical FOV is too small | own margin |
| `LEAD_MAX` | 10° | largest circle radius (L MAX) | assumption, not in the manual |
| `MAX_LAYOUT` | 20° | width of the row C..E on a wide screen (it spans the whole screen below that) | PAS-18 picture |
| `B_DIAMETER` | 0.5° | ring B | PAS-18 picture |
| `C_WIDTH`, `E_WIDTH`, `BRACKET_DEPTH` | 1.72°, 1.23°, 0.83° | sizes of the U brackets C, E and the depth of all brackets | measured on the PAS-18 picture at 20°×12° |
| `D_OFFSET` | 0.6° | shift of ring B and bracket D to the right of the center | measured on the PAS-18 picture |
| `TARGET_VMAX_KMH` | 1000 km/h | the fastest target, for `qmax` | assumption; keep in sync with `TARGET_VMAX_KMH` in templates/stinger-psr-lead-qmax.lua |
| `LEAD_TIME_S` | 1 s | lead time `t`: the time over which the target displacement is counted, i.e. the lead is the angle the target moves through as seen from the shooter in `t` seconds | assumption, not in the manual |

## Library

```c
#include "stinger_lead.h"

stinger_lead_t r = stinger_lead_calc(width_px, height_px,
                                     click_x, click_y,
                                     speed_kmh, dist_m);
/* r.elevation, r.circle, r.canoe_c, r.canoe_e, r.d_offset, r.lead, r.qmax, r.reachable */
```

Non-positive arguments give an all-zero result. Build the object with
`cc -O2 -c stinger_lead.c` (links against `libm`).

The same header provides the exact lead angle, the curve over the speeds and the speed limit:

```c
/* lead angle (rad) for the course angle: atan2(V*t*sin(q), D + V*t*cos(q)) */
float alpha = stinger_lead_angle(speed_kmh, dist_m, course_rad);

/* maximum course angle (rad) for the fastest target: depends on FOV and distance only */
float qmax = stinger_lead_qmax(width_px, click_x, dist_m);

/* maximum speed (km/h) for an arbitrary course q (rad), INFINITY if q <= circle */
float vmax_q = stinger_lead_vmax_course(width_px, click_x, dist_m, course_rad);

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
elevation 0.090206 rad    5.1684 deg
circle    0.055288 rad    3.1678 deg
canoe C   0.053150 rad    3.0453 deg
canoe E   0.057426 rad    3.2903 deg
D offset  0.010472 rad    0.6000 deg
lead      0.110657 rad    6.3402 deg
qmax      0.358308 rad   20.5296 deg
reachable no (lead exceeds circle)

distance 1500 m, vmax at q = 90 deg: 298.9 km/h
qmax for 1000 km/h: 20.530 deg (does not depend on the target speed)
speed km/h | lead deg  | reachable
      1000 |   10.4915 | no
       800 |    8.4270 | no
       600 |    6.3402 | no
       400 |    4.2364 | no
       200 |    2.1211 | yes

distance m | vmax km/h | qmax deg
       500 |      99.6 |    8.876
      1000 |     199.2 |   14.643
      1500 |     298.9 |   20.530
      2000 |     398.5 |   26.613
      2500 |     498.1 |   32.992
      3000 |     597.7 |   39.809

distance m | vmax km/h | qmax deg |  200 km/h |  400 km/h |  600 km/h |  800 km/h | 1000 km/h |
       500 |      99.6 |    8.876 |      no   |      no   |      no   |      no   |      no   |
      1000 |     199.2 |   14.643 |      no   |      no   |      no   |      no   |      no   |
      1500 |     298.9 |   20.530 |     yes   |      no   |      no   |      no   |      no   |
      2000 |     398.5 |   26.613 |     yes   |      no   |      no   |      no   |      no   |
      2500 |     498.1 |   32.992 |     yes   |     yes   |      no   |      no   |      no   |
      3000 |     597.7 |   39.809 |     yes   |     yes   |      no   |      no   |      no   |

course deg |   500 m |  1000 m |  1500 m |  2000 m |  2500 m |  3000 m |   (vmax km/h)
        10 |   836.1 |  1672.3 |  2508.4 |  3344.5 |  4180.7 |  5016.8 |
        20 |   343.5 |   687.0 |  1030.5 |  1374.0 |  1717.5 |  2061.0 |
        30 |   220.4 |   440.7 |   661.1 |   881.5 |  1101.8 |  1322.2 |
        40 |   165.9 |   331.9 |   497.8 |   663.7 |   829.6 |   995.6 |
        50 |   136.4 |   272.8 |   409.1 |   545.5 |   681.9 |   818.3 |
        60 |   118.8 |   237.7 |   356.5 |   475.3 |   594.1 |   713.0 |
        70 |   108.2 |   216.4 |   324.6 |   432.8 |   541.0 |   649.2 |
        80 |   102.2 |   204.3 |   306.5 |   408.6 |   510.8 |   612.9 |
        90 |    99.6 |   199.2 |   298.9 |   398.5 |   498.1 |   597.7 |
```

After the result for the given speed the executable prints `vmax`, `qmax` (which
does not depend on the target speed) and a table of the lead for 1000, 800, 600, 400 and
200 km/h at the same distance, a table of `vmax` and `qmax` for the distances 500, 1000, 1500, 2000, 2500 and 3000 m, and a reachability table (yes/no) of the same distances against 200, 400, 600, 800 and 1000 km/h, and a table of the maximum speed for the course angles 10-90 degrees (the boundary of the reachable area). Other table speeds can be listed after the distance:
`./stinger_lead 640 512 2.13 2.13 600 1500 900 700 500` (up to 32).
The executable prints each value in radians and degrees; the library returns radians only.

`width_px` and `height_px` must be the pixel size the clicks refer to.
