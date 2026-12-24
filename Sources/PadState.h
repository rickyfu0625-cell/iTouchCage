typedef struct {
    BOOL active, paused, everInside;
    int64_t subtype, number;
    double last;
    uint64_t epoch;
    int members[3], memberCount;
} DragLink;
typedef struct {
    BOOL valid, allowed, everDelivered, momentum, ended;
    double last;
    int edge;
    double lastPair;
} WheelSequence;

// The two slots have stable addresses for the whole process. Touch callbacks
// never consult the selected settings tab, and never share finger IDs.
typedef struct {
    // Discovery and event routing on the main run loop.
    CFArrayRef devices;
    _Atomic(void *) device;
    // A runtime-only Multitouch ID, separate from the HID event sender.
    _Atomic(uint64_t) actuatorID;
    uint64_t target;
    BOOL enabled, motion, canPulse;
    BOOL dropped[2], held[2];
    DragLink drag;
    WheelSequence wheel;
    // The following fields are shared with the touch callback under lock.
    double lastMovement;
    Contacts contacts;
    Margins margin;
    EdgeGesture gesture;
    EdgeLayout layout;
} PadState;
static PadState pads[PadCount];
static PadKind kindOfPad(const PadState *ctx) { return ctx == &pads[BuiltInPad] ? BuiltInPad : ExternalPad; }
static Contacts readContacts(PadState *ctx) {
    os_unfair_lock_lock(&lock);
    Contacts c = ctx->contacts;
    os_unfair_lock_unlock(&lock);
    return c;
}
// Single physical pointer. A new device must never inherit a stale position.
static PadState *cursorOwner;
static PadState *lastMotionPad;
static void forgetCursor(void);
static BOOL filtering, failed, includeMotion;
