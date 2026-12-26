// Permit a continuation only after the OS has identified this exact single-edge
// stroke. Never infer clicks, drags, wheel events, or an initial movement.
typedef struct {
    uint64_t epoch;
    double last;
    BOOL active;
} MotionSource;
static MotionSource motionSource;
static BOOL confirmedContinuation(uint64_t id, uint64_t selected, BOOL pointer, BOOL systemEvent,
                                  BOOL freshOneFinger, uint64_t epoch, double now) {
    if (!selected || !pointer || !epoch || (id && id != selected) || (!id && !systemEvent)) {
        motionSource = (MotionSource){0};
        return NO;
    }
    if (id == selected) {
        motionSource = (MotionSource){epoch, now, YES};
        return NO;
    }
    if (!motionSource.active || epoch != motionSource.epoch || !freshOneFinger ||
        now - motionSource.last > .065 || now < motionSource.last) {
        motionSource = (MotionSource){0};
        return NO;
    }
    motionSource.last = now;
    return YES;
}
