#import "menu.h"

// The panel paints itself into a picture. If a layer drew it, macOS would use the GPU, and that takes over 100 MB for as long as something is drawn every second.

static const CGFloat WIDTH = 320, EDGE = 12, GAP = 8, METER = 76, LINE = 34, FOOT = 28, ROUND = 10;

/// A colour from Blood: red, green, blue and alpha, all linear.
static NSColor *ink(NSArray<NSNumber *> *c) {
    CGFloat parts[4];
    for (int i = 0; i < 4; i++) parts[i] = c[i].doubleValue;
    static NSColorSpace *linear;
    if (!linear) {
        CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceExtendedLinearSRGB);
        linear = [[NSColorSpace alloc] initWithCGColorSpace:space];
        CGColorSpaceRelease(space);
    }
    return [NSColor colorWithColorSpace:linear components:parts count:4];
}

/// `share` of one colour over another, mixed as light so that a thin fill shows on a dark card.
static NSColor *over(NSArray<NSNumber *> *under, NSArray<NSNumber *> *top, double share) {
    NSMutableArray *c = [NSMutableArray array];
    for (int i = 0; i < 3; i++) [c addObject:@(under[i].doubleValue * (1 - share) + top[i].doubleValue * share)];
    return ink([c arrayByAddingObject:@1]);
}

static NSDictionary *style(CGFloat size, NSFontWeight weight, NSColor *color, NSTextAlignment side, bool wraps) {
    NSMutableParagraphStyle *p = [NSMutableParagraphStyle new];
    p.alignment = side;
    p.lineBreakMode = wraps ? NSLineBreakByWordWrapping : NSLineBreakByTruncatingTail;
    return @{NSFontAttributeName: [NSFont systemFontOfSize:size weight:weight], NSForegroundColorAttributeName: color, NSParagraphStyleAttributeName: p};
}

/// One line of text, in the middle of `box`.
static void say(NSString *text, NSRect box, NSDictionary *how) {
    CGFloat h = ceil([text sizeWithAttributes:how].height);
    [text drawInRect:NSMakeRect(NSMinX(box), round(NSMidY(box) - h / 2), NSWidth(box), h) withAttributes:how];
}

static void symbol(NSString *name, NSPoint middle, CGFloat size, NSFontWeight weight, NSColor *color) {
    NSImageSymbolConfiguration *how = [[NSImageSymbolConfiguration configurationWithPointSize:size weight:weight] configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[color]]];
    NSImage *image = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:how];
    NSSize s = image.size;
    [image drawInRect:NSMakeRect(middle.x - s.width / 2, middle.y - s.height / 2, s.width, s.height) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:1 respectFlipped:YES hints:nil];
}

static NSBezierPath *rounded(NSRect r, CGFloat radius) { return [NSBezierPath bezierPathWithRoundedRect:r xRadius:radius yRadius:radius]; }

