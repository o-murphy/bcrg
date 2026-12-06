/*
 * stinger_lead.c - lead calculator for the Stinger PSR reticle
 *
 * Implementation of stinger_lead.h. The formulas are the same as in
 * templates/stinger-psr-lead-qmax.lua (keep the two in sync).
 *
 * Build the object:      cc -O2 -std=c99 -c stinger_lead.c   (links with -lm)
 * Build the executable:  cc -O2 -std=c99 -DSTINGER_LEAD_MAIN -o stinger_lead stinger_lead.c -lm
 */

#include <math.h>
#include <stdio.h>
#include <stdlib.h>

#include "stinger_lead.h"

#define PI_D        3.14159265358979323846
#define DEG_TO_RAD  (PI_D / 180.0)

/* Click values are cm@100m per pixel: 1 cm@100m = 0.1 mrad = 1e-4 rad */
#define CLICK_TO_RAD 1e-4

#define ELEVATION_MAX_DEG  10.0   /* B to the canoes' top line */
#define ELEVATION_GAP_DEG   0.0   /* margin when the vertical FOV is too small */
#define LEAD_MAX_DEG       10.0   /* largest canoe offset, to each side */
#define CANOE_DIAMETER_DEG  0.5   /* canoes C and E */
#define LEAD_TIME_S         1.0   /* lead time t */
#define TARGET_VMAX_KMH  1000.0   /* the fastest target, for QMAX (keep in sync with TARGET_VMAX_KMH in the template) */

static double clamp_nonneg(double v)
{
    return v > 0.0 ? v : 0.0;
}

/* Circle radius = the canoe offset: the largest lead the screen allows,
 * at most LEAD_MAX_DEG. Depends only on the field of view and the canoes. */
static double circle_rad(double hfov_rad)
{
    double radius = CANOE_DIAMETER_DEG * DEG_TO_RAD / 2.0;
    double lim = LEAD_MAX_DEG * DEG_TO_RAD;
    double c = hfov_rad / 2.0 - radius;
    if (c > lim) {
        c = lim;
    }
    return clamp_nonneg(c);
}

/* Maximum course angle: the course at which the lead of the fastest target
 * (TARGET_VMAX_KMH) reaches the circle radius, sin(q - R) = D sin(R) / (V t).
 * At most 90 degrees. Depends only on the field of view and the distance. */
static double qmax_rad(double circle, double dist_m)
{
    if (circle <= 0.0 || dist_m <= 0.0) {
        return 0.0;
    }
    double s = TARGET_VMAX_KMH / 3.6 * LEAD_TIME_S;
    double k = dist_m * sin(circle) / s;
    if (k >= 1.0) {
        return PI_D / 2.0;
    }
    double q = circle + asin(k);
    return q > PI_D / 2.0 ? PI_D / 2.0 : q;
}

float stinger_lead_angle(float speed_kmh, float dist_m, float course_rad)
{
    if (speed_kmh <= 0.0f || dist_m <= 0.0f) {
        return 0.0f;
    }
    double s = (double)speed_kmh / 3.6 * LEAD_TIME_S;
    double q = (double)course_rad;
    return (float)atan2(s * sin(q), (double)dist_m + s * cos(q));
}

stinger_lead_t stinger_lead_calc(float width_px, float height_px,
                                 float click_x, float click_y,
                                 float speed_kmh, float dist_m)
{
    stinger_lead_t r = {0.0f, 0.0f, 0.0f, 0.0f, 0.0f, 0};

    if (width_px <= 0.0f || height_px <= 0.0f || click_x <= 0.0f ||
        click_y <= 0.0f || speed_kmh <= 0.0f || dist_m <= 0.0f) {
        return r;
    }

    double hfov = (double)width_px * click_x * CLICK_TO_RAD;
    double vfov = (double)height_px * click_y * CLICK_TO_RAD;

    /* Elevation: 10 degrees, squeezed if the vertical FOV is too small */
    double elev = ELEVATION_MAX_DEG * DEG_TO_RAD;
    double elev_fit = vfov - ELEVATION_GAP_DEG * DEG_TO_RAD;
    if (elev_fit < elev) {
        elev = elev_fit;
    }
    elev = clamp_nonneg(elev);

    /* Circle and canoes: the screen limit, independent of speed and distance */
    double circle = circle_rad(hfov);

    /* Target lead on the crossing course: atan(V t / D) */
    double s = (double)speed_kmh / 3.6 * LEAD_TIME_S;
    double lead = atan2(s, (double)dist_m);

    /* Maximum course angle for the fastest target: independent of the speed */
    double qmax = qmax_rad(circle, (double)dist_m);

    r.elevation = (float)elev;
    r.circle = (float)circle;
    r.canoe = (float)circle;
    r.lead = (float)lead;
    r.qmax = (float)qmax;
    r.reachable = lead <= circle ? 1 : 0;
    return r;
}

