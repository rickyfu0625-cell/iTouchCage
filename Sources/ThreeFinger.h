// On Magic Trackpad a three-finger down/up can carry a device ID. macOS
// strips that ID from the intervening drag events but preserves HID source,
// pointing subtype and button. Only associate them with a verified down.

static int64_t linkedDrags, dragStarted, dragPaused, dragResumed;
static void disarmDrag(PadState *ctx) { ctx->drag = (DragLink){0}; }
static void noteDragMembers(PadState *ctx, Contacts c) {
    if (ctx->drag.memberCount || interior(c) != 3)
        return;
    for (int i = 0; i < c.count; i++)
        if (!atEdge(&c, i))
            ctx->drag.members[ctx->drag.memberCount++] = c.ids[i];
}
static BOOL dragOutside(PadState *ctx, Contacts c) {
    if (c.count < 3)
        return NO;
    if (interior(c) < 3)
        return YES;
    // If another finger joins while one of the original three crosses a
    // boundary, the fourth contact cannot stand in for that moving finger.
    if (c.edge)
        for (int j = 0; j < ctx->drag.memberCount; j++) {
            int i = contactIndex(&c, ctx->drag.members[j]);
            if (i >= 0 && atEdge(&c, i))
                return YES;
        }
    return NO;
}
static BOOL nativeDragEvent(CGEventRef e) {
    return CGEventGetIntegerValueField(e, kCGEventSourceUnixProcessID) == 0 &&
           CGEventGetIntegerValueField(e, kCGEventSourceStateID) == kCGEventSourceStateHIDSystemState;
}
static void placeWithoutDelta(CGEventRef e, CGPoint p) {
    CGEventSetLocation(e, p);
    writeDelta(e, p, p);
}
static void endDragHold(void) {
    if (pin.pending && pin.three)
        finishEdge(pin.epoch);
    finishQuiet();
    clearPin();
    recent = (EdgePin){0};
}
// Returns YES only if this function has handled a verified three-finger
// packet. Down and up are otherwise paired in shouldDrop as usual.
static BOOL routeThree(PadState *ctx, CGEventType type, CGEventRef event, uint64_t *from, double time,
                       Contacts c, BOOL block, CGEventRef *result) {
    if (type == kCGEventLeftMouseDown) {
        disarmDrag(ctx);
        if (*from && *from == ctx->target && c.count >= 3 && !c.invalid && nativeDragEvent(event) &&
            CGEventGetIntegerValueField(event, kCGMouseEventSubtype) == NSEventSubtypeTouch) {
            ctx->drag = (DragLink){.active = YES,
                                   .paused = block,
                                   .everInside = !block,
                                   .subtype = NSEventSubtypeTouch,
                                   .number = CGEventGetIntegerValueField(event, kCGMouseEventNumber),
                                   .last = time,
                                   .epoch = c.epoch};
            if (!block)
                noteDragMembers(ctx, c);
        }
        return NO;
    }
    if (!ctx->drag.active)
        return NO;
    if (type == kCGEventLeftMouseUp) {
        if (!*from && nativeDragEvent(event) &&
            CGEventGetIntegerValueField(event, kCGMouseEventSubtype) == ctx->drag.subtype &&
            time >= ctx->drag.last && time - ctx->drag.last < 1.5)
            *from = ctx->target;
        if (*from == ctx->target) {
            if (ctx->drag.paused) {
                endDragHold();
                CGPoint here;
                if (ctx->held[0] && cursorPosition(&here))
                    placeWithoutDelta(event, here);
            }
            disarmDrag(ctx);
        }
        return NO;
    }
    if (type != kCGEventLeftMouseDragged || (*from && *from != ctx->target) || c.invalid)
        return NO;
    if (!*from && (!nativeDragEvent(event) ||
                   CGEventGetIntegerValueField(event, kCGMouseEventSubtype) != ctx->drag.subtype))
        return NO;
    BOOL live = c.count >= 3 && time - c.frameTime < .125;
    // A final drag can land as fingers lift in succession. It cannot authorize
    // a new down, and it must not prolong a rejected gesture.
    BOOL tail =
        !live && c.count < 3 && ctx->drag.paused && time >= ctx->drag.last && time - ctx->drag.last < .085;
    if (!live && !tail)
        return NO;
    if (!*from) {
        linkedDrags++;
        correlated++;
        *from = ctx->target;
    }
    if (live)
        ctx->drag.last = time;
    if (!ctx->motion)
        return NO;
    BOOL pause = tail || dragOutside(ctx, c);
    if (!pause)
        noteDragMembers(ctx, c);
    if (pause) {
        if (!ctx->drag.paused)
            dragPaused++;
        ctx->drag.paused = YES;
        if (c.epoch)
            ctx->drag.epoch = c.epoch;
        suppressed++;
        matched++;
        blockedMove++;
        recordMove(ctx, ctx->drag.epoch ?: UINT64_MAX, CGEventGetLocation(event), time, YES, NO);
        *result = NULL;
        return YES;
    }
    if (!ctx->drag.paused)
        return NO;
    // All fingers are now inside. Forward the withheld press once at the
    // stationary pointer, using this real gesture's next drag packet. Subsequent
    // crossings pause/resume the same press and the OS's real up ends it.
    endDragHold();
    CGPoint here;
    if (!cursorPosition(&here)) {
        *result = NULL;
        return YES;
    }
    if (!ctx->drag.everInside) {
        CGEventSetType(event, kCGEventLeftMouseDown);
        CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, kCGMouseButtonLeft);
        CGEventSetIntegerValueField(event, kCGMouseEventClickState, 1);
        CGEventSetIntegerValueField(event, kCGMouseEventNumber, ctx->drag.number);
        ctx->held[0] = YES;
        ctx->dropped[0] = NO;
        ctx->drag.everInside = YES;
        dragStarted++;
    } else
        dragResumed++;
    placeWithoutDelta(event, here);
    ctx->drag.paused = NO;
    matched++;
    *result = event;
    return YES;
}
