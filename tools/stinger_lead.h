/*
 * stinger_lead.h - lead calculator for templates/stinger-psr-lead.lua
 *
 * All angles are in radians, all values are 32-bit float.
 */

#ifndef STINGER_LEAD_H
#define STINGER_LEAD_H

#ifdef __cplusplus
extern "C" {
#endif

typedef struct {
    /* Vertical angle between the center of B and the canoes' top line.
     * Always 10 degrees, unless the vertical FOV is too small: then the
     * reticle is squeezed to vertical FOV minus 1 degree. */
    float elevation;

    /* Horizontal lead: the canoe offset from the center, at most 10 degrees
     * to each side. If the screen does not allow it, the largest lead that
     * still fits into the field of view. */
    float lead;

    /* Maximum course angle (aspect) for this click, at which the lead above
     * is reached. */
    float qmax;
} stinger_lead_t;

/*
 * Calculates the reticle angles.
 *
 * width_px, height_px  sensor / video size, pixels
 * click_x, click_y     click values, cm@100m per pixel
 * speed_kmh            target speed, km/h
 * dist_m               distance to the target, m
 *
 * Non-positive arguments give an all-zero result.
 */
stinger_lead_t stinger_lead_calc(float width_px, float height_px,
                                 float click_x, float click_y,
                                 float speed_kmh, float dist_m);

#ifdef __cplusplus
}
#endif

#endif /* STINGER_LEAD_H */
