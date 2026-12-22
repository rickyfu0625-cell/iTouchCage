// On Magic Trackpad a three-finger down/up can carry a device ID. macOS
// strips that ID from the intervening drag events but preserves HID source,
// pointing subtype and button. Only associate them with a verified down.
typedef struct {
    BOOL active, paused, everInside;
    int64_t subtype, number;
    double last;
    uint64_t epoch;
    int members[3], memberCount;
} DragLink;
static DragLink edgeDrag;
static int64_t linkedDrags, dragStarted, dragPaused, dragResumed;
static void disarmDrag(void) { edgeDrag = (DragLink){0}; }
static void noteDragMembers(Contacts c) {
    if (edgeDrag.memberCount || interior(c) != 3)
        return;
    for (int i = 0; i < c.count; i++)
        if (!atEdge(&c, i))
            edgeDrag.members[edgeDrag.memberCount++] = c.ids[i];
}
static BOOL dragOutside(Contacts c) {
    if (c.count < 3)
        return NO;
    if (interior(c) < 3)
        return YES;
    // If another finger joins while one of the original three crosses a
    // boundary, the fourth contact cannot stand in for that moving finger.
    if (c.edge)
        for (int j = 0; j < edgeDrag.memberCount; j++) {
            int i = contactIndex(&c, edgeDrag.members[j]);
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
static BOOL routeThree(CGEventType type, CGEventRef event, uint64_t *from, double time, Contacts c,
                       BOOL block, CGEventRef *result) {
    if (type == kCGEventLeftMouseDown) {
        disarmDrag();
        if (*from && *from == target && c.count >= 3 && !c.invalid && nativeDragEvent(event) &&
            CGEventGetIntegerValueField(event, kCGMouseEventSubtype) == 3) {
            edgeDrag =
                (DragLink){YES,  block,  !block, 3, CGEventGetIntegerValueField(event, kCGMouseEventNumber),
                           time, c.epoch};
            if (!block)
                noteDragMembers(c);
        }
        return NO;
    }
    if (!edgeDrag.active)
        return NO;
    if (type == kCGEventLeftMouseUp) {
        if (!*from && nativeDragEvent(event) &&
            CGEventGetIntegerValueField(event, kCGMouseEventSubtype) == edgeDrag.subtype &&
            time >= edgeDrag.last && time - edgeDrag.last < 1.5)
            *from = target;
        if (*from == target) {
            if (edgeDrag.paused) {
                endDragHold();
                CGPoint here;
                if (held[0] && cursorPosition(&here))
                    placeWithoutDelta(event, here);
            }
            disarmDrag();
        }
        return NO;
    }
    if (type != kCGEventLeftMouseDragged || (*from && *from != target) || c.invalid)
        return NO;
    if (!*from && (!nativeDragEvent(event) ||
                   CGEventGetIntegerValueField(event, kCGMouseEventSubtype) != edgeDrag.subtype))
        return NO;
    BOOL live = c.count >= 3 && time - c.frameTime < .125;
    // A final drag can land as fingers lift in succession. It cannot authorize
    // a new down, and it must not prolong a rejected gesture.
    BOOL tail =
        !live && c.count < 3 && edgeDrag.paused && time >= edgeDrag.last && time - edgeDrag.last < .085;
    if (!live && !tail)
        return NO;
    if (!*from) {
        linkedDrags++;
        correlated++;
        *from = target;
    }
    if (live)
        edgeDrag.last = time;
    if (!includeMotion)
        return NO;
    BOOL pause = tail || dragOutside(c);
    if (!pause)
        noteDragMembers(c);
    if (pause) {
        if (!edgeDrag.paused)
            dragPaused++;
        edgeDrag.paused = YES;
        if (c.epoch)
            edgeDrag.epoch = c.epoch;
        suppressed++;
        matched++;
        blockedMove++;
        recordMove(edgeDrag.epoch ?: UINT64_MAX, CGEventGetLocation(event), time, YES);
        *result = NULL;
        return YES;
    }
    if (!edgeDrag.paused)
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
    if (!edgeDrag.everInside) {
        CGEventSetType(event, kCGEventLeftMouseDown);
        CGEventSetIntegerValueField(event, kCGMouseEventButtonNumber, kCGMouseButtonLeft);
        CGEventSetIntegerValueField(event, kCGMouseEventClickState, 1);
        CGEventSetIntegerValueField(event, kCGMouseEventNumber, edgeDrag.number);
        held[0] = YES;
        dropped[0] = NO;
        edgeDrag.everInside = YES;
        dragStarted++;
    } else
        dragResumed++;
    placeWithoutDelta(event, here);
    edgeDrag.paused = NO;
    matched++;
    *result = event;
    return YES;
}