/// A button, or a row that opens a job. `said` is what Blood says about it. The panel paints it.
@interface StokerPress : NSView
@property (nonatomic) NSDictionary *said, *inks;
@property (nonatomic) bool row;
@end
@implementation StokerPress { bool hot; }
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { return YES; }
// The keyboard moves here with Tab. A click does not, so it leaves no ring behind.
- (BOOL)acceptsFirstResponder { return NSApp.currentEvent.type != NSEventTypeLeftMouseDown; }
- (BOOL)canBecomeKeyView { return YES; }
- (void)press { stoker_menu_tell(ACTS + [self.said[@"act"] intValue]); }
- (void)mouseDown:(NSEvent *)e {}
- (void)mouseUp:(NSEvent *)e { if (NSPointInRect([self convertPoint:e.locationInWindow fromView:nil], self.bounds)) [self press]; }
- (void)keyDown:(NSEvent *)e {
    if ([@[@" ", @"\r", @"\x03"] containsObject:e.charactersIgnoringModifiers]) [self press]; else [super keyDown:e];
}
- (void)updateTrackingAreas {
    [super updateTrackingAreas];
    for (NSTrackingArea *a in self.trackingAreas) [self removeTrackingArea:a];
    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:self.bounds options:NSTrackingMouseEnteredAndExited | NSTrackingActiveAlways owner:self userInfo:nil]];
}
- (void)mouseEntered:(NSEvent *)e { hot = true; self.superview.needsDisplay = YES; }
- (void)mouseExited:(NSEvent *)e { hot = false; self.superview.needsDisplay = YES; }
- (BOOL)becomeFirstResponder { self.superview.needsDisplay = YES; return YES; }
- (BOOL)resignFirstResponder { self.superview.needsDisplay = YES; return YES; }
- (NSFocusRingType)focusRingType { return NSFocusRingTypeNone; }
- (BOOL)isAccessibilityElement { return YES; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
- (NSString *)accessibilityLabel { return self.row ? [NSString stringWithFormat:@"%@ %@", self.said[@"name"], self.said[@"side"]] : self.said[@"name"]; }
- (BOOL)accessibilityPerformPress { [self press]; return YES; }
- (void)paint {
    NSRect b = self.bounds;
    NSColor *text = ink(self.inks[@"text"]), *soft = ink(self.inks[@"soft"]);
    if (!self.row) {
        [ink(self.inks[hot ? @"hover" : @"raised"]) set];
        [rounded(b, 7) fill];
        say(self.said[@"name"], b, style(12.5, NSFontWeightMedium, text, NSTextAlignmentCenter, false));
        [self paintRing];
        return;
    }
    if (hot) { [ink(self.inks[@"raised"]) set]; NSRectFill(b); }
    CGFloat left = EDGE;
    bool job = [self.said[@"icon"] length] > 0;
    if (job) { symbol(self.said[@"icon"], NSMakePoint(left + 6, NSMidY(b)), 9, NSFontWeightMedium, ink(self.said[@"ink"])); left += 22; }
    CGFloat side = job ? 60 : 0, end = NSMaxX(b) - EDGE - 19;
    say(self.said[@"name"], NSMakeRect(left, 0, end - side - 10 - left, NSHeight(b)), style(12.5, job ? NSFontWeightMedium : NSFontWeightRegular, job ? text : soft, NSTextAlignmentLeft, false));
    if (job) say(self.said[@"side"], NSMakeRect(end - side, 0, side, NSHeight(b)), style(12.5, NSFontWeightRegular, soft, NSTextAlignmentRight, false));
    symbol(@"chevron.right", NSMakePoint(NSMaxX(b) - EDGE - 4.5, NSMidY(b)), 9, NSFontWeightMedium, soft);
    [self paintRing];
}
- (void)paintRing {
    if (!self.window || self.window.firstResponder != self) return;
    NSBezierPath *ring = rounded(NSInsetRect(self.bounds, self.row ? 5 : 1, self.row ? 5 : 1), self.row ? 4 : 6);
    ring.lineWidth = 2;
    [NSColor.keyboardFocusIndicatorColor set];
    [ring stroke];
}
@end

/// The whole panel. What can be pressed lies on it as views of their own.
@interface StokerPanel : NSView
- (void)show:(NSDictionary *)said;
@end
@implementation StokerPanel {
    NSDictionary *now;
    NSMutableDictionary<NSString *, StokerPress *> *presses;
    CGFloat noticeEnd, metersEnd, linesEnd;
}
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)canBecomeKeyView { return NO; }
- (void)keyDown:(NSEvent *)e { if (e.keyCode == 53) stoker_menu_tell(ELSEWHERE); else [super keyDown:e]; }

- (NSDictionary *)about { return style(12, NSFontWeightRegular, ink(now[@"inks"][@"soft"]), NSTextAlignmentLeft, true); }

/// Puts a button or row at `r`, and keeps the one that was there, with the pointer or the keyboard on it.
- (void)place:(NSDictionary *)said key:(NSString *)key at:(NSRect)r row:(bool)row in:(NSMutableSet *)used {
    StokerPress *p = presses[key];
    if (!p) { p = [StokerPress new]; presses[key] = p; [self addSubview:p]; }
    p.said = said;
    p.inks = now[@"inks"];
    p.row = row;
    p.frame = r;
    [used addObject:key];
}

- (CGFloat)widthOf:(NSDictionary *)button { return ceil([button[@"name"] sizeWithAttributes:style(12.5, NSFontWeightMedium, NSColor.blackColor, NSTextAlignmentLeft, false)].width) + 22; }

- (void)show:(NSDictionary *)said {
    now = said;
    if (!presses) presses = [NSMutableDictionary dictionary];
    NSMutableSet *used = [NSMutableSet set];
    CGFloat y = EDGE, inside = WIDTH - EDGE * 2;
    NSDictionary *notice = [now[@"notice"] firstObject];
    if (notice) {
        CGFloat text = ceil([notice[@"text"] boundingRectWithSize:NSMakeSize(inside - EDGE * 2, 200) options:NSStringDrawingUsesLineFragmentOrigin attributes:self.about].size.height);
        y += EDGE + 21 + text;
        NSDictionary *fix = [notice[@"fix"] firstObject];
        if (fix) { [self place:fix key:@"fix" at:NSMakeRect(EDGE * 2, y + 7, [self widthOf:fix], FOOT) row:false in:used]; y += 7 + FOOT; }
        y += EDGE;
        noticeEnd = y;
        y += EDGE;
    }
    y += METER;
    metersEnd = y;
    y += EDGE;
    NSArray *lines = now[@"lines"];
    for (NSUInteger i = 0; i < lines.count; i++) [self place:lines[i] key:[NSString stringWithFormat:@"%lu", i] at:NSMakeRect(EDGE, y + i * LINE, inside, LINE) row:true in:used];
    y += MAX(lines.count, 1) * LINE;
    linesEnd = y;
    y += EDGE;
    NSArray *buttons = now[@"buttons"];
    for (NSUInteger i = 0; i < buttons.count; i++) {
        CGFloat w = [self widthOf:buttons[i]];
        [self place:buttons[i] key:[NSString stringWithFormat:@"button %lu", i] at:NSMakeRect(i == 0 ? EDGE : WIDTH - EDGE - w, y, w, FOOT) row:false in:used];
    }
    for (NSString *key in presses.allKeys) {
        if ([used containsObject:key]) continue;
        if (self.window.firstResponder == presses[key]) [self.window makeFirstResponder:self];
        [presses[key] removeFromSuperview];
        [presses removeObjectForKey:key];
    }
    [self setFrameSize:NSMakeSize(WIDTH, y + FOOT + EDGE)];
    self.needsDisplay = YES;
}

