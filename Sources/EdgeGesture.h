// Contact recognition is independent of macOS scroll direction and inertia.
// All calls here are protected by the existing contact lock.
typedef enum { GestureIdle, FirstDown, Armed, Adjusting, WaitForLift } GesturePhase;
typedef struct {
    GesturePhase phase;
    EdgeSide side;
    EdgeAction action;
    double down, last;
    int ids[2];
    CGPoint anchor[2];
    BOOL claimed;
} EdgeGesture;

// Keep the same ownership as the drawing: the side strips run full height.
// A corner can never change the selected control mid-gesture.
static EdgeSide sideAt(CGPoint p, Margins m) {
    if ((float)p.x < (float)m.left)
        return LeftSide;
    if ((float)p.x > (float)(1 - m.right))
        return RightSide;
    if ((float)p.y > (float)(1 - m.top))
        return TopSide;
    if ((float)p.y < (float)m.bottom)
        return BottomSide;
    return SideCount;
}
static int cancelGesture(EdgeGesture *g) {
    g->phase = WaitForLift;
    return 0;
}
static int trackGesture(EdgeGesture *g, const Contacts *c, Margins bounds, EdgeLayout layout) {
    const double t = c->frameTime;
    if (c->invalid)
        return cancelGesture(g);
    if (!c->count) {
        *g = (EdgeGesture){0};
        return 0;
    }
    if (!layout.enabled || g->phase == WaitForLift || c->count > (layout.single ? 1 : 2) ||
        c->count != c->edge)
        return cancelGesture(g);
    if (g->phase == GestureIdle) {
        EdgeSide side = sideAt(c->p[0], bounds);
        if (side == SideCount || layout.actions[side] == ProtectOnly)
            return cancelGesture(g);
        *g = (EdgeGesture){.phase = layout.single ? Armed : FirstDown,
                           .side = side,
                           .action = layout.actions[side],
                           .down = t,
                           .last = t,
                           .ids = {c->ids[0]},
                           .anchor = {c->p[0]}};
    }
    if (t < g->last || t - g->last > .25 || layout.actions[g->side] != g->action)
        return cancelGesture(g);
    g->last = t;
    for (int i = 0; i < c->count; i++)
        if (sideAt(c->p[i], bounds) != g->side)
            return cancelGesture(g);
    int i = contactIndex(c, g->ids[0]);
    if (i < 0)
        return cancelGesture(g);
    CGPoint a = c->p[i];
    if (g->phase == FirstDown) {
        if (t - g->down > .23 || gap(a, g->anchor[0]) > .035)
            return cancelGesture(g);
        if (c->count == 1)
            return 0;
        if (c->ids[0] == c->ids[1])
            return cancelGesture(g);
        g->phase = Armed;
        g->ids[1] = c->ids[1 - i];
        g->anchor[0] = a;
        g->anchor[1] = c->p[1 - i];
        return 0;
    }
    // A remaining finger, replacement finger or third touch cannot restart it.
    if ((!layout.single && (c->count != 2 || c->ids[1 - i] != g->ids[1])) ||
        (g->phase == Armed && t - g->down > (layout.single ? .50 : .82)))
        return cancelGesture(g);
    CGPoint b = layout.single ? a : c->p[1 - i];
    BOOL side = g->side < 2;
    // Work in units of pad height so the two axes feel alike on a Magic Trackpad.
    double u[2], v[2];
    for (int k = 0; k < 2; k++) {
        CGPoint p = k == 0 ? a : b;
        CGPoint start = g->anchor[layout.single ? 0 : k];
        double x = (p.x - start.x) * 1.4, y = p.y - start.y;
        u[k] = side ? y : x;
        v[k] = side ? x : y;
    }
    double along = (u[0] + u[1]) * .5, across = fmax(fabs(v[0]), fabs(v[1]));
    if (across > .062 || fabs(u[0] - u[1]) > .060 || (u[0] * u[1] < 0 && fabs(u[0] - u[1]) > .032))
        return cancelGesture(g);
    // Require more deliberate motion for one finger. A stationary palm, a short
    // tap, and a stroke arriving from the center never acquire the control.
    if (layout.single && across > .035 && across >= fabs(along) * .7)
        return cancelGesture(g);
    double threshold = g->phase == Armed ? (layout.single ? .068 : .055) : .048;
    if (fabs(along) < threshold || fmin(fabs(u[0]), fabs(u[1])) < .6 * threshold || u[0] * u[1] <= 0 ||
        across > fabs(along) * .70)
        return 0;
    g->phase = Adjusting;
    g->claimed = YES;
    g->anchor[0] = a;
    g->anchor[1] = b;
    int ticks = 1 + (int)floor((fabs(along) - threshold) / .048);
    return (along > 0 ? 1 : -1) * MIN(ticks, 3);
}
