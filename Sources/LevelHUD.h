// Non-activating, click-through feedback also works with Settings closed.
static NSString *levelMessage(EdgeAction action, LevelStatus status) {
    switch (status) {
    case LevelOK:
        return nil;
    case OutputMuted:
        return @"已静音，请先取消静音";
    case OutputChanged:
        return @"输出设备已切换，请重新滑动";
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
@property (copy) NSString *message;
@end
@implementation LevelReadout
- (void)drawRect:(NSRect)rect {
    NSRect r = NSInsetRect(self.bounds, 1, 1);
    NSBezierPath *panel = rounded(r, NSHeight(r) / 2);
    [[rgb(0x191e26) colorWithAlphaComponent:.96] setFill];
    [panel fill];
    strokePath(panel, [NSColor.whiteColor colorWithAlphaComponent:.21], .9);
    NSColor *ink = self.action == AdjustBrightness ? rgb(0xffad39) : rgb(0x4ed7ff);
    drawSymbol((self.action == AdjustVolume && self.value == 0 && !self.message) ? @"speaker.fill"
                                                                                 : actionSymbol(self.action),
               NSMakePoint(27, NSMidY(r)), 16, ink);
    if (self.message) {
        drawType(self.message, 47, NSMidY(r), 13, NSFontWeightMedium, NSColor.whiteColor);
        return;
    }
    NSRect track = NSMakeRect(48, NSMidY(r) - 3, 147, 6);
    [rgb(0x4a515c) setFill];
    [rounded(track, 3) fill];
    if (self.value > 0) {
        track.size.width = fmax(4, self.value * NSWidth(track));
        [ink setFill];
        [rounded(track, 3) fill];
    }
    NSString *number = [NSString stringWithFormat:@"%.0f%%", self.value * 100];
    CGFloat width = [number sizeWithAttributes:@{
                        NSFontAttributeName : [NSFont systemFontOfSize:13 weight:NSFontWeightSemibold]
                    }]
                        .width;
    drawType(number, NSMaxX(r) - 17 - width, NSMidY(r), 13, NSFontWeightSemibold, NSColor.whiteColor);
}
@end

@interface LevelHUD : NSPanel
@property NSUInteger generation;
- (void)present:(EdgeAction)action status:(LevelStatus)status value:(double)value;
@end
@implementation LevelHUD
- (instancetype)init {
    self = [super initWithContentRect:NSMakeRect(0, 0, 258, 46)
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
    v.message = levelMessage(action, status);
    v.needsDisplay = YES;
    [v setAccessibilityLabel:v.message
                                 ?: [NSString
                                        stringWithFormat:@"%@ %.0f%%", actionName(action), value * 100]];
    if (!self.visible) {
        NSRect r = NSScreen.screens.firstObject.visibleFrame;
        [self setFrameOrigin:NSMakePoint(round(NSMidX(r) - NSWidth(self.frame) / 2), NSMinY(r) + 48)];
        [self orderFrontRegardless];
    }
    NSUInteger key = ++_generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)((v.message ? 1.8 : .82) * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       if (self.generation == key)
                           [self orderOut:nil];
                   });
}
@end
