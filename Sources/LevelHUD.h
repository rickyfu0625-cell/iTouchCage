// Older macOS versions expose a display-only system HUD. Don't post
// synthetic keys to get it during a one-finger pointer hold. On newer
// systems the legacy selector can exist but do nothing.
@protocol ITCLevelIndicator <NSObject>
+ (id<ITCLevelIndicator>)sharedManager;
- (void)showImage:(NSInteger)image
       onDisplayID:(CGDirectDisplayID)display
          priority:(uint32_t)priority
     msecUntilFade:(uint32_t)ms
    filledChiclets:(uint32_t)amount
     totalChiclets:(uint32_t)total
            locked:(bool)locked;
@end
static BOOL showSystemIndicator(id<ITCLevelIndicator> manager, CGDirectDisplayID display, EdgeAction action,
                                double level) {
    if (!display || !unitLevel(level) || (action != AdjustBrightness && action != AdjustVolume) ||
        ![manager respondsToSelector:@selector
                  (showImage:onDisplayID:priority:msecUntilFade:filledChiclets:totalChiclets:locked:)])
        return NO;
    NSInteger image = action == AdjustBrightness ? 1 : (level > 0 ? 3 : 4);
    [manager showImage:image
           onDisplayID:display
              priority:0x1f4
         msecUntilFade:800
        filledChiclets:(uint32_t)lround(level * 64)
         totalChiclets:64
                locked:false];
    return YES;
}
static BOOL requestDirectIndicator(EdgeAction action, double level) {
    if (NSProcessInfo.processInfo.operatingSystemVersion.majorVersion >= 26)
        return NO;
    static Class<ITCLevelIndicator> manager;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        if (dlopen("/System/Library/PrivateFrameworks/OSD.framework/OSD", RTLD_LAZY))
            manager = (Class<ITCLevelIndicator>)NSClassFromString(@"OSDManager");
    });
    if (![manager respondsToSelector:@selector(sharedManager)])
        return NO;
    return showSystemIndicator([manager sharedManager], CGMainDisplayID(), action, level);
}
static BOOL (*directIndicator)(EdgeAction, double) = requestDirectIndicator;

// For direct controls (e.g. DDC), quiet unmute, limits and errors. Successful
// media-key steps rely on the system indicator and never show a second panel.
static NSString *levelMessage(EdgeAction action, LevelStatus status) {
    switch (status) {
    case LevelOK:
        return nil;
    case LevelMinimum:
        return action == AdjustBrightness ? @"亮度已到下限" : @"音量已到下限";
    case LevelMaximum:
        return action == AdjustBrightness ? @"亮度已到上限" : @"音量已到上限";
    case StrokeLimit:
        return @"抬手再滑可继续调节";
    case OutputMuted:
        return @"仍处于静音，请重新滑动调高音量";
    case OutputChanged:
        return @"输出设备已切换，请重新滑动";
    case LevelChanged:
        return action == AdjustBrightness ? @"亮度已变化，请重新滑动" : @"音量已变化，请重新滑动";
    case NotSupported:
        return action == AdjustBrightness ? @"当前主屏不支持亮度调节" : @"当前设备不支持音量调节";
    case LevelFailed:
        return action == AdjustBrightness ? @"亮度调节失败，请检查显示器" : @"音量调节失败，请检查输出设备";
    }
    return @"暂时无法调节";
}
@interface LevelReadout : NSView
@property EdgeAction action;
@property double value;
@property BOOL atLimit;
@property (copy) NSString *message;
@end
@implementation LevelReadout
- (void)drawRect:(NSRect)rect {
    NSRect r = NSInsetRect(self.bounds, 1, 1);
    NSBezierPath *panel = rounded(r, NSHeight(r) / 2);
    [tone(0x27292e, 0xf7f8fb) setFill];
    [panel fill];
    strokePath(panel, tone(0x494a4e, 0xdcdde2), .8);
    NSColor *ink = NSColor.labelColor;
    NSString *symbol = self.action == AdjustVolume && self.value == 0 && (!self.message || self.atLimit)
                           ? @"speaker.slash.fill"
                           : actionSymbol(self.action);
    drawSymbol(symbol, NSMakePoint(23, NSMidY(r)), 15, ink);
    if (self.message) {
        drawType(self.message, 44, NSMidY(r), 12, NSFontWeightMedium, ink);
        return;
    }
    NSRect track = NSMakeRect(44, NSMidY(r) - 2.5, NSWidth(r) - 103, 5);
    [[ink colorWithAlphaComponent:.17] setFill];
    [rounded(track, 2.5) fill];
    if (self.value > 0) {
        track.size.width = fmax(4, self.value * NSWidth(track));
        [ink setFill];
        [rounded(track, 2.5) fill];
    }
    NSString *number = [NSString stringWithFormat:@"%.0f%%", self.value * 100];
    drawType(number, NSMaxX(r) - 13 - textWidth(number, 12, NSFontWeightSemibold), NSMidY(r), 12,
             NSFontWeightSemibold, ink);
}
@end

@interface LevelHUD : NSPanel
@property NSUInteger generation;
- (void)present:(EdgeAction)action status:(LevelStatus)status value:(double)value;
@end
@implementation LevelHUD
- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, 218, 40)
                            styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel
                              backing:NSBackingStoreBuffered
                                defer:NO];
    if (self) {
        self.contentView = [[LevelReadout alloc] initWithFrame:self.contentView.bounds];
        self.opaque = NO;
        self.backgroundColor = NSColor.clearColor;
        self.level = NSStatusWindowLevel;
        self.ignoresMouseEvents = YES;
        self.hidesOnDeactivate = NO;
        self.hasShadow = YES;
        self.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces |
                                  NSWindowCollectionBehaviorFullScreenAuxiliary |
                                  NSWindowCollectionBehaviorIgnoresCycle;
        self.releasedWhenClosed = NO;
    }
    return self;
}
- (BOOL)canBecomeKeyWindow {
    return NO;
}
- (BOOL)canBecomeMainWindow {
    return NO;
}
- (void)present:(EdgeAction)action status:(LevelStatus)status value:(double)value {
    LevelReadout *v = (LevelReadout *)self.contentView;
    v.action = action;
    v.value = value;
    v.atLimit = isLevelLimit(status);
    v.message = levelMessage(action, status);
    v.needsDisplay = YES;
    [v setAccessibilityLabel:v.message
                                 ?: [NSString
                                        stringWithFormat:@"%@ %.0f%%", actionName(action), value * 100]];
    NSScreen *screen = NSScreen.screens.firstObject;
    if (!screen)
        return;
    NSRect r = screen.visibleFrame;
    CGFloat w = v.message ? ceil(textWidth(v.message, 12, NSFontWeightMedium)) + 64 : 218;
    [self setFrame:NSMakeRect(NSMaxX(r) - w - 16, NSMaxY(r) - 54, w, 40) display:YES];
    if (!self.visible)
        [self orderFrontRegardless];
    NSUInteger key = ++_generation;
    double duration = v.message && !v.atLimit ? 1.8 : .82;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(duration * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       if (self.generation == key)
                           [self orderOut:nil];
                   });
}
@end
