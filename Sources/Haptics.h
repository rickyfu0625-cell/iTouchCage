// One confirmed change or push against a limit gets one tap. Use the Multitouch ID
// of the originating device only; this never writes macOS click preferences.
static BOOL pulseIsCurrent(LevelRequest r, double time) {
    if (!r.haptics || !r.owner || !r.id || r.id != liveStroke || time < r.changed || time - r.changed > .18)
        return NO;
    os_unfair_lock_lock(&lock);
    PadState *other = &pads[1 - kindOfPad(r.owner)];
    BOOL current = request.id == r.id && request.owner == r.owner && r.owner->gesture.phase == Adjusting &&
                   r.owner->contacts.count && r.owner->contacts.adjusting == r.action &&
                   !(other->contacts.count && other->lastMovement > r.changed);
    os_unfair_lock_unlock(&lock);
    return current;
}
static BOOL shouldPulse(LevelRequest r, LevelStatus state, BOOL changed, double time) {
    // The device capability is owned by the main loop.
    BOOL tactile = (changed && state == LevelOK) || isLevelLimit(state);
    return tactile && r.owner && r.owner->canPulse && pulseIsCurrent(r, time);
}
static void systemPulse(void) {
    [NSHapticFeedbackManager.defaultPerformer performFeedbackPattern:NSHapticFeedbackPatternGeneric
                                                     performanceTime:NSHapticFeedbackPerformanceTimeNow];
}
static void (*performPulse)(void) = systemPulse;
static dispatch_queue_t pulseQueue;

static BOOL hasActuatorAPI(HapticAPI api) { return api.create && api.open && api.actuate && api.close; }
static BOOL canActuate(LevelRequest r, uint64_t deviceID) {
    return deviceID && r.owner && r.owner->actuatorID == deviceID && pulseIsCurrent(r, now());
}
static BOOL strongTap(HapticAPI api, LevelRequest r, uint64_t deviceID) {
    if (!hasActuatorAPI(api) || !canActuate(r, deviceID))
        return NO;
    // Reopen per step. Some controllers accept a second command on the
    // same open connection without delivering the second tap.
    CFTypeRef handle = api.create(deviceID);
    if (!handle)
        return NO;
    BOOL delivered = NO;
    if (api.open(handle, 0) == kIOReturnSuccess) {
        // Waveform 6 is a single firm tap. There is no calibrated amplitude
        // multiplier. Never stack two feedback patterns to emulate intensity.
        const SInt32 firmTap = 6;
        if (canActuate(r, deviceID))
            delivered = api.actuate(handle, firmTap, 0, 0.f, 0.f) == kIOReturnSuccess;
        api.close(handle);
    }
    CFRelease(handle);
    return delivered;
}
static void deliverPulse(LevelRequest r) {
    // Dispatch only after shouldPulse() has confirmed a live gesture.
    uint64_t deviceID = r.owner->actuatorID;
    HapticAPI api = actuator;
    if (!deviceID || !hasActuatorAPI(api)) {
        performPulse();
        return;
    }
    if (!pulseQueue) {
        dispatch_queue_attr_t priority =
            dispatch_queue_attr_make_with_qos_class(DISPATCH_QUEUE_SERIAL, QOS_CLASS_USER_INTERACTIVE, 0);
        pulseQueue = dispatch_queue_create("org.itouchcage.haptics", priority);
    }
    dispatch_async(pulseQueue, ^{
        @autoreleasepool {
            // Opening an actuator must not block the tap or the level worker.
            if (!strongTap(api, r, deviceID)) {
                dispatch_async(dispatch_get_main_queue(), ^{
                    if (filtering && canActuate(r, deviceID))
                        performPulse();
                });
            }
        }
    });
}
