#import "Mark.h"
#import <ServiceManagement/ServiceManagement.h>
static int displayArea(Contacts c) {
    if (!c.count)
        return 0;
    if (c.adjusting == AdjustBrightness)
        return 7;
    if (c.adjusting == AdjustVolume)
        return 8;
    if (c.controlScroll)
        return 9;
    if (!c.edge)
        return 1;
    if (includeMotion && edgeDrag.active && dragOutside(c) && (held[0] || now() - edgeDrag.last < .15))
        return 4;
    if (!interior(c))
        return 2;
    if (interior(c) == 1)
        return 3;
    if (interior(c) == 2)
        return 5;
    return 6;
}
@interface App : NSObject <NSApplicationDelegate, NSWindowDelegate, NSMenuDelegate> {
    NSWindow *win;
    MapView *map;
    StatusLight *light;
    NSPopover *options;
    NSTextField *status, *details, *numbers[4];
    NSSlider *sliders[4];
    EdgeLayout edgeLayout;
    NSTextField *instructions;
    NSString *gestureHint;
    NSButton *controlsToggle;
    LevelHUD *levelPanel;
    NSPopUpButton *edgePickers[SideCount], *presetButton;
    NSMenuItem *controlsItem, *presetsItem, *edgeItems[SideCount];
    NSButton *run, *login, *motion, *grant, *locate;
    NSMenuItem *summary, *toggleItem, *loginItem, *permissionItem;
    NSStatusItem *tray;
    BOOL ready, loaded, wanted, authorized, problem;
    double checkAt, retryAt, scanAt, lastDrawnFrame;
    int64_t lastCount;
    int lastArea;
    NSUserDefaults *prefs;
}
@end
@implementation App
#include "EdgeMenu.h"
- (NSTextField *)label:(NSString *)s rect:(NSRect)r size:(CGFloat)sz bold:(BOOL)bold {
    NSTextField *l = [NSTextField labelWithString:s];
    l.frame = r;
    l.font = [NSFont systemFontOfSize:sz weight:bold ? NSFontWeightSemibold : NSFontWeightRegular];
    if (!bold)
        l.textColor = NSColor.secondaryLabelColor;
    [win.contentView addSubview:l];
    return l;
}
- (void)show:(id)obj {
    [NSApp activateIgnoringOtherApps:YES];
    [win makeKeyAndOrderFront:nil];
    if (win.miniaturized)
        [win deminiaturize:nil];
    [self syncLogin];
    [self refresh:nil];
}
- (BOOL)applicationShouldHandleReopen:(NSApplication *)a hasVisibleWindows:(BOOL)b {
    [self show:nil];
    return YES;
}
- (EdgeLayout)effectiveControls {
    EdgeLayout result = edgeLayout;
    result.enabled = result.enabled && filtering && includeMotion && tap && CGEventTapIsEnabled(tap);
    return result;
}
- (void)feedback:(EdgeAction)action status:(LevelStatus)state value:(double)value {
    if (![self effectiveControls].enabled)
        return;
    if (!levelPanel)
        levelPanel = [LevelHUD new];
    [levelPanel present:action status:state value:value];
}
- (void)update:(id)senderObj {
    double v[4];
    for (int i = 0; i < 4; i++) {
        int n = (int)round(sliders[i].doubleValue);
        sliders[i].doubleValue = n;
        v[i] = n / 100.;
        numbers[i].stringValue = [NSString stringWithFormat:@"%d%%", n];
        if (senderObj)
            [prefs setInteger:n forKey:[NSString stringWithFormat:@"Margin%d", i]];
    }
    EdgeLayout config = [self effectiveControls];
    os_unfair_lock_lock(&lock);
    margin = marginsFromControls(v[0], v[1], v[2], v[3]);
    configureLevelsLocked(config, YES);
    // A settings change never turns an existing touch into a fresh stroke.
    if (current.count || current.invalid) {
        current.edge = 0;
        current.edgeMask = 0;
        for (int i = 0; i < current.count; i++)
            if (inBand(current.p[i], margin)) {
                current.edge++;
                current.edgeMask |= 1u << i;
            }
    } else
        current = (Contacts){0};
    os_unfair_lock_unlock(&lock);
    [levelPanel orderOut:nil];
    [self refreshChoices];
}
- (void)syncLogin {
    SMAppServiceStatus s = SMAppService.mainAppService.status;
    BOOL pending = s == SMAppServiceStatusRequiresApproval;
    login.state = loginItem.state = s == SMAppServiceStatusEnabled
                                        ? NSControlStateValueOn
                                        : (pending ? NSControlStateValueMixed : NSControlStateValueOff);
    login.title = loginItem.title = pending ? @"登录时自动启动（等待系统允许）" : @"登录时自动启动";
}
- (void)changeLogin:(id)obj {
    SMAppService *svc = SMAppService.mainAppService;
    NSError *error = nil;
    BOOL remove = svc.status == SMAppServiceStatusEnabled || svc.status == SMAppServiceStatusRequiresApproval;
    BOOL ok = remove ? [svc unregisterAndReturnError:&error] : [svc registerAndReturnError:&error];
    [self syncLogin];
    if (!remove && svc.status == SMAppServiceStatusRequiresApproval) {
        [SMAppService openSystemSettingsLoginItems];
    } else if (!ok || ((svc.status == SMAppServiceStatusEnabled) == remove)) {
        NSAlert *a = [NSAlert new];
        a.messageText = @"未能更改登录启动设置";
        a.informativeText =
            error.localizedDescription ?: @"系统尚未确认变更，请在「通用 → 登录项与扩展」查看。";
        [a addButtonWithTitle:@"打开登录项"];
        [a addButtonWithTitle:@"关闭"];
        [NSApp activateIgnoringOtherApps:YES];
        if ([a runModal] == NSAlertFirstButtonReturn)
            [SMAppService openSystemSettingsLoginItems];
    }
}
- (void)menuWillOpen:(NSMenu *)menu {
    [self syncLogin];
    [self render];
}
- (void)makeTray {
    tray = [NSStatusBar.systemStatusBar statusItemWithLength:NSSquareStatusItemLength];
    tray.button.title = @"";
    tray.button.imagePosition = NSImageOnly;
    tray.button.image = menuMark();
    [tray.button setAccessibilityLabel:@"iTouchCage"];
    NSMenu *m = [NSMenu new];
    m.autoenablesItems = NO;
    m.delegate = self;
    summary = [m addItemWithTitle:@"iTouchCage" action:nil keyEquivalent:@""];
    summary.enabled = NO;
    [m addItem:NSMenuItem.separatorItem];
    toggleItem = [m addItemWithTitle:@"开始过滤" action:@selector(toggle:) keyEquivalent:@""];
    toggleItem.target = self;
    permissionItem = [m addItemWithTitle:@"打开授权设置…" action:@selector(permission:) keyEquivalent:@""];
    permissionItem.target = self;
    [m addItemWithTitle:@"边缘双指调节" action:nil keyEquivalent:@""].submenu = [self edgeMenu];
    [m addItemWithTitle:@"过滤设置…" action:@selector(show:) keyEquivalent:@","].target = self;
    loginItem = [m addItemWithTitle:@"登录时自动启动" action:@selector(changeLogin:) keyEquivalent:@""];
    loginItem.target = self;
    [m addItem:NSMenuItem.separatorItem];
    [m addItemWithTitle:@"退出 iTouchCage" action:@selector(terminate:) keyEquivalent:@"q"].target = NSApp;
    tray.menu = m;
}
- (void)disconnect {
    stopFilter();
    failed = NO;
    ready = NO;
    if (pad) {
        unregFrame(pad, frame);
        stopDevice(pad, 0);
        pad = NULL;
    }
    if (devices) {
        CFRelease(devices);
        devices = NULL;
    }
    target = 0;
    os_unfair_lock_lock(&lock);
    current = (Contacts){0};
    os_unfair_lock_unlock(&lock);
}
- (void)connect:(id)obj {
    [self disconnect];
    ready = loaded && findPad();
    scanAt = now() + 4;
    if (ready) {
        regFrame(pad, frame);
        startDevice(pad, 0);
    }
    problem = NO;
    retryAt = 0;
    checkAt = 0;
    [self reconcile];
}
- (void)render {
    NSString *state, *message;
    BOOL needs = !authorized && wanted;
    if (!loaded) {
        state = @"系统接口不可用";
        message = @"当前 macOS 未提供所需接口，过滤已停止。";
    } else if (!wanted) {
        state = @"已暂停";
        message = @"点「开始过滤」恢复。关闭窗口后可从菜单栏再次打开。";
    } else if (needs) {
        state = @"等待系统授权";
        message = @"在系统设置中允许 iTouchCage 控制本机，授权后会自动开始过滤。";
    } else if (!ready) {
        state = @"等待外接妙控板";
        message = @"连接后会自动识别并开始过滤。";
    } else if (problem || !filtering) {
        state = @"过滤未启动";
        message = @"系统未启用事件过滤，正在重试。请检查授权，必要时退出后重新打开。";
    } else {
        Contacts c = readContacts();
        lastArea = displayArea(c);
        state = (@[
            @"正在过滤", @"中间区域   ·   正常响应", @"边缘触点   ·   已忽略", @"中间单指   ·   忽略边缘触点",
            @"三指越界   ·   拖移暂停", @"中间双指   ·   忽略边缘触点", @"中间多指   ·   忽略边缘触点",
            @"正在调节亮度", @"正在调节音量", @"调节结束   ·   请抬手"
        ])[lastArea];
        message =
            [NSString stringWithFormat:
                          @"点按 %lld   ·   移动 %lld   ·   同步 %lld   ·   滚动 %lld   ·   未确认放行 %lld",
                          blockedDown, blockedMove, restored, blockedScroll, unconfirmed];
        if (lastArea == 5 && includeMotion)
            message = @"中间的两指可以正常滚动，边缘触点不计入滚动手势。";
        if (restoreError)
            message = @"光标同步失败，请检查系统授权。点按和滚动仍按原设置过滤。";
        if (unconfirmed && !matched)
            message = @"检测到边缘操作，但无法确认设备来源，已放行。请点「重新识别」。";
    }
    status.stringValue = state;
    details.stringValue = message;
    light.color = filtering ? NSColor.systemGreenColor
                            : (wanted ? NSColor.systemOrangeColor : NSColor.secondaryLabelColor);
    light.needsDisplay = YES;
    status.textColor = NSColor.labelColor;
    if (!loaded || problem)
        instructions.stringValue = message;
    else if (needs)
        instructions.stringValue = @"允许 iTouchCage 控制本机后，过滤会自动开始。";
    else if (!ready && wanted)
        instructions.stringValue = @"连接外接妙控板后自动开始过滤。";
    else if (!wanted)
        instructions.stringValue = @"已暂停边缘过滤和双指调节。";
    else
        instructions.stringValue = gestureHint;
    run.title = toggleItem.title = filtering ? @"暂停过滤" : (wanted ? @"取消等待" : @"开始过滤");
    run.enabled = toggleItem.enabled = loaded;
    locate.hidden = grant.hidden = permissionItem.hidden = !needs && !problem;
    summary.title = [@"iTouchCage  ·  " stringByAppendingString:state];
    tray.button.toolTip = summary.title;
    [tray.button setAccessibilityHelp:state];
    lastCount = suppressed + matched + unconfirmed;
}
- (void)reconcile {
    authorized = AXIsProcessTrusted();
    if (!authorized || !wanted || !ready || failed || (tap && !CGEventTapIsEnabled(tap))) {
        stopFilter();
        failed = NO;
        problem = NO;
    }
    if (authorized && wanted && ready && !filtering && now() >= retryAt) {
        includeMotion = motion.state == NSControlStateValueOn;
        problem = !enableFilter();
        retryAt = now() + 3;
    }
    EdgeLayout config = [self effectiveControls];
    configureLevels(config, NO);
    if (!config.enabled && levelPanel.visible)
        [levelPanel orderOut:nil];
    [self render];
}
- (void)reveal:(id)obj {
    [NSWorkspace.sharedWorkspace activateFileViewerSelectingURLs:@[ NSBundle.mainBundle.bundleURL ]];
}
- (void)permission:(id)obj {
    if (!AXIsProcessTrusted())
        AXIsProcessTrustedWithOptions((__bridge CFDictionaryRef)
                                          @{(__bridge NSString *)kAXTrustedCheckOptionPrompt : @YES});
    NSURL *url = [NSURL
        URLWithString:@"x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility"];
    if (![NSWorkspace.sharedWorkspace openURL:url]) {
        [self show:nil];
        details.stringValue = @"请手动打开「系统设置 → 隐私与安全性 → 系统与 App 保护覆盖」并允许本应用。";
    }
}
- (void)toggle:(id)obj {
    wanted = !wanted;
    [prefs setBool:wanted forKey:@"Enabled"];
    retryAt = 0;
    [self reconcile];
    if (wanted && !authorized)
        [self permission:nil];
}
- (void)motionChange:(id)obj {
    [prefs setBool:motion.state == NSControlStateValueOn forKey:@"FilterMotion"];
    stopFilter();
    [self refreshChoices];
    retryAt = 0;
    [self reconcile];
}
- (void)refresh:(id)obj {
    double time = now();
    if (time >= checkAt || failed) {
        checkAt = time + 1;
        if (ready) {
            io_service_t s =
                IOServiceGetMatchingService(kIOMainPortDefault, IORegistryEntryIDMatching(target));
            if (s)
                IOObjectRelease(s);
            else {
                [self disconnect];
                scanAt = 0;
            }
        }
        if (!ready && loaded && time >= scanAt)
            [self connect:nil];
        else
            [self reconcile];
        if (win.visible)
            [self syncLogin];
    }
    if (win.visible && !win.miniaturized) {
        Contacts c = readContacts();
        int area = displayArea(c);
        if (lastCount != suppressed + matched + unconfirmed || (filtering && area != lastArea))
            [self render];
        if (lastDrawnFrame != c.frameTime) {
            lastDrawnFrame = c.frameTime;
            map.needsDisplay = YES;
        }
    }
}
#include "Window.h"
