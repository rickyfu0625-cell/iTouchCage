// Order matches the width sliders and their persisted Margin0...Margin3 keys.
typedef NS_ENUM(int, EdgeSide) { LeftSide, RightSide, TopSide, BottomSide, SideCount };
typedef NS_ENUM(int, EdgeAction) { ProtectOnly, AdjustBrightness, AdjustVolume, ActionCount };
typedef struct {
    BOOL enabled;
    EdgeAction actions[SideCount];
} EdgeLayout;

static NSString *sideName(int side) { return (@[ @"左侧", @"右侧", @"上沿", @"下沿" ])[side]; }
static NSString *actionName(EdgeAction action) { return (@[ @"仅防误触", @"亮度", @"音量" ])[action]; }
static NSString *actionSymbol(EdgeAction action) {
    return (@[ @"shield", @"sun.max.fill", @"speaker.wave.2.fill" ])[action];
}
static NSString *actionKey(int side) {
    return (@[ @"LeftAction", @"RightAction", @"TopAction", @"BottomAction" ])[side];
}
static EdgeLayout readEdgeLayout(NSUserDefaults *prefs) {
    EdgeLayout value = {.enabled = [prefs boolForKey:@"EdgeControls"]};
    for (int i = 0; i < SideCount; i++) {
        NSInteger raw = [prefs integerForKey:actionKey(i)];
        value.actions[i] = raw >= 0 && raw < ActionCount ? (EdgeAction)raw : ProtectOnly;
    }
    return value;
}
static BOOL sameLayout(EdgeLayout a, EdgeLayout b) {
    return a.enabled == b.enabled && !memcmp(a.actions, b.actions, sizeof a.actions);
}
typedef struct {
    EdgeSide first, second;
    EdgeAction a, b;
} EdgePreset;
static const EdgePreset presets[] = {
    {LeftSide, RightSide, AdjustBrightness, AdjustVolume},
    {LeftSide, RightSide, AdjustVolume, AdjustBrightness},
    {BottomSide, TopSide, AdjustBrightness, AdjustVolume},
    {BottomSide, TopSide, AdjustVolume, AdjustBrightness},
    {BottomSide, TopSide, AdjustVolume, AdjustVolume},
};
static const int presetCount = sizeof(presets) / sizeof(presets[0]);

static NSString *presetName(EdgePreset p) {
    return [NSString stringWithFormat:@"%@%@、%@%@", sideName(p.first), actionName(p.a), sideName(p.second),
                                      actionName(p.b)];
}
static EdgeLayout presetLayout(EdgePreset p) {
    EdgeLayout result = {.enabled = YES};
    result.actions[p.first] = p.a;
    result.actions[p.second] = p.b;
    return result;
}
static NSImage *symbolImage(NSString *name, CGFloat size, NSColor *color) {
    NSImage *image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:nil];
    NSImageSymbolConfiguration *config =
        [NSImageSymbolConfiguration configurationWithPointSize:size weight:NSFontWeightMedium];
    if (color)
        config = [config configurationByApplyingConfiguration:[NSImageSymbolConfiguration
                                                                  configurationWithPaletteColors:@[ color ]]];
    return [image imageWithSymbolConfiguration:config];
}
