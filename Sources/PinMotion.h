#include "Correlate.h"
static CGEventSourceRef localSource;
static EdgePin recent;
static double syncTime;
static const double holdInterval = .068, releaseInterval = .058;
static BOOL releaseScheduled;
static void startRebase(void) {
    recent = (EdgePin){0};
    if (!localSource)
        localSource = CGEventSourceCreate(kCGEventSourceStateCombinedSessionState);
    if (localSource)
        CGEventSourceSetLocalEventsSuppressionInterval(localSource, 0);
}
// This source belongs to iTouchCage. Do not suppress any keyboard, button or
// scroll event classes. Renew the pointer hold only on a filtered move.
static BOOL lockedInterval;
static void finishQuiet(void) {
    if (lockedInterval && localSource)
        CGEventSourceSetLocalEventsSuppressionInterval(localSource, 0);
    lockedInterval = NO;
}
static void forgetCursor(void) {
    finishQuiet();
    recent = (EdgePin){0};
    clearPin();
    cursorOwner = NULL;
}
static void endRebase(void) {
    forgetCursor();
    if (localSource) {
        CFRelease(localSource);
        localSource = NULL;
    }
}
// The pre-tap hardware position keeps accumulating even if the event is
// discarded. A warp to the unchanged visible point can be optimized away.
// Rebase via two distinct adjacent points, in one main-loop turn. Never
// post clicks, alter acceleration, hide the pointer, or disconnect devices.
static BOOL syncPoints(CGPoint visible, CGRect b, CGPoint *first, CGPoint *last) {
    if (!CGRectContainsPoint(b, visible) || b.size.width < 4 || b.size.height < 2)
        return NO;
    double x = fmin(CGRectGetMaxX(b) - 1, fmax(CGRectGetMinX(b), round(visible.x)));
    double y = fmin(CGRectGetMaxY(b) - 1, fmax(CGRectGetMinY(b), round(visible.y)));
    *last = CGPointMake(x, y);
    *first = CGPointMake(x + (x < CGRectGetMidX(b) ? 1 : -1), y);
    return CGRectContainsPoint(b, *first) && CGRectContainsPoint(b, *last);
}
static BOOL resync(CGPoint visible) {
    CGDirectDisplayID display = 0;
    uint32_t count = 0;
    if (CGGetDisplaysWithPoint(visible, 1, &display, &count) != kCGErrorSuccess || !count)
        return NO;
    CGPoint first, last;
    if (!syncPoints(visible, CGDisplayBounds(display), &first, &last))
        return NO;
    CGError a = CGWarpMouseCursorPosition(first);
    CGError b = CGWarpMouseCursorPosition(last);
    return a == kCGErrorSuccess && b == kCGErrorSuccess;
}
static BOOL reassertPosition(CGPoint here) {
    // The first correction puts us on an integer display point. Do not round
    // an initial fractional point across the edge of a connected display.
    if (here.x == round(here.x) && here.y == round(here.y))
        return CGWarpMouseCursorPosition(here) == kCGErrorSuccess;
    CGDirectDisplayID display;
    uint32_t n = 0;
    CGPoint first, last;
    return CGGetDisplaysWithPoint(here, 1, &display, &n) == kCGErrorSuccess && n &&
           syncPoints(here, CGDisplayBounds(display), &first, &last) &&
           CGWarpMouseCursorPosition(last) == kCGErrorSuccess;
}
static BOOL anyPressed(void) {
    for (CGMouseButton button = kCGMouseButtonLeft; button <= kCGMouseButtonCenter; button++)
        if (CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, button))
            return YES;
    return NO;
}
static void finishEdge(uint64_t epoch) {
    PadState *ctx = cursorOwner;
    if (!ctx || !epoch || !pin.pending || pin.epoch != epoch)
        return;
    // A release while the user holds a physical button is handled by the up event.
    if (!pin.three && (ctx->dropped[0] || ctx->dropped[1]) && anyPressed()) {
        finishQuiet();
        return;
    }
    BOOL wasLocked = lockedInterval;
    finishQuiet();
    EdgePin old = pin;
    clearPin();
    // Another device or program moving the cursor takes priority. Always use
    // the current position, never restore a coordinate from an older stroke.
    CGPoint here;
    if (!filtering || !ctx->motion || now() - old.last > .22 || ctx->held[1] ||
        (!old.three && (ctx->held[0] || anyPressed())) || !cursorPosition(&here) ||
        gap(here, old.visible) > 1.5)
        return;
    // At lift, never move to a stale anchor or detour via an adjacent pixel.
    if ((wasLocked || old.fixed) ? reassertPosition(here) : resync(here)) {
        restored++;
        recent = old;
        syncTime = now();
    } else
        restoreError++;
}
// The displayed hardware cursor may be sampled partway along a move before
// Quartz discards it. Only retain the anchor for points on that move's path.
// A position outside both paths is an unrelated change and takes priority.
static BOOL onHeldPath(CGPoint here, CGPoint start, CGPoint end) {
    if (gap(here, start) <= 1.5)
        return YES;
    CGFloat dx = end.x - start.x, dy = end.y - start.y;
    CGFloat square = dx * dx + dy * dy;
    if (!isfinite(square) || square < .0001)
        return NO;
    CGFloat t = ((here.x - start.x) * dx + (here.y - start.y) * dy) / square;
    t = fmax(0, fmin(1, t));
    return gap(here, CGPointMake(start.x + t * dx, start.y + t * dy)) <= 1.5;
}
// Keep at most one pending timeout for the single physical pointer. A callback
// queued before a handoff can only act on the current pin, after its own full
// quiet interval. A real lift or a move into the center still ends it promptly.
static void scheduleRelease(double delay) {
    if (releaseScheduled)
        return;
    releaseScheduled = YES;
    dispatch_time_t deadline = dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay * NSEC_PER_SEC));
    dispatch_after(deadline, dispatch_get_main_queue(), ^{
        releaseScheduled = NO;
        if (!pin.pending)
            return;
        double remaining = pin.last + releaseInterval - now();
        if (remaining > 0)
            scheduleRelease(remaining);
        else
            finishEdge(pin.epoch);
    });
}
static void recordMove(PadState *ctx, uint64_t key, CGPoint raw, double time, BOOL three, BOOL fixed) {
    if (ctx != cursorOwner)
        forgetCursor();
    cursorOwner = ctx;
    CGPoint visible;
    if (!key || !ctx->motion || !isfinite(raw.x) || !isfinite(raw.y) || !cursorPosition(&visible)) {
        forgetCursor();
        return;
    }
    if (filtering && localSource && !ctx->held[1] &&
        (three || (!ctx->held[0] && (!anyPressed() || ctx->dropped[0] || ctx->dropped[1])))) {
        BOOL continuous = fixed && pin.fixed && pin.pending && pin.epoch == key && lockedInterval &&
                          time >= pin.last && time - pin.last < holdInterval;
        // A controller can report its proposed hardware location before a
        // rejected move reaches the event tap. Never walk the held point
        // along those proposals. Independent mouse/app events clear the pin
        // in dispatchInput, and unrelated external warps take precedence.
        if (continuous &&
            (onHeldPath(visible, pin.visible, raw) || onHeldPath(visible, pin.visible, pin.proposed)))
            visible = pin.visible;
        if (!lockedInterval) {
            CGEventSourceSetLocalEventsSuppressionInterval(localSource, holdInterval);
            lockedInterval = YES;
            if (!fixed && !resync(visible))
                restoreError++;
        }
        if (!reassertPosition(visible))
            restoreError++;
    }
    recent = (EdgePin){0};
    pin = (EdgePin){key, visible, raw, time, YES, three, fixed};
    scheduleRelease(releaseInterval);
}
static BOOL trustedMotion(PadState *ctx, Contacts c, uint64_t from, CGEventType type, BOOL systemEvent,
                          double t) {
    return confirmedContinuation(
        from, ctx->target, ctx->motion && type == kCGEventMouseMoved, systemEvent,
        c.count == 1 && (c.edge == 1 || c.controlScroll) && !c.invalid && c.movingUntil > t, c.epoch, t);
}
// If the very next valid event was already queued before the contact-end
// callback, preserve its own step but remove a stale absolute offset.
static CGPoint subtractPt(CGPoint a, CGPoint b) { return CGPointMake(a.x - b.x, a.y - b.y); }
static BOOL staleStep(EdgePin prev, CGPoint visible, CGPoint incoming, CGPoint delta, CGPoint *rebased) {
    if (!prev.pending || gap(visible, prev.visible) > 1.5)
        return NO;
    double carry = gap(prev.proposed, prev.visible);
    if (carry < 2.0 || !isfinite(carry))
        return NO;
    CGPoint diff = subtractPt(incoming, prev.proposed), step = subtractPt(incoming, visible);
    double size = hypot(delta.x, delta.y);
    // A normal move can pass near the discarded endpoint. When its own delta
    // explains the new location better, leave it alone.
    if (gap(step, delta) <= 1.0 || gap(step, delta) <= gap(diff, delta))
        return NO;
    if (hypot(diff.x, diff.y) > fmax(3.0, 2 * size + 1))
        return NO;
    *rebased = CGPointMake(visible.x + diff.x, visible.y + diff.y);
    return YES;
}
// Some clients use relative motion. After a successful warp, a fresh location
// can still have a delta containing the inverse of precisely the hidden travel.
static BOOL staleDelta(EdgePin prev, CGPoint visible, CGPoint incoming, CGPoint delta) {
    if (!prev.pending || gap(visible, prev.visible) > 1.5)
        return NO;
    CGPoint carry = subtractPt(prev.proposed, prev.visible);
    CGPoint residual = subtractPt(subtractPt(incoming, visible), delta);
    double n = hypot(carry.x, carry.y);
    return n >= 3 && gap(carry, residual) <= fmin(n * .4, 1.8 + n * .05);
}
static void writeDelta(CGEventRef event, CGPoint from, CGPoint to) {
    CGEventSetDoubleValueField(event, kCGMouseEventDeltaX, to.x - from.x);
    CGEventSetDoubleValueField(event, kCGMouseEventDeltaY, to.y - from.y);
}
static void handoff(PadState *ctx, CGEventType type, CGEventRef event, uint64_t from) {
    finishQuiet();
    EdgePin prev = pin.pending ? pin : recent;
    BOOL after = !pin.pending;
    clearPin();
    recent = (EdgePin){0};
    if (ctx != cursorOwner || !prev.pending || !ctx->motion || from != ctx->target)
        return;
    if (type != kCGEventMouseMoved && !isDown(type))
        return;
    // shouldDrop has already accepted this down. Do not mistake its own newly
    // set held bit for a drag that was in progress before the gesture.
    if ((ctx->held[0] && type != kCGEventLeftMouseDown) || (ctx->held[1] && type != kCGEventRightMouseDown))
        return;
    double time = now();
    if ((after && time - syncTime > 4) || (!after && time - prev.last > .22))
        return;
    CGPoint here, corrected, pt = CGEventGetLocation(event);
    if (!cursorPosition(&here))
        return;
    CGPoint delta = CGPointMake(CGEventGetDoubleValueField(event, kCGMouseEventDeltaX),
                                CGEventGetDoubleValueField(event, kCGMouseEventDeltaY));
    double stamp = (double)CGEventGetTimestamp(event) * 1e-9;
    // Prefer generation time, not delivery order. The next *fresh* step can
    // legitimately point toward the discarded endpoint as well.
    BOOL validClock = stamp > 0 && fabs(stamp - time) < .25;
    BOOL queued = !after || (time - syncTime <= .030 &&
                             (validClock ? stamp <= syncTime : gap(pt, prev.proposed) + 1 < gap(pt, here)));
    if (!queued && after && type == kCGEventMouseMoved && staleDelta(prev, here, pt, delta)) {
        writeDelta(event, here, pt);
        return;
    }
    if (!queued)
        return;
    if (isDown(type))
        delta = CGPointZero;
    if (staleStep(prev, here, pt, delta, &corrected)) {
        if (isDown(type))
            corrected = here;
        CGEventSetLocation(event, corrected);
        if (type == kCGEventMouseMoved)
            writeDelta(event, here, corrected);
        if (prev.fixed ? reassertPosition(corrected) : resync(corrected)) {
            restored++;
            recent = (EdgePin){prev.epoch, corrected, pt, time, YES, NO, prev.fixed};
            syncTime = now();
        } else
            restoreError++;
    }
}
