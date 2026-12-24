// Only evaluate native wheel packets belonging to the selected trackpad.
// The event already represents a scroll. Do not infer a three-finger drag
// from two central fingers plus a palm at the margin. Keep the OS's native
// speed, direction, phase, coalescing and inertia unmodified.

static int64_t mixedScroll, passedMomentum;
static void clearWheel(PadState *ctx) { ctx->wheel = (WheelSequence){0}; }
static BOOL suppressWheel(PadState *ctx, Contacts c, CGEventRef e, double t) {
    if (c.invalid) {
        clearWheel(ctx);
        return NO;
    }
    const int phase = (int)CGEventGetIntegerValueField(e, kCGScrollWheelEventScrollPhase);
    const int inertia = (int)CGEventGetIntegerValueField(e, kCGScrollWheelEventMomentumPhase);
    const BOOL start = (phase & (kCGScrollPhaseBegan | kCGScrollPhaseMayBegin)) != 0;
    const BOOL end = (phase & (kCGScrollPhaseEnded | kCGScrollPhaseCancelled)) != 0;
    const int inside = interior(c);
    if (ctx->wheel.valid && (t < ctx->wheel.last || t - ctx->wheel.last > .50))
        clearWheel(ctx);
    // Inertia belongs to the last real scroll, even when only the palm is left.
    // Check this first: a stop can coincide with the next contact.
    if (inertia) {
        if (c.controlScroll && ctx->wheel.valid && inertia != kCGMomentumScrollPhaseEnd)
            ctx->wheel.allowed = NO;
        BOOL pass = ctx->wheel.valid ? ctx->wheel.allowed : !(c.edge || c.clickUntil > t);
        if (c.controlScroll && !ctx->wheel.valid)
            pass = NO;
        if (ctx->wheel.valid) {
            ctx->wheel.last = t;
            ctx->wheel.momentum = YES;
        } else
            ctx->wheel = (WheelSequence){YES, pass, pass, YES, YES, t, c.edge};
        if (pass)
            passedMomentum++;
        if (inertia == kCGMomentumScrollPhaseEnd)
            clearWheel(ctx);
        return !pass;
    }
    if (start || ctx->wheel.momentum || (ctx->wheel.ended && !end))
        clearWheel(ctx);
    if (end && ctx->wheel.valid) {
        if (c.controlScroll)
            ctx->wheel.allowed = NO;
        // Always terminate a delivered phase. Never release a blocked gesture's
        // inertia just because all the fingers (or only the palm) have lifted.
        BOOL pass = ctx->wheel.everDelivered;
        if (pass && !ctx->wheel.allowed) {
            const CGEventField fields[] = {
                kCGScrollWheelEventDeltaAxis1,        kCGScrollWheelEventDeltaAxis2,
                kCGScrollWheelEventPointDeltaAxis1,   kCGScrollWheelEventPointDeltaAxis2,
                kCGScrollWheelEventFixedPtDeltaAxis1, kCGScrollWheelEventFixedPtDeltaAxis2};
            for (unsigned i = 0; i < sizeof(fields) / sizeof(fields[0]); i++)
                CGEventSetDoubleValueField(e, fields[i], 0);
        }
        ctx->wheel.ended = YES;
        ctx->wheel.last = t;
        if (phase & kCGScrollPhaseCancelled)
            ctx->wheel.allowed = NO;
        return !pass;
    }
    BOOL pass = inside >= 2 || (!c.edge && c.clickUntil <= t);
    // The driver sometimes delivers a final changed packet just after the
    // two fingers lift, one frame before Ended. A new edge cannot claim it.
    if (!pass && ctx->wheel.valid && ctx->wheel.allowed && ctx->wheel.lastPair > 0 && !start &&
        t - ctx->wheel.lastPair < .040 && c.edge <= ctx->wheel.edge && c.count <= 1 &&
        (phase & kCGScrollPhaseChanged))
        pass = YES;
    if (c.count >= 3 && ctx->drag.active &&
        (ctx->held[0] || (t >= ctx->drag.last && t - ctx->drag.last < .065)))
        pass = NO;
    // A recognized control retains the wheel stream until the pair lifts,
    // even if it drifts back into the usable area.
    if (c.controlScroll)
        pass = NO;
    if (pass && c.edge && inside >= 2)
        mixedScroll++;
    if (pass && ctx->wheel.valid && !ctx->wheel.everDelivered && !end && phase == kCGScrollPhaseChanged)
        CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseBegan);
    double latest = (pass && inside >= 2) ? t : ctx->wheel.lastPair;
    ctx->wheel = (WheelSequence){YES, pass, pass || ctx->wheel.everDelivered, NO, end, t, c.edge, latest};
    return !pass;
}
