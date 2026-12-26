@interface MapView : NSView
@property EdgeLayout edgeLayout;
@property PadKind kind;
@property (copy) NSString *notice;
@property (copy) void (^editEdge)(EdgeSide);
@end
@implementation MapView
- (EdgeSide)edgeAtPoint:(CGPoint)p {
    NSRect b = NSInsetRect(self.bounds, 14, 14);
    if (!NSPointInRect(p, b))
        return SideCount;
    CGPoint normalized = CGPointMake((p.x - NSMinX(b)) / NSWidth(b), (p.y - NSMinY(b)) / NSHeight(b));
    return sideAt(normalized, pads[_kind].margin);
}
- (void)mouseDown:(NSEvent *)event {
    EdgeSide side = [self edgeAtPoint:[self convertPoint:event.locationInWindow fromView:nil]];
    if (side != SideCount && _editEdge)
        _editEdge(side);
}
- (void)drawStrip:(NSRect)strip edge:(EdgeSide)i rim:(NSBezierPath *)rim {
    if (NSIsEmptyRect(strip))
        return;
    EdgeAction a = _edgeLayout.enabled ? _edgeLayout.actions[i] : ProtectOnly;
    NSColor *ink = edgeInk(a);
    BOOL vertical = i < 2;
    CGFloat thickness = vertical ? NSWidth(strip) : NSHeight(strip);
    [NSGraphicsContext saveGraphicsState];
    NSRectClip(strip);
    CGFloat opacity = a == ProtectOnly ? .14 : (darkUI() ? .27 : .23);
    NSGradient *tint = [[NSGradient alloc] initWithStartingColor:[ink colorWithAlphaComponent:opacity]
                                                     endingColor:[ink colorWithAlphaComponent:opacity * .55]];
    [tint drawInRect:strip angle:(CGFloat[]){0, 180, -90, 90}[i]];
    NSShadow *glow = [NSShadow new];
    glow.shadowColor = [ink colorWithAlphaComponent:.8];
    glow.shadowBlurRadius = 12;
    glow.shadowOffset = NSZeroSize;
    [glow set];
    strokePath(rim, [ink colorWithAlphaComponent:.87], 2.1);
    [NSGraphicsContext restoreGraphicsState];
    if (thickness < 13)
        return;
    NSPoint mid = NSMakePoint(NSMidX(strip), NSMidY(strip));
    [self drawFunction:a at:mid size:fmin(21, thickness * .62) color:ink];
    if (a == ProtectOnly || thickness < 18 || (vertical ? NSHeight(strip) : NSWidth(strip)) < 96)
        return;
    CGFloat spread = vertical ? 49 : MIN(50, NSWidth(strip) / 3);
    for (int sign = -1; sign <= 1; sign += 2) {
        NSString *symbol = vertical ? (sign == 1 ? @"chevron.up" : @"chevron.down")
                                    : (sign == 1 ? @"chevron.right" : @"chevron.left");
        drawSymbol(
            symbol,
            NSMakePoint(mid.x + (vertical ? 0 : sign * spread), mid.y + (vertical ? sign * spread : 0)), 12,
            ink);
    }
}
- (void)drawFunction:(EdgeAction)a at:(NSPoint)pt size:(CGFloat)size color:(NSColor *)ink {
    drawSymbol(actionSymbol(a), pt, size, ink);
}
- (void)drawRect:(NSRect)dirty {
    NSRect b = NSInsetRect(self.bounds, 14, 14);
    NSBezierPath *outer = rounded(NSInsetRect(b, -2, -2), 29);
    shadowedFill(outer, tone(0x0e1015, 0xb1bac6), 10, -5, darkUI() ? .55 : .24);
    strokePath(outer, tone(0x48515b, 0xa9b3be), .8);
    NSBezierPath *rim = rounded(b, 27);
    wash(rim, tone(0x232a34, 0xf2f5f9), tone(0x181e26, 0xe1e6ee));
    [NSGraphicsContext saveGraphicsState];
    [rim addClip];
    PadState *ctx = &pads[_kind];
    Margins margin = ctx->margin;
    CGFloat w = NSWidth(b), h = NSHeight(b), left = w * margin.left, right = w * margin.right;
    CGFloat bottom = h * margin.bottom, top = h * margin.top;
    strokePath(rim, [NSColor.whiteColor colorWithAlphaComponent:darkUI() ? .30 : .88], 1.8);
    [self drawStrip:NSMakeRect(b.origin.x, b.origin.y, left, h) edge:LeftSide rim:rim];
    [self drawStrip:NSMakeRect(NSMaxX(b) - right, b.origin.y, right, h) edge:RightSide rim:rim];
    [self drawStrip:NSMakeRect(b.origin.x + left, NSMaxY(b) - top, w - left - right, top)
               edge:TopSide
                rim:rim];
    [self drawStrip:NSMakeRect(b.origin.x + left, b.origin.y, w - left - right, bottom)
               edge:BottomSide
                rim:rim];
    if (self.notice.length) {
        [[tone(0x191e26, 0xf2f4f9) colorWithAlphaComponent:.65] setFill];
        NSRectFillUsingOperation(b, NSCompositingOperationSourceOver);
        NSDictionary *style = @{
            NSFontAttributeName : [NSFont systemFontOfSize:14 weight:NSFontWeightMedium],
            NSForegroundColorAttributeName : NSColor.secondaryLabelColor
        };
        NSSize size = [self.notice sizeWithAttributes:style];
        [self.notice
               drawAtPoint:NSMakePoint(round(NSMidX(b) - size.width / 2), round(NSMidY(b) - size.height / 2))
            withAttributes:style];
        [NSGraphicsContext restoreGraphicsState];
        return;
    }
    Contacts c = currentContacts(ctx, now());
    BOOL ignorePalm = interior(c) > 0 && !(ctx->drag.active && dragOutside(ctx, c));
    for (int i = 0; i < c.count; i++) {
        CGPoint p = c.p[i];
        CGFloat x = b.origin.x + w * p.x, y = b.origin.y + h * p.y;
        BOOL outside = atEdge(&c, i);
        BOOL ignored = outside && ignorePalm;
        CGFloat d = ignored ? 6 : 11;
        NSBezierPath *dot = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(x - d, y - d, 2 * d, 2 * d)];
        NSColor *ink = outside ? NSColor.systemOrangeColor : tone(0xe8f5ff, 0x566c84);
        if (!ignored) {
            [[[NSGradient alloc] initWithColors:@[
                [ink colorWithAlphaComponent:.69], [ink colorWithAlphaComponent:.23],
                [ink colorWithAlphaComponent:.4]
            ]] drawInBezierPath:dot angle:-66];
        }
        strokePath(dot, [ink colorWithAlphaComponent:.77], 1);
    }
    [NSGraphicsContext restoreGraphicsState];
}
@end
