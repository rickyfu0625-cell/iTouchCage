// 20 x 18 pt monochrome template. AppKit chooses the menu bar tint.
static void drawMark(NSColor *ink) {
    [ink setStroke];
    [ink setFill];
    NSBezierPath *p = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(1.25, 2.25, 17.5, 13.5)
                                                      xRadius:3.1
                                                      yRadius:3.1];
    p.lineWidth = 1.5;
    [p stroke];
    for (int i = 0; i < 2; i++) {
        CGFloat x = i ? 15 : 3.5;
        [[NSBezierPath bezierPathWithRoundedRect:NSMakeRect(x, 5.5, 1.5, 7) xRadius:.75 yRadius:.75] fill];
    }
    NSBezierPath *touch = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(8.5, 7.5, 3, 3)];
    [touch fill];
}
static NSImage *menuMark(void) {
    NSImage *im = [NSImage imageWithSize:NSMakeSize(20, 18)
                                 flipped:NO
                          drawingHandler:^BOOL(NSRect rect) {
                              drawMark(NSColor.blackColor);
                              return YES;
                          }];
    im.template = YES;
    im.accessibilityDescription = @"iTouchCage";
    return im;
}