- (void)drawMeter:(NSDictionary *)m in:(NSRect)r {
    NSDictionary *inks = now[@"inks"];
    [NSGraphicsContext saveGraphicsState];
    [rounded(r, ROUND) addClip];
    [ink(inks[@"card"]) set];
    NSRectFill(r);
    NSRect words = NSMakeRect(NSMinX(r) + 16, NSMinY(r) + EDGE, NSWidth(r) - 32, 19);
    say(m[@"name"], words, style(13, NSFontWeightMedium, ink(inks[@"text"]), NSTextAlignmentLeft, false));
    say(m[@"value"], words, style(12.5, NSFontWeightRegular, ink(inks[@"soft"]), NSTextAlignmentRight, false));
    NSArray<NSNumber *> *shares = m[@"shares"];
    if (shares.count > 1) {
        CGFloat h = METER - 48;
        NSBezierPath *edge = [NSBezierPath bezierPath];
        for (NSUInteger i = 0; i < shares.count; i++) {
            NSPoint at = NSMakePoint(NSMinX(r) + NSWidth(r) * i / (shares.count - 1), NSMaxY(r) - 1 - MIN(1, shares[i].doubleValue) * (h - 3));
            if (i == 0) [edge moveToPoint:at]; else [edge lineToPoint:at];
        }
        NSBezierPath *body = [edge copy];
        [body lineToPoint:NSMakePoint(NSMaxX(r), NSMaxY(r))];
        [body lineToPoint:NSMakePoint(NSMinX(r), NSMaxY(r))];
        [over(inks[@"card"], m[@"ink"], 0.13) set];
        [body fill];
        [ink(m[@"ink"]) set];
        edge.lineWidth = 1.5;
        edge.lineJoinStyle = NSLineJoinStyleRound;
        [edge stroke];
    }
    [NSGraphicsContext restoreGraphicsState];
}

- (CGImageRef)newPictureAt:(CGFloat)scale {
    NSSize s = self.bounds.size;
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(NULL, s.width * scale, s.height * scale, 8, 0, space, kCGImageAlphaPremultipliedFirst | kCGBitmapByteOrder32Host);
    CGColorSpaceRelease(space);
    if (!c) return NULL;
    CGContextSetShouldSmoothFonts(c, false);
    // From the top down, as the views are.
    CGContextTranslateCTM(c, 0, s.height * scale);
    CGContextScaleCTM(c, scale, -scale);
    [NSGraphicsContext saveGraphicsState];
    NSGraphicsContext.currentContext = [NSGraphicsContext graphicsContextWithCGContext:c flipped:YES];
    [self paint];
    [rounded(NSMakeRect(EDGE, metersEnd + EDGE, WIDTH - EDGE * 2, linesEnd - metersEnd - EDGE), ROUND) setClip];
    for (StokerPress *p in presses.allValues) if (p.row) [self paint:p];
    [[NSBezierPath bezierPathWithRect:self.bounds] setClip];
    for (StokerPress *p in presses.allValues) if (!p.row) [self paint:p];
    [NSGraphicsContext restoreGraphicsState];
    CGImageRef image = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    return image;
}

- (void)paint:(StokerPress *)p {
    CGContextRef c = NSGraphicsContext.currentContext.CGContext;
    CGContextTranslateCTM(c, NSMinX(p.frame), NSMinY(p.frame));
    [p paint];
    CGContextTranslateCTM(c, -NSMinX(p.frame), -NSMinY(p.frame));
}

- (BOOL)wantsUpdateLayer { return YES; }
- (void)viewDidChangeBackingProperties { self.needsDisplay = YES; }
- (void)updateLayer {
    CGImageRef image = [self newPictureAt:self.window.backingScaleFactor];
    self.layer.contents = (__bridge id)image;
    CGImageRelease(image);
}

