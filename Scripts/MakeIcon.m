#import <Cocoa/Cocoa.h>
// Build each native icon size from the original artwork, in a standard colour space.
static BOOL writeIcon(NSImage *source, int size, NSString *file) {
    NSBitmapImageRep *rep = [[NSBitmapImageRep alloc] initWithBitmapDataPlanes:NULL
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
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithBitmapImageRep:rep];
    NSGraphicsContext.currentContext.imageInterpolation = NSImageInterpolationHigh;
    [source drawInRect:NSMakeRect(0, 0, size, size)
              fromRect:NSZeroRect
             operation:NSCompositingOperationCopy
              fraction:1];
    [NSGraphicsContext restoreGraphicsState];
    NSBitmapImageRep *srgb = [rep bitmapImageRepByConvertingToColorSpace:NSColorSpace.sRGBColorSpace
                                                         renderingIntent:NSColorRenderingIntentDefault];
    return [[srgb representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file
                                                                                    atomically:YES];
}
int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2)
            return 1;
        NSImage *art = [[NSImage alloc] initWithContentsOfFile:[NSString stringWithUTF8String:argv[1]]];
        if (!art || art.size.width != art.size.height)
            return 2;
        for (int i = 16; i <= 512; i *= 2) {
            if (i == 64)
                continue;
            for (int k = 1; k <= 2; k++) {
                NSString *path = [NSString
                    stringWithFormat:@"iTouchCage.iconset/icon_%dx%d%@.png", i, i, k == 1 ? @"" : @"@2x"];
                if (!writeIcon(art, i * k, path))
                    return 3;
            }
        }
    }
    return 0;
}
