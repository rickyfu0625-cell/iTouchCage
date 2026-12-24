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
static void drawControlSurface(NSRect rect, BOOL pressed, BOOL strong) {
    NSBezierPath *p = rounded(NSInsetRect(rect, 1, 1), 8);
    NSColor *low = strong ? tone(0x363f4b, 0xe4e8ef) : tone(0x2c333d, 0xf4f6fa);
    NSColor *high = strong ? tone(0x48515e, 0xffffff) : tone(0x39414d, 0xffffff);
    wash(p, pressed ? low : high, pressed ? high : low);
    strokePath(p, tone(strong ? 0x59616e : 0x424b56, 0xc8cdd5), .8);
}
// Native menu tracking, keyboard selection and VoiceOver remain with NSPopUpButton.
@interface ActionPicker : NSPopUpButton
@property BOOL dormant;
@end
@implementation ActionPicker
- (void)drawRect:(NSRect)dirty {
    NSRect r = self.bounds;
    CGFloat y = NSMidY(r);
    drawControlSurface(r, self.isHighlighted, NO);
    NSColor *ink = self.enabled ? NSColor.labelColor : NSColor.disabledControlTextColor;
    if (self.pullsDown) {
        drawType(@"常用组合", 14, y, 14, NSFontWeightMedium, ink);
    } else {
        EdgeAction a = (EdgeAction)MAX(0, self.indexOfSelectedItem);
        if (a != ProtectOnly) {
            drawSymbol(actionSymbol(a), NSMakePoint(17, y), 14,
                       self.enabled && !self.dormant ? edgeInk(a) : NSColor.secondaryLabelColor);
        }
        drawType(actionName(a), a == ProtectOnly ? 10 : 32, y, 13, NSFontWeightMedium, ink);
    }
    drawSymbol(@"chevron.down", NSMakePoint(NSMaxX(r) - 15, y), 10, ink);
}
@end
@interface PlateButton : NSButton
@property (copy) NSString *glyph;
@end
@implementation PlateButton
- (void)drawRect:(NSRect)dirty {
    NSRect r = self.bounds;
    drawControlSurface(r, self.isHighlighted, YES);
    NSColor *ink = self.enabled ? NSColor.labelColor : NSColor.disabledControlTextColor;
    if (self.glyph)
        drawSymbol(self.glyph, NSMakePoint(NSMidX(r), NSMidY(r)), 16, ink);
    else {
        CGFloat w = [self.title sizeWithAttributes:@{
                        NSFontAttributeName : [NSFont systemFontOfSize:14 weight:NSFontWeightMedium]
                    }]
                        .width;
        drawType(self.title, (r.size.width - w) / 2, NSMidY(r), 14, NSFontWeightMedium, ink);
    }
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

// Rotate a single pointer outline so all four inspectors share the same corners.
@interface EdgePlate : NSView
@property EdgeSide side;
@end
@implementation EdgePlate
- (void)drawRect:(NSRect)dirty {
    NSRect r = NSInsetRect(self.bounds, 1, 1);
    CGFloat width = (_side < 2 ? NSHeight(r) : NSWidth(r));
    CGFloat height = (_side < 2 ? NSWidth(r) : NSHeight(r)) - 8;
    NSBezierPath *p = [NSBezierPath bezierPath];
    CGFloat m = width / 2;
    [p moveToPoint:NSMakePoint(14, 8)];
    [p lineToPoint:NSMakePoint(m - 12, 8)];
    [p curveToPoint:NSMakePoint(m - 2, 1)
        controlPoint1:NSMakePoint(m - 8, 8)
        controlPoint2:NSMakePoint(m - 5, 4)];
    [p curveToPoint:NSMakePoint(m + 2, 1)
        controlPoint1:NSMakePoint(m - 1, 0)
        controlPoint2:NSMakePoint(m + 1, 0)];
    [p curveToPoint:NSMakePoint(m + 12, 8)
        controlPoint1:NSMakePoint(m + 5, 4)
        controlPoint2:NSMakePoint(m + 8, 8)];
    [p appendBezierPathWithArcFromPoint:NSMakePoint(width, 8)
                                toPoint:NSMakePoint(width, height + 8)
                                 radius:12];
    [p appendBezierPathWithArcFromPoint:NSMakePoint(width, height + 8)
                                toPoint:NSMakePoint(0, height + 8)
                                 radius:12];
    [p appendBezierPathWithArcFromPoint:NSMakePoint(0, height + 8) toPoint:NSMakePoint(0, 8) radius:12];
    [p appendBezierPathWithArcFromPoint:NSMakePoint(0, 8) toPoint:NSMakePoint(14, 8) radius:12];
    [p closePath];
    NSAffineTransform *tf = [NSAffineTransform transform];
    [tf translateXBy:NSMidX(r) yBy:NSMidY(r)];
    [tf rotateByDegrees:(CGFloat[]){90, -90, 0, 180}[_side]];
    [tf translateXBy:-width / 2 yBy:-(height + 8) / 2];
    [p transformUsingAffineTransform:tf];
    wash(p, tone(0x232a34, 0xffffff), tone(0x1f252e, 0xf3f6fa));
    strokePath(p, tone(0x434b55, 0xcbd1d9), .85);
}
@end
@interface StatusLight : NSView
@property NSColor *color;
@end
@implementation StatusLight
- (void)drawRect:(NSRect)dirty {
    NSBezierPath *p = [NSBezierPath bezierPathWithOvalInRect:NSInsetRect(self.bounds, 4, 4)];
    [(_color ?: NSColor.secondaryLabelColor) setFill];
    [p fill];
    strokePath(p, [NSColor.whiteColor colorWithAlphaComponent:.26], .7);
}
@end
