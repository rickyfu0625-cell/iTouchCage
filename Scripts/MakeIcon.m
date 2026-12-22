#import <Cocoa/Cocoa.h>
#import "Mark.h"
static NSColor *color(double r, double g, double b) {
    return [NSColor colorWithSRGBRed:r green:g blue:b alpha:1];
}
static void make(int size, NSString *file) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:nil
                                                                    pixelsWide:size
                                                                    pixelsHigh:size
                                                                 bitsPerSample:8
                                                               samplesPerPixel:4
                                                                      hasAlpha:YES
                                                                      isPlanar:NO
                                                                colorSpaceName:NSDeviceRGBColorSpace
                                                                   bytesPerRow:0
                                                                  bitsPerPixel:0];
    [NSGraphicsContext saveGraphicsState];
    [NSGraphicsContext setCurrentContext:[NSGraphicsContext graphicsContextWithBitmapImageRep:rep]];
    NSAffineTransform *tf = [NSAffineTransform transform];
    [tf scaleBy:size / 1024.];
    [tf concat];
    NSBezierPath *rect = [NSBezierPath bezierPathWithRoundedRect:NSMakeRect(96, 96, 832, 832)
                                                         xRadius:190
                                                         yRadius:190];
    [NSGraphicsContext saveGraphicsState];
    NSShadow *sh = [NSShadow new];
    sh.shadowBlurRadius = 28;
    sh.shadowOffset = NSMakeSize(0, -14);
    sh.shadowColor = [NSColor colorWithWhite:0 alpha:.26];
    [sh set];
    [rect fill];
    [NSGraphicsContext restoreGraphicsState];
    NSGradient *g = [[NSGradient alloc]
        initWithColors:@[ color(.17, .78, .78), color(.06, .45, .63), color(.045, .19, .36) ]];
    [g drawInBezierPath:rect angle:-60];
    [[NSColor colorWithWhite:1 alpha:.25] setStroke];
    rect.lineWidth = 5;
    [rect stroke];
    tf = [NSAffineTransform transform];
    [tf translateXBy:192 yBy:224];
    [tf scaleBy:32];
    [tf concat];
    drawMark(NSColor.whiteColor);
    [NSGraphicsContext restoreGraphicsState];
    if (![[rep representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file
                                                                                 atomically:YES])
        abort();
}
int main() {
    @autoreleasepool {
        for (int i = 16; i <= 512; i *= 2) {
            if (i == 64)
                continue;
            for (int k = 1; k <= 2; k++)
                make(i * k, [NSString stringWithFormat:@"iTouchCage.iconset/icon_%dx%d%@.png", i, i,
                                                       k == 1 ? @"" : @"@2x"]);
        }
    }
    return 0;
}