float stinger_lead_qmax(float width_px, float click_x, float dist_m)
{
    if (width_px <= 0.0f || click_x <= 0.0f || dist_m <= 0.0f) {
        return 0.0f;
    }
    double hfov = (double)width_px * click_x * CLICK_TO_RAD;
    return (float)qmax_rad(circle_rad(hfov), (double)dist_m);
}

float stinger_lead_vmax(float width_px, float click_x, float dist_m)
{
    if (width_px <= 0.0f || click_x <= 0.0f || dist_m <= 0.0f) {
        return 0.0f;
    }
    double hfov = (double)width_px * click_x * CLICK_TO_RAD;
    double circle = circle_rad(hfov);
    /* Largest speed whose crossing lead still fits into the circle */
    return (float)((double)dist_m * tan(circle) / LEAD_TIME_S * 3.6);
}

void stinger_lead_curve(float width_px, float height_px,
                        float click_x, float click_y, float dist_m,
                        const float *speeds_kmh, stinger_lead_t *out, int n)
{
    for (int i = 0; i < n; i++) {
        out[i] = stinger_lead_calc(width_px, height_px, click_x, click_y,
                                   speeds_kmh[i], dist_m);
    }
}

#ifdef STINGER_LEAD_MAIN

static void print_angle(const char *label, double rad)
{
    printf("%-10s%.6f rad %9.4f deg\n", label, rad, rad / DEG_TO_RAD);
}

int main(int argc, char **argv)
{
    if (argc < 7) {
        fprintf(stderr,
                "usage: %s <width_px> <height_px> <click_x> <click_y> "
                "<speed_kmh> <dist_m> [table_speed_kmh ...]\n", argv[0]);
        return 1;
    }

    float w = (float)atof(argv[1]);
    float h = (float)atof(argv[2]);
    float cx = (float)atof(argv[3]);
    float cy = (float)atof(argv[4]);
    float speed = (float)atof(argv[5]);
    float dist = (float)atof(argv[6]);

    stinger_lead_t r = stinger_lead_calc(w, h, cx, cy, speed, dist);

    double hfov = (double)w * cx * CLICK_TO_RAD;
    double vfov = (double)h * cy * CLICK_TO_RAD;
    print_angle("hfov", hfov);
    print_angle("vfov", vfov);
    print_angle("elevation", r.elevation);
    print_angle("circle", r.circle);
    print_angle("canoe", r.canoe);
    print_angle("lead", r.lead);
    print_angle("qmax", r.qmax);
    printf("reachable %s (lead %s circle)\n",
           r.reachable ? "yes" : "no", r.reachable ? "fits in" : "exceeds");

    printf("\ndistance %.0f m, vmax at q = 90 deg: %.1f km/h\n",
           (double)dist, (double)stinger_lead_vmax(w, cx, dist));
    printf("qmax for %.0f km/h: %.3f deg (does not depend on the target speed)\n",
           TARGET_VMAX_KMH, (double)stinger_lead_qmax(w, cx, dist) / DEG_TO_RAD);

    /* Table: the given speeds, or 1000, 800, 600, 400 km/h */
    float default_speeds[] = {1000.0f, 800.0f, 600.0f, 400.0f};
    float *speeds = default_speeds;
    int n = 4;
    float *user = NULL;
    if (argc > 7) {
        n = argc - 7;
        if (n > 32) {
            n = 32;
        }
        user = malloc((size_t)n * sizeof(float));
        if (user == NULL) {
            fprintf(stderr, "out of memory\n");
            return 1;
        }
        for (int i = 0; i < n; i++) {
            user[i] = (float)atof(argv[7 + i]);
        }
        speeds = user;
    }

    stinger_lead_t *out = malloc((size_t)n * sizeof(stinger_lead_t));
    if (out == NULL) {
        free(user);
        fprintf(stderr, "out of memory\n");
        return 1;
    }
    stinger_lead_curve(w, h, cx, cy, dist, speeds, out, n);

    printf("speed km/h | lead deg  | reachable\n");
    for (int i = 0; i < n; i++) {
        printf("%10.0f | %9.4f | %s\n", (double)speeds[i],
               (double)(out[i].lead / DEG_TO_RAD), out[i].reachable ? "yes" : "no");
    }

    free(out);
    free(user);
    return 0;
}

#endif /* STINGER_LEAD_MAIN */
