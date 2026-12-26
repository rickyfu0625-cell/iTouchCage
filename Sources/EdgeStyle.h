static BOOL darkUI(void) {
    return [[NSAppearance.currentDrawingAppearance
        bestMatchFromAppearancesWithNames:@[ NSAppearanceNameDarkAqua, NSAppearanceNameAqua ]]
        isEqual:NSAppearanceNameDarkAqua];
}
static NSColor *rgb(unsigned color) {
    return [NSColor colorWithSRGBRed:((color >> 16) & 255) / 255.
                               green:((color >> 8) & 255) / 255.
                                blue:(color & 255) / 255.
                               alpha:1];
}
static NSColor *tone(unsigned dark, unsigned light) { return rgb(darkUI() ? dark : light); }
static NSColor *edgeInk(EdgeAction action) {
    if (action == AdjustBrightness)
        return tone(0xffac39, 0xc46400);
    if (action == AdjustVolume)
        return tone(0x4ed7ff, 0x007caa);
    return tone(0xb3bece, 0x617085);
}
static NSBezierPath *rounded(NSRect r, CGFloat radius) {
    return [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius];
}
static void strokePath(NSBezierPath *p, NSColor *color, CGFloat width) {
    [color setStroke];
    p.lineWidth = width;
    [p stroke];
}
static void wash(NSBezierPath *path, NSColor *top, NSColor *bottom) {
    [[[NSGradient alloc] initWithStartingColor:top endingColor:bottom] drawInBezierPath:path angle:-90];
}
static void shadowedFill(NSBezierPath *p, NSColor *ink, CGFloat blur, CGFloat y, CGFloat alpha) {
    [NSGraphicsContext saveGraphicsState];
    NSShadow *s = [NSShadow new];
    s.shadowBlurRadius = blur;
    s.shadowOffset = NSMakeSize(0, y);
    s.shadowColor = [NSColor.blackColor colorWithAlphaComponent:alpha];
    [s set];
    [ink setFill];
    [p fill];
    [NSGraphicsContext restoreGraphicsState];
}
static void drawSymbol(NSString *name, NSPoint center, CGFloat size, NSColor *ink) {
    NSImage *image = symbolImage(name, size, ink);
    if (!image)
        return;
    NSSize s = image.size;
    NSRect rect =
        NSMakeRect(round(center.x - s.width / 2), round(center.y - s.height / 2), s.width, s.height);
    [image drawInRect:rect
              fromRect:NSZeroRect
             operation:NSCompositingOperationSourceOver
              fraction:1
        respectFlipped:YES
                 hints:nil];
}
static void drawType(NSString *s, CGFloat x, CGFloat y, CGFloat size, NSFontWeight weight, NSColor *ink) {
    NSDictionary *attrs = @{
        NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight],
        NSForegroundColorAttributeName : ink
    };
    [s drawAtPoint:NSMakePoint(round(x), round(y - [s sizeWithAttributes:attrs].height / 2))
        withAttributes:attrs];
}
static CGFloat textWidth(NSString *title, CGFloat size, NSFontWeight weight) {
    return [title sizeWithAttributes:@{NSFontAttributeName : [NSFont systemFontOfSize:size weight:weight]}]
        .width;
}
static void centeredText(NSString *text, NSPoint point, CGFloat size, NSFontWeight weight, NSColor *ink) {
    drawType(text, point.x - textWidth(text, size, weight) / 2, point.y, size, weight, ink);
}

