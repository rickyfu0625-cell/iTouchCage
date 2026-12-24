// Monochrome reduction of the two coloured edge brackets in the app icon.
static NSImage *menuMark(void) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(19, 18)
                                    flipped:NO
                             drawingHandler:^BOOL(NSRect bounds) {
                                 [NSColor.blackColor setStroke];
                                 for (int i = 0; i < 2; i++) {
                                     CGFloat x = i ? 17.3 : 1.7, dir = i ? -1 : 1;
                                     NSBezierPath *path = [NSBezierPath bezierPath];
                                     path.lineWidth = 2.0;
                                     path.lineCapStyle = NSLineCapStyleRound;
                                     [path moveToPoint:NSMakePoint(x + dir * 5.3, 16.1)];
                                     [path lineToPoint:NSMakePoint(x + dir * 3.6, 16.1)];
                                     [path curveToPoint:NSMakePoint(x, 12.5)
                                          controlPoint1:NSMakePoint(x + dir * 1.5, 16.1)
                                          controlPoint2:NSMakePoint(x, 14.6)];
                                     [path lineToPoint:NSMakePoint(x, 5.5)];
                                     [path curveToPoint:NSMakePoint(x + dir * 3.6, 1.9)
                                          controlPoint1:NSMakePoint(x, 3.4)
                                          controlPoint2:NSMakePoint(x + dir * 1.5, 1.9)];
                                     [path lineToPoint:NSMakePoint(x + dir * 5.3, 1.9)];
                                     [path stroke];
                                 }
                                 return YES;
                             }];
    image.template = YES;
    image.accessibilityDescription = @"iTouchCage";
    return image;
}
