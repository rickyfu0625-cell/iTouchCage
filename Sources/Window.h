- (void)dismissEditor:(id)sender {
    if (editor.shown)
        [editor performClose:sender];
    if (editingSide >= 0 && editingSide < SideCount) {
        captions[editingSide].expanded = NO;
        captions[editingSide].needsDisplay = YES;
    }
    editingSide = -1;
}
- (void)popoverDidClose:(NSNotification *)note {
    if (note.object == editor && !editor.shown)
        [self dismissEditor:nil];
}
- (void)editCaption:(NSButton *)sender {
    int side = (int)sender.tag;
    BOOL close = editor.shown && editingSide == side;
    [self dismissEditor:sender];
    if (close || side < 0 || side >= SideCount)
        return;
    editingSide = side;
    [self refreshEditor];
    captions[side].expanded = YES;
    captions[side].needsDisplay = YES;
    NSRectEdge direction[] = {NSRectEdgeMaxX, NSRectEdgeMinX, NSRectEdgeMaxY, NSRectEdgeMinY};
    [editor showRelativeToRect:sender.bounds ofView:sender preferredEdge:direction[side]];
}
- (void)makeEditor {
    __weak App *owner = self;
    editor = [NSPopover new];
    editor.behavior = NSPopoverBehaviorTransient;
    editor.animates = NO;
    editor.delegate = self;
    NSViewController *body = [NSViewController new];
    NSView *surface = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 280, 202)];
    body.view = surface;
    editor.contentViewController = body;
    editorHeading = [NSTextField labelWithString:@""];
    editorHeading.font = [NSFont systemFontOfSize:15 weight:NSFontWeightSemibold];
    [surface addSubview:editorHeading];
    closeEditor = [NSButton buttonWithImage:symbolImage(@"xmark", 12, NSColor.secondaryLabelColor)
                                     target:self
                                     action:@selector(dismissEditor:)];
    closeEditor.bordered = NO;
    [closeEditor setAccessibilityLabel:@"收起设置"];
    [surface addSubview:closeEditor];
    functions = [[ChoiceBar alloc] initWithFrame:NSMakeRect(18, 113, 244, 36)
                                          titles:@[ @"仅防误触", @"亮度", @"音量" ]
                                          widths:@[ @92, @71, @71 ]];
    functions.picked = ^(NSInteger action) {
        App *app = owner;
        if (app)
            [app setEdge:app->editingSide action:(EdgeAction)action kind:app->selected];
    };
    [surface addSubview:functions];
    NSTextField *label = [NSTextField labelWithString:@"边缘宽度"];
    label.font = [NSFont systemFontOfSize:13 weight:NSFontWeightMedium];
    label.frame = NSMakeRect(19, 76, 145, 21);
    [surface addSubview:label];
    widthValue = [NSTextField labelWithString:@""];
    widthValue.frame = NSMakeRect(174, 76, 86, 21);
    widthValue.alignment = NSTextAlignmentRight;
    widthValue.font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
    [surface addSubview:widthValue];
    widthSlider = [[NSSlider alloc] initWithFrame:NSMakeRect(17, 43, 246, 27)];
    widthSlider.cell = [WidthCell new];
    widthSlider.minValue = 0;
    widthSlider.maxValue = 40;
    widthSlider.continuous = YES;
    widthSlider.target = self;
    widthSlider.action = @selector(editWidth:);
    [surface addSubview:widthSlider];
    editorDetail = [NSTextField labelWithString:@""];
    editorDetail.frame = NSMakeRect(19, 13, 244, 22);
    editorDetail.font = [NSFont systemFontOfSize:12];
    editorDetail.textColor = NSColor.secondaryLabelColor;
    [surface addSubview:editorDetail];
}
- (void)buildSettingsWithDefaults:(NSUserDefaults *)defaults {
    __weak App *owner = self;
    NSMenu *menu = [NSMenu new], *sub = [NSMenu new];
    NSMenuItem *item = [NSMenuItem new];
    [menu addItem:item];
    item.submenu = sub;
    [sub addItemWithTitle:@"退出 iTouchCage" action:@selector(terminate:) keyEquivalent:@"q"];
    NSApp.mainMenu = menu;
    win = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 736, 544)
                  styleMask:NSWindowStyleMaskTitled | NSWindowStyleMaskClosable |
                            NSWindowStyleMaskMiniaturizable | NSWindowStyleMaskFullSizeContentView
                    backing:NSBackingStoreBuffered
                      defer:NO];
    NSString *version = [NSBundle.mainBundle objectForInfoDictionaryKey:@"CFBundleShortVersionString"];
    win.title = version.length ? [NSString stringWithFormat:@"iTouchCage  ·  %@", version] : @"iTouchCage";
    win.titlebarAppearsTransparent = YES;
    win.titleVisibility = NSWindowTitleHidden;
    win.movableByWindowBackground = YES;
    win.delegate = self;
    win.releasedWhenClosed = NO;
    win.contentView = [[SettingsSurface alloc] initWithFrame:win.contentView.bounds];
    prefs = defaults;
    [prefs registerDefaults:@{@"Enabled" : @YES}];
    wanted = [prefs boolForKey:@"Enabled"];
    selected = [prefs integerForKey:@"EditingPad"] == BuiltInPad ? BuiltInPad : ExternalPad;
    editingSide = -1;
    for (int k = 0; k < PadCount; k++) {
        configs[k] = readOptions(prefs, k);
        applyPadOptions(&pads[k], configs[k], NO);
    }
    [self makeEditor];
    NSImage *art = [NSImage imageNamed:@"iTouchCage"];
    if (!art && [NSBundle.mainBundle.bundleIdentifier isEqual:@"org.itouchcage.app"])
        art = NSApp.applicationIconImage;
    if (!art)
        art = [[NSImage alloc] initWithContentsOfFile:@"Resources/AppIcon.png"];
    NSImageView *logo = [[NSImageView alloc] initWithFrame:NSMakeRect(20, 466, 43, 43)];
    logo.image = art;
    logo.imageScaling = NSImageScaleProportionallyUpOrDown;
    [logo setAccessibilityLabel:@"iTouchCage"];
    [win.contentView addSubview:logo];
    [self label:@"iTouchCage" rect:NSMakeRect(69, 470, 153, 30) size:20 bold:YES];
    deviceBar = [[ChoiceBar alloc] initWithFrame:NSMakeRect(278, 470, 180, 36)
                                          titles:@[ @"内置", @"外接" ]
                                          widths:@[ @86, @86 ]];
    deviceBar.buttons[0].glyph = @"laptopcomputer";
    deviceBar.buttons[1].glyph = @"trackpad";
    deviceBar.buttons[0].toolTip = @"编辑内置触控板，外接设置保持不变";
    deviceBar.buttons[1].toolTip = @"编辑外接妙控板，内置设置保持不变";
    deviceBar.picked = ^(NSInteger i) {
        [owner selectPad:i ? ExternalPad : BuiltInPad];
    };
    [win.contentView addSubview:deviceBar];
    deviceLabel = [self label:@"" rect:NSMakeRect(537, 475, 80, 22) size:13 bold:YES];
    deviceLabel.alignment = NSTextAlignmentRight;
    padSwitch = [[GestureSwitch alloc] initWithFrame:NSMakeRect(623, 474, 44, 27)];
    [padSwitch setButtonType:NSButtonTypeSwitch];
    [padSwitch setAccessibilitySubrole:NSAccessibilitySwitchSubrole];
    padSwitch.title = @"启用过滤";
    padSwitch.toolTip = @"仅控制当前设备的过滤。关闭后恢复系统原生操作";
    padSwitch.bordered = NO;
    padSwitch.target = self;
    padSwitch.action = @selector(togglePad:);
    [win.contentView addSubview:padSwitch];
    more = [NSButton buttonWithImage:symbolImage(@"ellipsis", 18, nil)
                              target:self
                              action:@selector(showOptions:)];
    more.frame = NSMakeRect(676, 472, 36, 32);
    more.bordered = NO;
    more.toolTip = @"常用组合、触感反馈和更多设置";
    [more setAccessibilityLabel:@"更多设置"];
    [win.contentView addSubview:more];
    for (int i = 0; i < 2; i++) {
        NSBox *rule =
            [[NSBox alloc] initWithFrame:i ? NSMakeRect(25, 78, 686, 1) : NSMakeRect(0, 451, 736, 1)];
        rule.boxType = NSBoxSeparator;
        [win.contentView addSubview:rule];
    }
    map = [[MapView alloc] initWithFrame:NSMakeRect(145, 127, 446, 278)];
    map.editEdge = ^(EdgeSide edge) {
        App *app = owner;
        if (app)
            [app editCaption:app->captions[edge]];
    };
    [win.contentView addSubview:map];
    for (int i = 0; i < SideCount; i++) {
        NSRect r = i < 2 ? NSMakeRect(i ? 592 : 16, 231, 128, 70)
                         : NSMakeRect(251, i == TopSide ? 399 : 90, 234, 40);
        EdgeCaption *c = [[EdgeCaption alloc] initWithFrame:r];
        c.tag = i;
        c.title = sideName(i);
        c.bordered = NO;
        c.target = self;
        c.action = @selector(editCaption:);
        c.toolTip = [NSString stringWithFormat:@"设置%@的宽度和功能", sideName(i)];
        captions[i] = c;
        [win.contentView addSubview:c];
    }
    [self label:@"沿边调节" rect:NSMakeRect(26, 38, 160, 23) size:14 bold:YES];
    instructions = [self label:@"" rect:NSMakeRect(26, 14, 426, 20) size:12 bold:NO];
    modeBar = [[ChoiceBar alloc] initWithFrame:NSMakeRect(479, 21, 232, 36)
                                        titles:@[ @"仅防误触", @"单指", @"双指" ]
                                        widths:@[ @88, @66, @68 ]];
    modeBar.picked = ^(NSInteger i) {
        App *app = owner;
        if (app)
            [app setMode:i kind:app->selected];
    };
    [win.contentView addSubview:modeBar];
    grant = [NSButton buttonWithTitle:@"打开授权设置…" target:self action:@selector(permission:)];
    grant.frame = NSMakeRect(362, 205, 151, 34);
    [win.contentView addSubview:grant];
    locate = [NSButton buttonWithTitle:@"在访达中显示" target:self action:@selector(reveal:)];
    locate.frame = NSMakeRect(223, 205, 136, 34);
    [win.contentView addSubview:locate];
    run = [NSButton buttonWithTitle:@"恢复全部" target:self action:@selector(toggle:)];
    run.frame = NSMakeRect(313, 205, 110, 34);
    [win.contentView addSubview:run];
    grant.hidden = locate.hidden = run.hidden = YES;
    [self refreshChoices];
}
// The event tap and device callbacks are independent of the settings preview.
// Keep just a low-frequency watchdog when the window is hidden or covered.
- (void)setPreviewRunning:(BOOL)show {
    if (!show) {
        [previewTimer invalidate];
        previewTimer = nil;
    } else if (!previewTimer && healthTimer) {
        lastDrawnFrame = -1;
        previewTimer = [NSTimer timerWithTimeInterval:1. / 20
                                               target:self
                                             selector:@selector(refreshPreview:)
                                             userInfo:nil
                                              repeats:YES];
        previewTimer.tolerance = .005;
        [NSRunLoop.mainRunLoop addTimer:previewTimer forMode:NSRunLoopCommonModes];
    }
}
- (void)updatePreviewTimer {
    [self setPreviewRunning:win.visible && !win.miniaturized && !map.notice &&
                            (win.occlusionState & NSWindowOcclusionStateVisible)];
}
- (void)windowDidChangeOcclusionState:(NSNotification *)note {
    [self updatePreviewTimer];
}
- (void)windowDidDeminiaturize:(NSNotification *)note {
    [self updatePreviewTimer];
}
- (void)windowDidMiniaturize:(NSNotification *)note {
    [self setPreviewRunning:NO];
}
- (void)windowWillClose:(NSNotification *)note {
    [self dismissEditor:nil];
    [self setPreviewRunning:NO];
}
- (void)stopTimers {
    [self setPreviewRunning:NO];
    [healthTimer invalidate];
    healthTimer = nil;
}
- (void)startTimers {
    if (healthTimer || asleep || sessionInactive)
        return;
    healthTimer = [NSTimer timerWithTimeInterval:1
                                          target:self
                                        selector:@selector(refresh:)
                                        userInfo:nil
                                         repeats:YES];
    healthTimer.tolerance = .1;
    [NSRunLoop.mainRunLoop addTimer:healthTimer forMode:NSRunLoopCommonModes];
    [self updatePreviewTimer];
}
- (void)workspaceStateChanged:(NSNotification *)note {
    BOOL paused = asleep || sessionInactive;
    if ([note.name isEqual:NSWorkspaceWillSleepNotification])
        asleep = YES;
    else if ([note.name isEqual:NSWorkspaceDidWakeNotification])
        asleep = NO;
    else if ([note.name isEqual:NSWorkspaceSessionDidResignActiveNotification])
        sessionInactive = YES;
    else if ([note.name isEqual:NSWorkspaceSessionDidBecomeActiveNotification])
        sessionInactive = NO;
    // A wake during fast user switching must not restart another user's filter.
    if (paused == (asleep || sessionInactive))
        return;
    if (asleep || sessionInactive) {
        [self stopTimers];
        [self disconnect];
        [levelPanel orderOut:nil];
    } else {
        [self connect:nil];
        [self startTimers];
    }
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    __weak App *owner = self;
    levelFeedback = ^(LevelRequest r, LevelStatus state, double value, BOOL native, BOOL changed) {
        [owner feedback:r status:state value:value native:native changed:changed];
    };
    retryFilter = ^{
        if (failed)
            [owner refresh:nil];
    };
    [self buildSettingsWithDefaults:NSUserDefaults.standardUserDefaults];
    [self makeTray];
    [self syncLogin];
    loaded = loadAPIs();
    started = YES;
    [self connect:nil];
    if (!pads[selected].device && pads[1 - selected].device) {
        selected = 1 - selected;
        [self refreshChoices];
        [self render];
    }
    [win center];
    NSNotificationCenter *workspace = NSWorkspace.sharedWorkspace.notificationCenter;
    for (NSNotificationName name in @[
             NSWorkspaceWillSleepNotification, NSWorkspaceDidWakeNotification,
             NSWorkspaceSessionDidResignActiveNotification, NSWorkspaceSessionDidBecomeActiveNotification
         ])
        [workspace addObserver:self selector:@selector(workspaceStateChanged:) name:name object:nil];
    [self startTimers];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show"] || !grant.hidden || !loaded ||
        SMAppService.mainAppService.status != SMAppServiceStatusEnabled)
        [self show:nil];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a {
    return NO;
}
- (void)applicationWillTerminate:(NSNotification *)n {
    [NSWorkspace.sharedWorkspace.notificationCenter removeObserver:self];
    [self stopTimers];
    retryFilter = nil;
    levelFeedback = nil;
    [self disconnect];
    [NSStatusBar.systemStatusBar removeStatusItem:tray];
}
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        [NSApplication sharedApplication];
        __attribute__((objc_precise_lifetime)) App *a = [App new];
        NSApp.delegate = a;
        [NSApp setActivationPolicy:NSApplicationActivationPolicyAccessory];
        [NSApp run];
        (void)a;
        return 0;
    }
}