@interface SegmentChoice : NSButton
@property (copy) NSString *glyph;
@property BOOL off;
@end
@implementation SegmentChoice
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSRect b = self.bounds;
    if (on || self.highlighted) {
        NSColor *color = on ? tone(0x414956, 0xffffff) : tone(0x2a303b, 0xdce2ea);
        shadowedFill(rounded(NSInsetRect(b, .5, .5), 7), color, 2, -1, on ? .22 : 0);
    }
    NSColor *ink = !self.enabled ? NSColor.disabledControlTextColor
                   : on          ? NSColor.labelColor
                                 : tone(0xb2bac7, 0x596575);
    CGFloat x = NSMidX(b), y = NSMidY(b);
    if (self.glyph) {
        NSPoint icon = NSMakePoint(x - 18, y);
        if ([self.glyph isEqualToString:@"trackpad"]) {
            // There is no Magic Trackpad glyph on some supported macOS builds.
            NSRect face = NSMakeRect(icon.x - 7.5, icon.y - 5.5, 15, 11);
            NSBezierPath *outline = rounded(face, 2.6);
            [[ink colorWithAlphaComponent:.20] setFill];
            [outline fill];
            strokePath(outline, ink, 1.35);
            NSBezierPath *rest = [NSBezierPath bezierPath];
            [rest moveToPoint:NSMakePoint(icon.x - 7, icon.y + 2.4)];
            [rest lineToPoint:NSMakePoint(icon.x + 7, icon.y + 2.4)];
            strokePath(rest, ink, .95);
        } else {
            drawSymbol(self.glyph, icon, 13, ink);
        }
        if (self.off) {
            NSBezierPath *slash = [NSBezierPath bezierPath];
            [slash moveToPoint:NSMakePoint(icon.x - 8, icon.y - 8)];
            [slash lineToPoint:NSMakePoint(icon.x + 8, icon.y + 8)];
            strokePath(slash, on ? tone(0x414956, 0xffffff) : tone(0x10151c, 0xe5e9ef), 3.5);
            strokePath(slash, ink, 1.5);
        }
        x += 12;
    }
    centeredText(self.title, NSMakePoint(x, y), 13, on ? NSFontWeightSemibold : NSFontWeightMedium, ink);
}
@end

// Keep native focus, keyboard activation and accessible button states.
@interface ChoiceBar : NSView
@property (nonatomic, copy) NSArray<SegmentChoice *> *buttons;
@property (nonatomic, copy) void (^picked)(NSInteger);
@property (nonatomic) NSInteger index;
- (instancetype)initWithFrame:(NSRect)frame
                       titles:(NSArray<NSString *> *)titles
                       widths:(NSArray<NSNumber *> *)widths;
@end
@implementation ChoiceBar
- (instancetype)initWithFrame:(NSRect)frame
                       titles:(NSArray<NSString *> *)titles
                       widths:(NSArray<NSNumber *> *)widths {
    self = [super initWithFrame:frame];
    if (self) {
        CGFloat x = 3;
        NSMutableArray *list = [NSMutableArray array];
        for (NSUInteger i = 0; i < titles.count; i++) {
            CGFloat width = widths[i].doubleValue;
            SegmentChoice *b =
                [[SegmentChoice alloc] initWithFrame:NSMakeRect(x, 3, width, NSHeight(frame) - 6)];
            b.bordered = NO;
            b.title = titles[i];
            [b setButtonType:NSButtonTypePushOnPushOff];
            [b setAccessibilityLabel:b.title];
            b.target = self;
            b.action = @selector(pick:);
            b.tag = (NSInteger)i;
            [self addSubview:b];
            [list addObject:b];
            x += width + 2;
        }
        _buttons = [list copy];
    }
    return self;
}
- (void)pick:(NSButton *)sender {
    self.index = sender.tag;
    if (self.picked)
        self.picked(sender.tag);
}
- (void)setIndex:(NSInteger)index {
    _index = index;
    for (SegmentChoice *button in _buttons) {
        button.state = button.tag == index ? NSControlStateValueOn : NSControlStateValueOff;
        button.needsDisplay = YES;
    }
}
- (void)drawRect:(NSRect)dirty {
    [tone(0x10151c, 0xe5e9ef) setFill];
    [rounded(self.bounds, 10) fill];
}
@end

