# stinger_lead

Small C calculator for the Stinger PSR reticle.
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

The lead formula and its reference values come from an unverified source.

| Constant | Value |
| --- | --- |
| `ELEVATION_MAX` | 10° |
| `ELEVATION_GAP` | 1° |
| `LEAD_MAX` | 10° |
| `CANOE_DIAMETER` | 1° |
| `LEAD_TIME_S` | 1 s |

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

The same header provides the curve over the speeds and the speed limit:

```c
/* maximum speed (km/h) at q = 90 deg whose full lead fits into the screen */
float vmax = stinger_lead_vmax(width_px, click_x, dist_m);

/* the same result as stinger_lead_calc() for each of the n speeds */
stinger_lead_curve(width_px, height_px, click_x, click_y, dist_m,
                   speeds_kmh, out, n);
```

For a target faster than `vmax`, the pair (`speed`, `qmax`) lies on the curve
`speed * sin(qmax) = vmax` (at q = 90°, `speed = vmax`).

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
elevation 0.091603 rad    5.2484 deg
lead      0.059433 rad    3.4053 deg
qmax      0.565136 rad   32.3799 deg

distance 1500 m, vmax at q = 90 deg: 321.3 km/h
speed km/h | qmax                    
      1000 | 0.327122 rad  18.743 deg
       800 | 0.413316 rad  23.681 deg
       600 | 0.565136 rad  32.380 deg
       400 | 0.932809 rad  53.446 deg
```

After the result for the given speed the executable prints a table of
`qmax` for 1000, 800, 600 and 400 km/h at the same distance, and `vmax`. Other
table speeds can be listed after the distance:
`./stinger_lead 640 512 2.13 2.13 600 1500 900 700 500` (up to 32).
For speeds below `vmax` the lead is smaller than the screen limit and `qmax` is 90°.
The executable prints each value in radians and degrees; the library returns radians only.

`width_px` and `height_px` must be the pixel size the clicks refer to.
