/*
 * stinger_lead.h - lead calculator for the Stinger PSR reticle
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

    /* Maximum course angle (aspect), at most 90 degrees, at which the lead
     * above is reached: for the courses up to qmax the lead fits the screen. */
    float qmax;
} stinger_lead_t;

/*
 * Lead angle (rad) for the course angle: the angle between the line of sight
 * to the target now and after the lead time (1 s), as seen from the shooter.
 *
 * course_rad is the angle between the target velocity and the line of sight:
 * 90 degrees is the crossing course, 0 is a target moving away, 180 degrees is
 * a target coming straight at the shooter.
 *
 *   lead = atan2(V * t * sin(q), D + V * t * cos(q))
 *
 * Non-positive speed or distance give 0.
 */
float stinger_lead_angle(float speed_kmh, float dist_m, float course_rad);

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

/*
 * Maximum speed (km/h) of a target on the crossing course (q = 90 degrees)
 * whose full lead still fits into the screen, for the given distance.
 * For any target slower than this, qmax is 90 degrees.
 *
 * Non-positive arguments give 0.
 */
float stinger_lead_vmax(float width_px, float click_x, float dist_m);

/*
 * Curve of the reticle angles over the speeds: for each of the n speeds
 * (km/h) fills out[i] the same way as stinger_lead_calc() does. For the
 * target speed above stinger_lead_vmax() qmax is the course angle at which
 * the canoes reach the screen edge.
 *
 * speeds_kmh and out must have n elements.
 */
void stinger_lead_curve(float width_px, float height_px,
                        float click_x, float click_y, float dist_m,
                        const float *speeds_kmh, stinger_lead_t *out, int n);

#ifdef __cplusplus
}
#endif

#endif /* STINGER_LEAD_H */
