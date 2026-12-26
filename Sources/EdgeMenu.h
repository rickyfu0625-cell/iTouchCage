// Every command carries its device, including quick edits from the menu bar.
// Neither opening another tab nor changing a menu's check marks changes routing.
- (NSMenuItem *)addItem:(NSMenu *)menu
                  title:(NSString *)title
               selector:(SEL)action
                   kind:(PadKind)kind
                    tag:(NSInteger)tag {
    NSMenuItem *item = [menu addItemWithTitle:title action:action keyEquivalent:@""];
    item.target = self;
    item.representedObject = @(kind);
    item.tag = tag;
    item.enabled = action != NULL;
    return item;
}
- (void)refreshPadButton:(PadKind)kind {
    SegmentChoice *button = deviceBar.buttons[kind == BuiltInPad ? 0 : 1];
    button.off = !configs[kind].enabled;
    button.needsDisplay = YES;
    [button setAccessibilityLabel:[padName(kind)
                                      stringByAppendingString:button.off ? @"，过滤已关" : @"，过滤已开"]];
}
- (void)savePad:(PadKind)kind {
    saveOptions(prefs, kind, configs[kind]);
    if (kind == selected)
        [self refreshChoices];
    else
        [self refreshPadButton:kind];
    if (started) {
        retryAt = 0;
        [self reconcile];
    } else {
        applyPadOptions(&pads[kind], configs[kind], NO);
        [self render];
    }
}
- (void)setMode:(NSInteger)mode kind:(PadKind)kind {
    if (mode < 0 || mode > 2)
        return;
    EdgeLayout *layout = &configs[kind].layout;
    layout->enabled = mode != 0;
    if (mode)
        layout->single = mode == 1;
    [self savePad:kind];
}
- (void)chooseMode:(NSMenuItem *)sender {
    [self setMode:sender.tag kind:[sender.representedObject intValue]];
}
- (void)setEdge:(int)i action:(EdgeAction)action kind:(PadKind)kind {
    if (i < 0 || i >= SideCount || action < 0 || action >= ActionCount)
        return;
    PadOptions *p = &configs[kind];
    p->layout.actions[i] = action;
    if (action != ProtectOnly) {
        p->layout.enabled = YES;
        if (!p->width[i])
            p->width[i] = 15;
    }
    [self savePad:kind];
}
- (void)chooseEdge:(NSMenuItem *)sender {
    [self setEdge:(int)sender.tag / ActionCount
           action:(EdgeAction)(sender.tag % ActionCount)
             kind:[sender.representedObject intValue]];
}
- (void)applyPreset:(NSMenuItem *)sender {
    if (sender.tag < 0 || sender.tag >= presetCount)
        return;
    PadKind kind = [sender.representedObject intValue];
    PadOptions *p = &configs[kind];
    EdgeLayout layout = presetLayout(presets[sender.tag]);
    p->layout.enabled = YES;
    for (int i = 0; i < SideCount; i++) {
        p->layout.actions[i] = layout.actions[i];
        if (layout.actions[i] != ProtectOnly && !p->width[i])
            p->width[i] = 15;
    }
    [self savePad:kind];
}
- (void)flipPad:(NSMenuItem *)sender {
    PadKind kind = [sender.representedObject intValue];
    configs[kind].enabled = !configs[kind].enabled;
    [self savePad:kind];
}
- (void)togglePad:(NSButton *)sender {
    configs[selected].enabled = sender.state == NSControlStateValueOn;
    [self savePad:selected];
}
- (void)toggleMotion:(NSMenuItem *)sender {
    PadKind kind = [sender.representedObject intValue];
    configs[kind].motion = !configs[kind].motion;
    [self savePad:kind];
}
- (void)toggleHaptics:(NSMenuItem *)sender {
    PadKind kind = [sender.representedObject intValue];
    configs[kind].layout.haptics = !configs[kind].layout.haptics;
    [self savePad:kind];
}
- (void)showBoard:(NSMenuItem *)sender {
    [self selectPad:[sender.representedObject intValue]];
    [self show:nil];
}
- (NSMenu *)deviceMenu:(PadKind)kind quick:(BOOL)quick {
    PadOptions p = configs[kind];
    NSMenu *menu = [NSMenu new];
    menu.autoenablesItems = NO;
    if (quick) {
        [self addItem:menu title:@"启用过滤" selector:@selector(flipPad:) kind:kind tag:0].state = p.enabled;
        [menu addItem:NSMenuItem.separatorItem];
        NSArray *modes = @[ @"仅防误触", @"单指调节", @"双指调节" ];
        for (NSInteger i = 0; i < 3; i++) {
            NSMenuItem *choice = [self addItem:menu
                                         title:modes[(NSUInteger)i]
                                      selector:@selector(chooseMode:)
                                          kind:kind
                                           tag:i];
            choice.state = (p.layout.enabled ? (p.layout.single ? 1 : 2) : 0) == i;
            choice.enabled = p.motion;
        }
        [menu addItem:NSMenuItem.separatorItem];
        for (int i = 0; i < SideCount; i++) {
            EdgeAction a = p.layout.actions[i];
            NSString *desc =
                p.width[i] ? actionName(p.motion && p.layout.enabled ? a : ProtectOnly) : @"正常响应";
            NSString *title = [NSString stringWithFormat:@"%@    %@    %d%%", sideName(i), desc, p.width[i]];
            NSMenuItem *parent = [menu addItemWithTitle:title action:nil keyEquivalent:@""];
            parent.submenu = [NSMenu new];
            parent.submenu.autoenablesItems = NO;
            parent.enabled = p.motion;
            for (int k = 0; k < ActionCount; k++) {
                NSMenuItem *item = [self addItem:parent.submenu
                                           title:actionName(k)
                                        selector:@selector(chooseEdge:)
                                            kind:kind
                                             tag:i * ActionCount + k];
                item.image = symbolImage(actionSymbol(k), 13, nil);
                item.state = a == k;
            }
        }
    } else {
        [self addItem:menu title:padName(kind) selector:NULL kind:kind tag:0];
    }
    NSMenuItem *presetsRoot = [menu addItemWithTitle:@"常用组合" action:nil keyEquivalent:@""];
    NSMenu *list = [NSMenu new];
    list.autoenablesItems = NO;
    presetsRoot.submenu = list;
    presetsRoot.enabled = p.motion;
    for (int i = 0; i < presetCount; i++) {
        if (i == 2)
            [list addItem:NSMenuItem.separatorItem];
        [self addItem:list title:presetName(presets[i]) selector:@selector(applyPreset:) kind:kind tag:i];
    }
    [list addItem:NSMenuItem.separatorItem];
    [self addItem:list title:@"调节边宽度为 0% 时自动设为 15%" selector:NULL kind:kind tag:0];
    [menu addItem:NSMenuItem.separatorItem];
    [self addItem:menu title:@"调节时提供触感反馈" selector:@selector(toggleHaptics:) kind:kind tag:0].state =
        p.layout.haptics;
    [self addItem:menu title:@"过滤边缘移动和滚动" selector:@selector(toggleMotion:) kind:kind tag:0].state =
        p.motion;
    if (quick) {
        [menu addItem:NSMenuItem.separatorItem];
        [self addItem:menu title:@"自定义边缘与宽度…" selector:@selector(showBoard:) kind:kind tag:0];
    }
    return menu;
}
- (void)refreshEditor {
    if (editingSide < 0 || editingSide >= SideCount)
        return;
    int i = editingSide;
    PadOptions p = configs[selected];
    int width = p.width[i];
    EdgeAction a = p.layout.actions[i];
    editorHeading.stringValue = sideName(i);
    functions.index = a;
    BOOL editingActions = p.layout.enabled && p.motion;
    functions.hidden = !editingActions;
    CGFloat y = editingActions ? 163 : 114;
    editorHeading.frame = NSMakeRect(19, y, 170, 23);
    closeEditor.frame = NSMakeRect(232, y - 2, 30, 28);
    editor.contentSize = NSMakeSize(280, y + 39);
    widthValue.stringValue = [NSString stringWithFormat:@"%d%%", width];
    if (widthSlider.integerValue != width)
        widthSlider.integerValue = width;
    ((WidthCell *)widthSlider.cell).tint = editingActions ? a : ProtectOnly;
    [widthSlider setAccessibilityLabel:[sideName(i) stringByAppendingString:@"防误触宽度"]];
    [widthSlider setAccessibilityValueDescription:widthValue.stringValue];
    widthSlider.needsDisplay = YES;
    if (!width)
        editorDetail.stringValue =
            editingActions ? @"选亮度或音量后，宽度自动设为 15%" : @"宽度为 0% 时正常响应";
    else if (!p.enabled || !wanted)
        editorDetail.stringValue = @"恢复过滤后生效";
    else if (!editingActions && a && p.motion)
        editorDetail.stringValue = [@"切回单指或双指后可调" stringByAppendingString:actionName(a)];
    else if (!editingActions || a == ProtectOnly)
        editorDetail.stringValue = @"只过滤这条边的误触";
    else
        editorDetail.stringValue = i < 2 ? @"上滑增加，下滑减少" : @"右滑增加，左滑减少";
}
- (void)editWidth:(NSSlider *)sender {
    if (editingSide < 0 || editingSide >= SideCount)
        return;
    int n = (int)lround(fmax(0, fmin(40, sender.doubleValue)));
    sender.doubleValue = n;
    if (configs[selected].width[editingSide] == n)
        return;
    configs[selected].width[editingSide] = n;
    [self savePad:selected];
}
- (void)refreshChoices {
    PadOptions p = configs[selected];
    deviceBar.index = selected == BuiltInPad ? 0 : 1;
    for (int i = 0; i < PadCount; i++)
        [self refreshPadButton:i];
    deviceLabel.stringValue = selected == BuiltInPad ? @"内置过滤" : @"外接过滤";
    padSwitch.state = p.enabled;
    padSwitch.needsDisplay = YES;
    [padSwitch setAccessibilityLabel:deviceLabel.stringValue];
    EdgeLayout layout = p.layout;
    layout.enabled &= p.motion;
    modeBar.index = layout.enabled ? (layout.single ? 1 : 2) : 0;
    for (NSButton *b in modeBar.buttons)
        b.enabled = p.motion;
    BOOL configured = NO, hasWidth = NO;
    for (int i = 0; i < SideCount; i++) {
        EdgeAction a = layout.enabled ? layout.actions[i] : ProtectOnly;
        EdgeCaption *c = captions[i];
        c.assignment = a;
        c.percent = p.width[i];
        c.needsDisplay = YES;
        NSString *desc = p.width[i] ? actionName(a) : @"正常响应";
        [c setAccessibilityLabel:[NSString
                                     stringWithFormat:@"%@ %@ %d%%，编辑", sideName(i), desc, p.width[i]]];
        hasWidth |= p.width[i] != 0;
        configured |= p.width[i] && a;
    }
    if (!p.enabled)
        gestureHint = [NSString stringWithFormat:@"已保留%@的设置", padName(selected)];
    else if (!hasWidth)
        gestureHint = @"四条边均为 0%，正常响应";
    else if (!p.motion)
        gestureHint = @"在更多菜单中开启「过滤边缘移动和滚动」后可调节";
    else if (!configured)
        gestureHint = @"仅防误触，中间区域正常响应";
    else
        gestureHint = layout.single ? @"从边缘起滑，轻碰不触发" : @"两指需从同一条边起滑";
    map.kind = selected;
    map.edgeLayout = layout;
    map.needsDisplay = YES;
    [self refreshEditor];
}
- (void)selectPad:(PadKind)kind {
    if (kind < 0 || kind >= PadCount)
        return;
    [self dismissEditor:nil];
    selected = kind;
    storeNumber(prefs, @"EditingPad", @(kind));
    lastDrawnFrame = -1;
    [self refreshChoices];
    [self render];
}
