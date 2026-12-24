#include "Correlate.h"
static CGEventSourceRef localSource;
static EdgePin recent;
static double syncTime;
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
    finishQuiet();
    recent = (EdgePin){0};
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
    for (int i = 0; i < 3; i++)
        if (CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, i))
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
    if (wasLocked ? reassertPosition(here) : resync(here)) {
        restored++;
        recent = old;
        syncTime = now();
    } else
        restoreError++;
}
static void recordMove(PadState *ctx, uint64_t key, CGPoint raw, double time, BOOL three) {
    if (ctx != cursorOwner)
        forgetCursor();
    cursorOwner = ctx;
    if (!key || !ctx->motion) {
        finishQuiet();
        clearPin();
        return;
    }
    CGPoint visible;
    if (!cursorPosition(&visible))
        return;
    if (filtering && localSource && !ctx->held[1] &&
        (three || (!ctx->held[0] && (!anyPressed() || ctx->dropped[0] || ctx->dropped[1])))) {
        if (!lockedInterval) {
            CGEventSourceSetLocalEventsSuppressionInterval(localSource, .068);
            lockedInterval = YES;
            if (!resync(visible))
                restoreError++;
        }
        if (!reassertPosition(visible))
            restoreError++;
    }
    recent = (EdgePin){0};
    pin = (EdgePin){key, visible, raw, time, YES, three};
    // A real up or a move into the center ends this immediately. The 58 ms
    // fallback runs before the 68 ms window expires if the device goes quiet.
    // Nothing can renew it in the absence of another blocked movement.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 58 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        if (pin.last == time)
            finishEdge(key);
    });
}
static BOOL trustedMotion(PadState *ctx, Contacts c, uint64_t from, CGEventType type, BOOL systemEvent,
                          double t) {
    return confirmedContinuation(from, ctx->target, ctx->motion && type == kCGEventMouseMoved, systemEvent,
                                 c.count == 1 && c.edge == 1 && !c.invalid && c.movingUntil > t, c.epoch, t);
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
    double stamp = CGEventGetTimestamp(event) * 1e-9;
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
        if (resync(corrected)) {
            restored++;
            recent = (EdgePin){prev.epoch, corrected, pt, time, YES};
            syncTime = now();
        } else
            restoreError++;
    }
}