- (void)paint {
    NSDictionary *inks = now[@"inks"];
    CGFloat inside = WIDTH - EDGE * 2;
    [ink(inks[@"base"]) set];
    NSRectFill(self.bounds);
    NSDictionary *notice = [now[@"notice"] firstObject];
    if (notice) {
        [ink(inks[@"card"]) set];
        [rounded(NSMakeRect(EDGE, EDGE, inside, noticeEnd - EDGE), ROUND) fill];
        say(notice[@"title"], NSMakeRect(EDGE * 2, EDGE * 2, inside - EDGE * 2, 18), style(12.5, NSFontWeightSemibold, ink(inks[@"text"]), NSTextAlignmentLeft, false));
        [notice[@"text"] drawWithRect:NSMakeRect(EDGE * 2, EDGE * 2 + 21, inside - EDGE * 2, 200) options:NSStringDrawingUsesLineFragmentOrigin attributes:self.about];
    }
    CGFloat w = (inside - GAP) / 2;
    NSArray *meters = now[@"meters"];
    for (NSUInteger i = 0; i < meters.count; i++) [self drawMeter:meters[i] in:NSMakeRect(EDGE + i * (w + GAP), metersEnd - METER, w, METER)];
    NSRect card = NSMakeRect(EDGE, metersEnd + EDGE, inside, linesEnd - metersEnd - EDGE);
    [ink(inks[@"card"]) set];
    [rounded(card, ROUND) fill];
    if ([now[@"lines"] count] == 0) say(@"No job is running", NSInsetRect(card, EDGE, 0), style(12.5, NSFontWeightRegular, ink(inks[@"soft"]), NSTextAlignmentLeft, false));
}
@end

@interface StokerFloat : NSPanel
@end
@implementation StokerFloat
- (BOOL)canBecomeKeyWindow { return YES; }
@end

static StokerFloat *window;
static StokerPanel *panel;
/// The middle of the panel's top edge, and the screen that it is on. They stay, because the icon can move while the panel is open.
static NSPoint hangs;
static NSRect screen;

static NSDictionary *decode(const char *said, size_t length) {
    return [NSJSONSerialization JSONObjectWithData:[NSData dataWithBytes:said length:length] options:0 error:nil];
}

void stoker_menu_panel(const char *said, size_t length) {
    @autoreleasepool {
        NSDictionary *all = length ? decode(said, length) : nil;
        if (!all) {
            [window orderOut:nil];
            window = nil;
            panel = nil;
            stoker_menu_mark(false);
            return;
        }
        bool new = !window;
        if (new) {
            stoker_menu_place(&hangs, &screen);
            window = [[StokerFloat alloc] initWithContentRect:NSMakeRect(0, 0, WIDTH, 100) styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
            window.releasedWhenClosed = NO;
            window.title = @"Stoker";
            window.level = NSFloatingWindowLevel;
            window.hidesOnDeactivate = NO;
            window.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorStationary;
            window.opaque = NO;
            window.backgroundColor = NSColor.clearColor;
            window.hasShadow = YES;
            panel = [StokerPanel new];
            panel.wantsLayer = YES;
            panel.layer.cornerRadius = 14;
            panel.layer.masksToBounds = YES;
        }
        window.appearance = [NSAppearance appearanceNamed:[all[@"light"] boolValue] ? NSAppearanceNameAqua : NSAppearanceNameDarkAqua];
        [panel show:all];
        NSSize size = panel.frame.size;
        if (new) window.contentView = panel;
        CGFloat x = MAX(NSMinX(screen) + 8, MIN(hangs.x - WIDTH / 2, NSMaxX(screen) - WIDTH - 8));
        NSRect at = NSMakeRect(round(x), hangs.y - size.height - 6, WIDTH, size.height);
        if (!NSEqualRects(window.frame, at)) { [window setFrame:at display:YES]; [window invalidateShadow]; }
        [window recalculateKeyViewLoop];
        if (new) {
            [window orderFrontRegardless];
            [window makeKeyWindow];
            [window makeFirstResponder:panel];
            stoker_menu_mark(true);
        }
    }
}

int stoker_menu_picture(const char *said, size_t length, const char *path, size_t path_length) {
    @autoreleasepool {
        NSDictionary *all = decode(said, length);
        if (!all) return 0;
        [NSApplication sharedApplication];
        StokerPanel *p = [StokerPanel new];
        [p show:all];
        CGImageRef image = [p newPictureAt:2];
        if (!image) return 0;
        NSBitmapImageRep *bits = [[NSBitmapImageRep alloc] initWithCGImage:image];
        CGImageRelease(image);
        NSString *file = [[NSString alloc] initWithBytes:path length:path_length encoding:NSUTF8StringEncoding];
        return [[bits representationUsingType:NSBitmapImageFileTypePNG properties:@{}] writeToFile:file atomically:YES];
    }
}
