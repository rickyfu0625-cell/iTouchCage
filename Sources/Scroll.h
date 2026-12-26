// Only evaluate native wheel packets belonging to the selected trackpad.
// The event already represents a scroll. Do not infer a three-finger drag
// from two central fingers plus a palm at the margin. Keep the OS's native
// speed, direction, phase, coalescing and inertia unmodified.

static int64_t mixedScroll, passedMomentum;
static void clearWheel(PadState *ctx) { ctx->wheel = (WheelSequence){0}; }
// Closing a previously delivered stream must not scroll the page one last time.
static void clearScrollDeltas(CGEventRef event) {
    static const CGEventField fields[] = {
        kCGScrollWheelEventDeltaAxis1,        kCGScrollWheelEventDeltaAxis2,
        kCGScrollWheelEventDeltaAxis3,        kCGScrollWheelEventPointDeltaAxis1,
        kCGScrollWheelEventPointDeltaAxis2,   kCGScrollWheelEventPointDeltaAxis3,
        kCGScrollWheelEventFixedPtDeltaAxis1, kCGScrollWheelEventFixedPtDeltaAxis2,
        kCGScrollWheelEventFixedPtDeltaAxis3};
    for (size_t i = 0; i < sizeof(fields) / sizeof(fields[0]); i++)
        CGEventSetDoubleValueField(event, fields[i], 0);
}
static BOOL suppressWheel(PadState *ctx, Contacts c, CGEventRef e, double t) {
    if (c.invalid) {
        clearWheel(ctx);
        return NO;
    }
    const CGScrollPhase phase = (CGScrollPhase)CGEventGetIntegerValueField(e, kCGScrollWheelEventScrollPhase);
    const CGMomentumScrollPhase inertia =
        (CGMomentumScrollPhase)CGEventGetIntegerValueField(e, kCGScrollWheelEventMomentumPhase);
    const BOOL start = (phase & (kCGScrollPhaseBegan | kCGScrollPhaseMayBegin)) != 0;
    const BOOL end = (phase & (kCGScrollPhaseEnded | kCGScrollPhaseCancelled)) != 0;
    const int inside = interior(c);
    if (ctx->wheel.valid && (t < ctx->wheel.last || t - ctx->wheel.last > .50))
        clearWheel(ctx);
    // Inertia belongs to the last real scroll, even when only the palm is left.
    // Check this first: a stop can coincide with the next contact.
    if (inertia) {
        // Momentum is its own phase. A control can suppress the remaining
        // deltas, but the recipient of a momentum begin still needs its end.
        BOOL delivered = ctx->wheel.momentum && ctx->wheel.everDelivered;
        BOOL pass =
            !c.controlScroll && (ctx->wheel.valid ? ctx->wheel.allowed : !(c.edge || c.clickUntil > t));
        if (inertia == kCGMomentumScrollPhaseEnd) {
            if (!pass && delivered) {
                clearScrollDeltas(e);
                pass = YES;
            }
            clearWheel(ctx);
        } else {
            ctx->wheel = (WheelSequence){.valid = YES,
                                         .allowed = pass,
                                         .everDelivered = delivered || pass,
                                         .momentum = YES,
                                         .ended = YES,
                                         .last = t,
                                         .edge = c.edge};
        }
        if (pass)
            passedMomentum++;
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
        if (pass && !ctx->wheel.allowed)
            clearScrollDeltas(e);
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
    ctx->wheel = (WheelSequence){.valid = YES,
                                 .allowed = pass,
                                 .everDelivered = pass || ctx->wheel.everDelivered,
                                 .ended = end,
                                 .last = t,
                                 .edge = c.edge,
                                 .lastPair = latest};
    return !pass;
}
