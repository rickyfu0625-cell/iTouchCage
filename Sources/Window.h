- (void)showOptions:(NSButton *)sender {
    if (options.shown) {
        [options performClose:sender];
        return;
    }
    [self syncLogin];
    [self render];
    [options showRelativeToRect:sender.bounds ofView:sender preferredEdge:NSRectEdgeMinY];
}
- (void)makeOptions {
    options = [NSPopover new];
    options.behavior = NSPopoverBehaviorTransient;
    NSViewController *body = [NSViewController new];
    body.view = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 392, 215)];
    options.contentViewController = body;
    NSTextField *title = [NSTextField labelWithString:@"过滤设置"];
    title.frame = NSMakeRect(18, 171, 180, 25);
    title.font = [NSFont systemFontOfSize:16 weight:NSFontWeightSemibold];
    [body.view addSubview:title];
    NSButton *scan = [NSButton buttonWithTitle:@"重新识别" target:self action:@selector(connect:)];
    scan.frame = NSMakeRect(266, 167, 112, 32);
    scan.image = symbolImage(@"arrow.clockwise", 11, nil);
    scan.imagePosition = NSImageLeading;
    [body.view addSubview:scan];
    motion = [NSButton checkboxWithTitle:@"同时过滤边缘的光标移动和滚动"
                                  target:self
                                  action:@selector(motionChange:)];
    motion.frame = NSMakeRect(17, 130, 355, 26);
    motion.state = [prefs boolForKey:@"FilterMotion"];
    [body.view addSubview:motion];
    login = [NSButton checkboxWithTitle:@"登录时自动启动" target:self action:@selector(changeLogin:)];
    login.frame = NSMakeRect(17, 98, 350, 26);
    login.allowsMixedState = YES;
    [body.view addSubview:login];
    NSBox *line = [[NSBox alloc] initWithFrame:NSMakeRect(18, 86, 356, 1)];
    line.boxType = NSBoxSeparator;
    [body.view addSubview:line];
    details = [NSTextField wrappingLabelWithString:@""];
    details.frame = NSMakeRect(18, 39, 356, 36);
    details.font = [NSFont systemFontOfSize:12];
    details.textColor = NSColor.secondaryLabelColor;
    [body.view addSubview:details];
    NSTextField *tip = [NSTextField labelWithString:@"宽度为 0% 时该边正常响应。关闭窗口后仍会运行。"];
    tip.font = [NSFont systemFontOfSize:12];
    tip.textColor = NSColor.secondaryLabelColor;
    tip.frame = NSMakeRect(18, 12, 359, 22);
    [body.view addSubview:tip];
}
- (void)buildSettingsWithDefaults:(NSUserDefaults *)defaults {
    NSMenu *menu = [NSMenu new], *sub = [NSMenu new];
    NSMenuItem *item = [NSMenuItem new];
    [menu addItem:item];
    item.submenu = sub;
    [sub addItemWithTitle:@"退出 iTouchCage" action:@selector(terminate:) keyEquivalent:@"q"];
    NSApp.mainMenu = menu;
    win = [[NSWindow alloc]
        initWithContentRect:NSMakeRect(0, 0, 760, 510)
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
    [prefs registerDefaults:@{
        @"Margin0" : @15,
        @"Margin1" : @15,
        @"Enabled" : @YES,
        @"FilterMotion" : @YES,
        @"EdgeControls" : @YES,
        @"LeftAction" : @(AdjustBrightness),
        @"RightAction" : @(AdjustVolume)
    }];
    wanted = [prefs boolForKey:@"Enabled"];
    edgeLayout = readEdgeLayout(prefs);
    [self makeOptions];

    NSImage *art = [NSImage imageNamed:@"iTouchCage"];
    if (!art && [NSBundle.mainBundle.bundleIdentifier isEqual:@"org.itouchcage.app"])
        art = NSApp.applicationIconImage;
    if (!art)
        art = [[NSImage alloc] initWithContentsOfFile:@"Resources/AppIcon.png"];
    NSImageView *logo = [[NSImageView alloc] initWithFrame:NSMakeRect(22, 412, 72, 72)];
    logo.image = art;
    logo.imageScaling = NSImageScaleProportionallyUpOrDown;
    [logo setAccessibilityLabel:@"iTouchCage"];
    [win.contentView addSubview:logo];
    NSTextField *name = [self label:@"iTouchCage" rect:NSMakeRect(101, 444, 151, 34) size:23 bold:YES];
    name.font = [NSFont systemFontOfSize:23 weight:NSFontWeightBold];
    light = [[StatusLight alloc] initWithFrame:NSMakeRect(242, 452, 19, 19)];
    [win.contentView addSubview:light];
    status = [self label:@"" rect:NSMakeRect(265, 447, 284, 26) size:14 bold:YES];
    instructions = [self label:@"" rect:NSMakeRect(102, 416, 442, 22) size:12 bold:NO];

    presetButton = [[ActionPicker alloc] initWithFrame:NSMakeRect(562, 437, 130, 32) pullsDown:YES];
    presetButton.bordered = NO;
    [presetButton addItemWithTitle:@"常用组合"];
    [self addPresetsTo:presetButton.menu];
    [presetButton setAccessibilityLabel:@"常用组合"];
    [win.contentView addSubview:presetButton];
    PlateButton *gear = [[PlateButton alloc] initWithFrame:NSMakeRect(702, 437, 34, 32)];
    gear.bordered = NO;
    gear.glyph = @"gearshape";
    gear.title = @"过滤设置";
    gear.toolTip = @"过滤设置与设备状态";
    gear.target = self;
    gear.action = @selector(showOptions:);
    [gear setAccessibilityLabel:@"过滤设置"];
    [win.contentView addSubview:gear];

    map = [[MapView alloc] initWithFrame:NSMakeRect(193, 126, 374, 232)];
    [map setAccessibilityLabel:@"妙控板实时触点与边缘功能"];
    [win.contentView addSubview:map];
    for (int i = 0; i < SideCount; i++) {
        BOOL side = i < 2;
        CGFloat x = i == 0 ? 32 : (i == 1 ? 574 : 220);
        CGFloat y = side ? 179 : (i == 2 ? 365 : 77);
        EdgePlate *panel = [[EdgePlate alloc]
            initWithFrame:side ? NSMakeRect(x, y, 164, 126) : NSMakeRect(x, i == 2 ? y - 8 : y, 320, 51)];
        panel.side = i;
        [win.contentView addSubview:panel];
        if (i == 1)
            x += 8;
        NSTextField *label =
            [self label:sideName(i)
                   rect:side ? NSMakeRect(x + 14, y + 91, 90, 24) : NSMakeRect(x + 13, y + 9, 45, 24)
                   size:14
                   bold:YES];
        if (!side)
            label.toolTip = i == 2 ? @"靠键盘的一边" : @"靠身体的一边";
        numbers[i] =
            [self label:@""
                   rect:side ? NSMakeRect(x + 14, y + 31, 70, 21) : NSMakeRect(x + 158, y + 10, 47, 22)
                   size:13
                   bold:NO];
        numbers[i].font = [NSFont monospacedDigitSystemFontOfSize:13 weight:NSFontWeightMedium];
        numbers[i].textColor = NSColor.labelColor;
        if (!side)
            numbers[i].alignment = NSTextAlignmentRight;
        NSRect box = side ? NSMakeRect(x + 12, y + 57, 132, 29) : NSMakeRect(x + 51, y + 7, 105, 29);
        edgePickers[i] = [[ActionPicker alloc] initWithFrame:box pullsDown:NO];
        edgePickers[i].bordered = NO;
        edgePickers[i].tag = i;
        edgePickers[i].target = self;
        edgePickers[i].action = @selector(chooseAction:);
        [edgePickers[i] setAccessibilityLabel:[sideName(i) stringByAppendingString:@"双指功能"]];
        for (int a = 0; a < ActionCount; a++) {
            [edgePickers[i] addItemWithTitle:actionName(a)];
            [edgePickers[i] itemAtIndex:a].image = symbolImage(actionSymbol(a), 13, nil);
        }
        [win.contentView addSubview:edgePickers[i]];
        sliders[i] = [[NSSlider alloc]
            initWithFrame:side ? NSMakeRect(x + 10, y + 8, 136, 24) : NSMakeRect(x + 210, y + 9, 100, 25)];
        sliders[i].cell = [WidthCell new];
        sliders[i].minValue = 0;
        sliders[i].maxValue = 40;
        sliders[i].integerValue = [prefs integerForKey:[NSString stringWithFormat:@"Margin%d", i]];
        sliders[i].target = self;
        sliders[i].action = @selector(update:);
        [sliders[i] setAccessibilityLabel:[sideName(i) stringByAppendingString:@"防误触宽度"]];
        sliders[i].toolTip = @"宽度设为 0% 时，该边的过滤和调节都关闭";
        sliders[i].continuous = YES;
        [win.contentView addSubview:sliders[i]];
    }

    NSBox *separator = [[NSBox alloc] initWithFrame:NSMakeRect(32, 60, 696, 1)];
    separator.boxType = NSBoxSeparator;
    [win.contentView addSubview:separator];
    controlsToggle = [[GestureSwitch alloc] initWithFrame:NSMakeRect(30, 15, 52, 29)];
    [controlsToggle setButtonType:NSButtonTypeSwitch];
    controlsToggle.title = @"双指调节";
    controlsToggle.bordered = NO;
    [controlsToggle setAccessibilitySubrole:NSAccessibilitySwitchSubrole];
    [controlsToggle setAccessibilityLabel:@"边缘双指调节"];
    controlsToggle.toolTip = @"关闭后只防误触，保留各边的功能";
    controlsToggle.target = self;
    controlsToggle.action = @selector(toggleControls:);
    [win.contentView addSubview:controlsToggle];
    [self label:@"双指调节" rect:NSMakeRect(91, 17, 108, 24) size:14 bold:YES];
    grant = [NSButton buttonWithTitle:@"打开授权设置…" target:self action:@selector(permission:)];
    grant.frame = NSMakeRect(434, 12, 160, 35);
    grant.bezelColor = NSColor.controlAccentColor;
    [win.contentView addSubview:grant];
    locate = [NSButton buttonWithTitle:@"在访达中显示" target:self action:@selector(reveal:)];
    locate.frame = NSMakeRect(285, 12, 145, 35);
    [win.contentView addSubview:locate];
    grant.toolTip = @"全局过滤需要系统控制权限。请确认信任此应用后再允许。";
    run = [[PlateButton alloc] initWithFrame:NSMakeRect(629, 14, 100, 31)];
    run.bordered = NO;
    run.title = @"开始过滤";
    run.target = self;
    run.action = @selector(toggle:);
    [win.contentView addSubview:run];
    [self update:nil];
}
- (void)applicationDidFinishLaunching:(NSNotification *)note {
    __weak App *owner = self;
    levelFeedback = ^(EdgeAction a, LevelStatus state, double value) {
        [owner feedback:a status:state value:value];
    };
    [self buildSettingsWithDefaults:NSUserDefaults.standardUserDefaults];
    [self makeTray];
    [self syncLogin];
    loaded = loadAPIs();
    [self connect:nil];
    [win center];
    NSTimer *timer = [NSTimer timerWithTimeInterval:1. / 20
                                             target:self
                                           selector:@selector(refresh:)
                                           userInfo:nil
                                            repeats:YES];
    [NSRunLoop.mainRunLoop addTimer:timer forMode:NSRunLoopCommonModes];
    if ([NSProcessInfo.processInfo.arguments containsObject:@"--show"] || (wanted && !authorized) ||
        SMAppService.mainAppService.status != SMAppServiceStatusEnabled)
        [self show:nil];
}
- (BOOL)applicationShouldTerminateAfterLastWindowClosed:(NSApplication *)a {
    return NO;
}
- (void)applicationWillTerminate:(NSNotification *)n {
    levelFeedback = nil;
    [self disconnect];
    [NSStatusBar.systemStatusBar removeStatusItem:tray];
}
@end int main(int argc, char **argv) {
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
