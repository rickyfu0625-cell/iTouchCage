// Only evaluate native wheel packets belonging to the selected trackpad.
// The event already represents a scroll. Do not infer a three-finger drag
// from two central fingers plus a palm at the margin. Keep the OS's native
// speed, direction, phase, coalescing and inertia unmodified.
typedef struct {
    BOOL valid, allowed, everDelivered, momentum, ended;
    double last;
    int edge;
    double lastPair;
} WheelSequence;
static WheelSequence wheel;
static int64_t mixedScroll, passedMomentum;
static void clearWheel(void) { wheel = (WheelSequence){0}; }
static BOOL suppressWheel(Contacts c, CGEventRef e, double t) {
    if (c.invalid) {
        clearWheel();
        return NO;
    }
    const int phase = (int)CGEventGetIntegerValueField(e, kCGScrollWheelEventScrollPhase);
    const int inertia = (int)CGEventGetIntegerValueField(e, kCGScrollWheelEventMomentumPhase);
    const BOOL start = (phase & (kCGScrollPhaseBegan | kCGScrollPhaseMayBegin)) != 0;
    const BOOL end = (phase & (kCGScrollPhaseEnded | kCGScrollPhaseCancelled)) != 0;
    const int inside = interior(c);
    if (wheel.valid && (t < wheel.last || t - wheel.last > .50))
        clearWheel();
    // Inertia belongs to the last real scroll, even when only the palm is left.
    // Check this first: a stop can coincide with the next contact.
    if (inertia) {
        if (c.controlScroll && wheel.valid && inertia != kCGMomentumScrollPhaseEnd)
            wheel.allowed = NO;
        BOOL pass = wheel.valid ? wheel.allowed : !(c.edge || c.clickUntil > t);
        if (c.controlScroll && !wheel.valid)
            pass = NO;
        if (wheel.valid) {
            wheel.last = t;
            wheel.momentum = YES;
        } else
            wheel = (WheelSequence){YES, pass, pass, YES, YES, t, c.edge};
        if (pass)
            passedMomentum++;
        if (inertia == kCGMomentumScrollPhaseEnd)
            clearWheel();
        return !pass;
    }
    if (start || wheel.momentum || (wheel.ended && !end))
        clearWheel();
    if (end && wheel.valid) {
        if (c.controlScroll)
            wheel.allowed = NO;
        // Always terminate a delivered phase. Never release a blocked gesture's
        // inertia just because all the fingers (or only the palm) have lifted.
        BOOL pass = wheel.everDelivered;
        if (pass && !wheel.allowed) {
            const CGEventField fields[] = {
                kCGScrollWheelEventDeltaAxis1,        kCGScrollWheelEventDeltaAxis2,
                kCGScrollWheelEventPointDeltaAxis1,   kCGScrollWheelEventPointDeltaAxis2,
                kCGScrollWheelEventFixedPtDeltaAxis1, kCGScrollWheelEventFixedPtDeltaAxis2};
            for (unsigned i = 0; i < sizeof(fields) / sizeof(fields[0]); i++)
                CGEventSetDoubleValueField(e, fields[i], 0);
        }
        wheel.ended = YES;
        wheel.last = t;
        if (phase & kCGScrollPhaseCancelled)
            wheel.allowed = NO;
        return !pass;
    }
    BOOL pass = inside >= 2 || (!c.edge && c.clickUntil <= t);
    // The driver sometimes delivers a final changed packet just after the
    // two fingers lift, one frame before Ended. A new edge cannot claim it.
    if (!pass && wheel.valid && wheel.allowed && wheel.lastPair > 0 && !start && t - wheel.lastPair < .040 &&
        c.edge <= wheel.edge && c.count <= 1 && (phase & kCGScrollPhaseChanged))
        pass = YES;
    if (c.count >= 3 && edgeDrag.active && (held[0] || (t >= edgeDrag.last && t - edgeDrag.last < .065)))
        pass = NO;
    // A recognized control retains the wheel stream until the pair lifts,
    // even if it drifts back into the usable area.
    if (c.controlScroll)
        pass = NO;
    if (pass && c.edge && inside >= 2)
        mixedScroll++;
    if (pass && wheel.valid && !wheel.everDelivered && !end && phase == kCGScrollPhaseChanged)
        CGEventSetIntegerValueField(e, kCGScrollWheelEventScrollPhase, kCGScrollPhaseBegan);
    double latest = (pass && inside >= 2) ? t : wheel.lastPair;
    wheel = (WheelSequence){YES, pass, pass || wheel.everDelivered, NO, end, t, c.edge, latest};
    return !pass;
}
