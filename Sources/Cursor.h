// Only accessed on the main run loop, except nextEpoch under the contact lock.
typedef struct {
    uint64_t epoch;
    CGPoint visible, proposed;
    double last;
    BOOL pending, three;
} EdgePin;
static EdgePin pin;
static uint64_t nextEpoch;
static int64_t restored, restoreError, correlated;
static BOOL cursorPosition(CGPoint *out) {
    CGEventRef e = CGEventCreate(NULL);
    if (!e)
        return NO;
    *out = CGEventGetLocation(e);
    CFRelease(e);
    return isfinite(out->x) && isfinite(out->y);
}
static double gap(CGPoint a, CGPoint b) { return hypot(a.x - b.x, a.y - b.y); }
static void clearPin(void) { pin = (EdgePin){0}; }
static void finishEdge(uint64_t epoch);