@interface EdgeCaption : NSButton
@property EdgeAction assignment;
@property NSInteger percent;
@property BOOL expanded;
@end
@implementation EdgeCaption
- (void)drawRect:(NSRect)dirty {
    NSRect b = self.bounds;
    if (self.highlighted || self.expanded ||
        [self mouse:[self convertPoint:self.window.mouseLocationOutsideOfEventStream fromView:nil]
             inRect:b]) {
        [[NSColor.labelColor colorWithAlphaComponent:.065] setFill];
        [rounded(b, 10) fill];
    }
    CGFloat x = NSMidX(b), y = NSMidY(b);
    NSColor *dim = tone(0xb5bdca, 0x626c79);
    NSString *description =
        self.percent
            ? [NSString stringWithFormat:@"%@  %ld%%", actionName(self.assignment), (long)self.percent]
            : @"0%";
    NSString *side = sideName((int)self.tag);
    CGFloat size = self.percent ? 14 : 13;
    NSColor *ink = self.percent ? NSColor.labelColor : dim;
    if (self.tag < 2) {
        centeredText(side, NSMakePoint(x - 8, y - 12), 13, NSFontWeightMedium, dim);
        drawSymbol(@"chevron.down", NSMakePoint(x + 14, y - 12), 9, dim);
        centeredText(description, NSMakePoint(x, y + 12), size, NSFontWeightMedium, ink);
    } else {
        CGFloat w = textWidth(description, size, NSFontWeightMedium);
        CGFloat start = x - (36 + w + 18) / 2;
        drawType(side, start, y, 13, NSFontWeightMedium, dim);
        drawType(description, start + 36, y, size, NSFontWeightMedium, ink);
        drawSymbol(@"chevron.down", NSMakePoint(start + 36 + w + 13, y), 9, dim);
    }
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *area in self.trackingAreas.copy)
        if (area.owner == self)
            [self removeTrackingArea:area];
    NSTrackingAreaOptions opts =
        NSTrackingMouseEnteredAndExited | NSTrackingInVisibleRect | NSTrackingActiveInKeyWindow;
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect
                                                       options:opts
                                                         owner:self
                                                      userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)event {
    self.needsDisplay = YES;
}
- (void)mouseExited:(NSEvent *)event {
    self.needsDisplay = YES;
}
@end
@interface GestureSwitch : NSButton
@end
@implementation GestureSwitch
- (void)drawRect:(NSRect)dirty {
    BOOL on = self.state == NSControlStateValueOn;
    NSRect slot = NSInsetRect(self.bounds, 2, 2);
    NSBezierPath *p = rounded(slot, NSHeight(slot) / 2);
    NSColor *base = on ? tone(0x30a65a, 0x27af57) : tone(0x4a525e, 0xb0b8c3);
    [[base colorWithAlphaComponent:self.enabled ? 1 : .5] setFill];
    [p fill];
    strokePath(p, [NSColor.whiteColor colorWithAlphaComponent:.2], .8);
    CGFloat d = NSHeight(slot) - 4;
    NSRect thumb = NSMakeRect(on ? NSMaxX(slot) - d - 2 : NSMinX(slot) + 2, NSMinY(slot) + 2, d, d);
    shadowedFill([NSBezierPath bezierPathWithOvalInRect:thumb],
                 self.isHighlighted ? rgb(0xe0e4e8) : NSColor.whiteColor, 2, 0, .35);
}
@end
@interface WidthCell : NSSliderCell
@property EdgeAction tint;
@end
@implementation WidthCell
- (void)drawBarInside:(NSRect)r flipped:(BOOL)flipped {
    NSRect k = [self knobRectFlipped:flipped];
    NSRect base = NSMakeRect(NSMinX(r), round(NSMidY(k)) - 2.5, NSWidth(r), 5);
    [tone(0x424954, 0xd4dae3) setFill];
    [rounded(base, 2.5) fill];
    if (self.doubleValue > 0) {
        base.size.width = MAX(5, NSMidX(k) - base.origin.x);
        [edgeInk(self.tint) setFill];
        [rounded(base, 2.5) fill];
    }
}
- (void)drawKnob:(NSRect)knob {
    NSRect circle = NSMakeRect(round(NSMidX(knob)) - 6, round(NSMidY(knob)) - 6, 12, 12);
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:circle];
    shadowedFill(p, NSColor.whiteColor, 3, 0, .30);
    strokePath(p, [NSColor.blackColor colorWithAlphaComponent:.12], .6);
}
@end
