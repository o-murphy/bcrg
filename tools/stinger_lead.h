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
    /* Vertical angle between the center of ring B and the top line of the U
     * brackets. 10 degrees, squeezed if the vertical FOV is too small (the top of
     * ring B and the bottom of the brackets must fit the image). */
    float elevation;

    /* Radius of the large circle (L MAX): half of the angle between the centers
     * of the brackets C and E, at most 10 degrees. Does not depend on speed or
     * distance. */
    float circle;

    /* Offsets of the centers of the brackets C (left) and E (right) from the
     * screen center. The row C..E spans the screen, at most 20 degrees. */
    float canoe_c;
    float canoe_e;

    /* Shift of ring B and the center bracket D to the right of the center. */
    float d_offset;

    /* Target lead for the crossing course (q = 90): atan(V * t / D). */
    float lead;

    /* Maximum course angle: the course at which the lead of the fastest target
     * (1000 km/h) reaches the circle radius. At most 90 degrees. Depends only
     * on the field of view and the distance, not on the target speed. */
    float qmax;

    /* 1 if the target lead fits into the circle (reachable on the crossing
     * course), 0 otherwise. */
    int reachable;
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
 * Maximum course angle (rad) for the fastest target (1000 km/h): the same as
 * stinger_lead_t.qmax. Depends only on the field of view and the distance.
 *
 * Non-positive arguments give 0.
 */
float stinger_lead_qmax(float width_px, float click_x, float dist_m);

/*
 * Maximum speed (km/h) of a target on the crossing course (q = 90 degrees)
 * whose lead still fits into the circle, for the given distance:
 * V = 3.6 * D * tan(circle) / t. Faster targets are not reachable on the
 * crossing course.
 *
 * Non-positive arguments give 0.
 */
float stinger_lead_vmax(float width_px, float click_x, float dist_m);

/* Maximum speed (km/h) for a course angle q (rad): the lead of such a target
 * still fits into the circle. INFINITY if q does not exceed the circle. */
float stinger_lead_vmax_course(float width_px, float click_x, float dist_m, float course_rad);

/*
 * Curve of the reticle angles over the speeds: for each of the n speeds
 * (km/h) fills out[i] the same way as stinger_lead_calc() does. Only lead and
 * reachable depend on the speed.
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
