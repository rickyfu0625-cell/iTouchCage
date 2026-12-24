// The two devices may disappear or reconnect independently. Retain the array
// owning each live reference until its callback is removed and the device stops.
static void detachPad(PadState *ctx) {
    void *device = ctx->device;
    if (!device)
        return;
    os_unfair_lock_lock(&lock);
    ctx->device = NULL;
    ctx->actuatorID = 0;
    ctx->canPulse = NO;
    ctx->lastMovement = 0;
    ctx->contacts = (Contacts){0};
    configureLevelsLocked(ctx, (EdgeLayout){0}, YES);
    os_unfair_lock_unlock(&lock);
    resetRouting(ctx);
    ctx->target = 0;
    unregFrame(device, frame);
    stopDevice(device, 0);
    CFRelease(ctx->devices);
    ctx->devices = NULL;
}
static BOOL devicePresent(const PadState *ctx) {
    if (!ctx->target)
        return NO;
    io_service_t s = IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(ctx->target));
    if (!s)
        return NO;
    IOObjectRelease(s);
    return YES;
}
static void discoverPads(void) {
    CFArrayRef inventory = listDevices();
    if (!inventory)
        return;
    for (CFIndex i = 0; i < CFArrayGetCount(inventory); i++) {
        void *device = (void *)CFArrayGetValueAtIndex(inventory, i);
        if (!device)
            continue;
        PadKind k = internal(device) ? BuiltInPad : ExternalPad;
        PadState *ctx = &pads[k];
        if (ctx->device)
            continue;
        io_service_t s = service(device);
        uint64_t entry = 0;
        if (!isTrackpad(s, k) || IORegistryEntryGetRegistryEntryID(s, &entry) != KERN_SUCCESS || !entry ||
            entry == pads[1 - k].target)
            continue;
        ctx->devices = CFRetain(inventory);
        ctx->target = entry;
        ctx->canPulse = ![deviceProperty(s, CFSTR("ActuationSupported")) isEqual:@NO];
        id actuatorID = deviceProperty(s, CFSTR("Multitouch ID"));
        ctx->actuatorID = ctx->canPulse && [actuatorID isKindOfClass:NSNumber.class]
                              ? [actuatorID unsignedLongLongValue]
                              : 0;
        ctx->device = device;
        regFrame(device, frame);
        startDevice(device, 0);
    }
    CFRelease(inventory);
}
static void applyPadOptions(PadState *ctx, PadOptions options, BOOL running) {
    Margins m = marginsFromControls(options.width[0] / 100., options.width[1] / 100., options.width[2] / 100.,
                                    options.width[3] / 100.);
    BOOL activated = options.enabled && (m.left || m.right || m.top || m.bottom);
    BOOL modeChanged = ctx->enabled != activated || ctx->motion != options.motion;
    if (modeChanged)
        resetRouting(ctx);
    ctx->enabled = activated;
    ctx->motion = options.motion;
    EdgeLayout layout = options.layout;
    layout.enabled &= running && ctx->device && activated && options.motion;
    os_unfair_lock_lock(&lock);
    BOOL resized = m.left != ctx->margin.left || m.right != ctx->margin.right || m.top != ctx->margin.top ||
                   m.bottom != ctx->margin.bottom;
    if (resized || modeChanged) {
        ctx->margin = m;
        Contacts *c = &ctx->contacts;
        c->edge = c->edgeMask = 0;
        c->clickUntil = c->until = c->centerTapThrough = c->movingUntil = 0;
        c->tapCandidate = c->solo = NO;
        for (int i = 0; i < c->count; i++) {
            if (inBand(c->p[i], m)) {
                c->edge++;
                c->edgeMask |= 1u << i;
            }
        }
        c->edgeTriple = c->count >= 3 && interior(*c) < 3;
    }
    configureLevelsLocked(ctx, layout, resized || modeChanged);
    os_unfair_lock_unlock(&lock);
}
