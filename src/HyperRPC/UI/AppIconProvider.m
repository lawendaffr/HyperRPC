#import "AppIconProvider.h"

@implementation HRAppIconProvider

+ (NSImage *)loadMenuBarIcon {
    NSBundle *bundle = [NSBundle mainBundle];

    // Load Retina-aware menubar.png / menubar@2x.png from bundle resources
    NSImage *img = [bundle imageForResource:@"menubar"];
    if (img) {
        NSImage *sized = [img copy];
        sized.size = NSMakeSize(18.0, 18.0);
        sized.template = NO;
        return sized;
    }

    // Fallback: load full app icon scaled down cleanly
    NSImage *appIcon = [self loadAppIcon];
    if (appIcon) {
        NSImage *sized = [appIcon copy];
        sized.size = NSMakeSize(18.0, 18.0);
        sized.template = NO;
        return sized;
    }

    // Programmatic vector fallback (rounded squircle with "H")
    return [self drawFallbackMenuBarIcon];
}

+ (NSImage *)loadAppIcon {
    NSBundle *bundle = [NSBundle mainBundle];
    NSImage *img = [bundle imageForResource:@"HyperRPC"];
    if (img) {
        return img;
    }
    img = [bundle imageForResource:@"hyperrpc"];
    if (img) {
        return img;
    }
    if (NSApp.applicationIconImage) {
        return NSApp.applicationIconImage;
    }
    return [self drawFallbackMenuBarIcon];
}

+ (NSImage *)drawFallbackMenuBarIcon {
    NSImage *img = [NSImage imageWithSize:NSMakeSize(18.0, 18.0) flipped:NO drawingHandler:^BOOL(NSRect dstRect) {
        NSBezierPath *bg = [NSBezierPath bezierPathWithRoundedRect:NSInsetRect(dstRect, 1.0, 1.0) xRadius:4.0 yRadius:4.0];
        [[NSColor colorWithCalibratedRed:0.42 green:0.39 blue:0.96 alpha:1.0] setFill];
        [bg fill];

        NSDictionary *attrs = @{
            NSFontAttributeName: [NSFont boldSystemFontOfSize:11.5],
            NSForegroundColorAttributeName: [NSColor whiteColor],
        };
        NSSize textSize = [@"H" sizeWithAttributes:attrs];
        NSPoint pt = NSMakePoint((dstRect.size.width - textSize.width) / 2.0,
                                 (dstRect.size.height - textSize.height) / 2.0);
        [@"H" drawAtPoint:pt withAttributes:attrs];
        return YES;
    }];
    img.template = NO;
    return img;
}

@end
