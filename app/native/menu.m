#import "menu.h"

/// The program in the menu bar has no place in the Dock, whatever a window asks for.
@interface StokerMenu : NSApplication <NSApplicationDelegate>
@end
@implementation StokerMenu
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)policy { return [super setActivationPolicy:NSApplicationActivationPolicyAccessory]; }
@end

enum { FINE, WAITS, BROKEN };

static NSStatusItem *item;
static NSString *shown;
static int event;

void stoker_menu_tell(int what) {
    event = what;
    // Ends the wait for something to happen.
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

@interface StokerItem : NSObject
@end
@implementation StokerItem
- (void)press:(id)sender { stoker_menu_tell(PRESSED); }
@end

/// Puts Stoker in the menu bar.
void stoker_menu_start(void) {
    static StokerItem *target;
    [StokerMenu sharedApplication];
    target = [StokerItem new];
    item = [NSStatusBar.systemStatusBar statusItemWithLength:NSVariableStatusItemLength];
    item.button.target = target;
    item.button.action = @selector(press:);
    [item.button sendActionOn:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown];
    item.button.imagePosition = NSImageLeading;
    // A click on the item itself is in this program, so it is none of these.
    [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown handler:^(NSEvent *e) { stoker_menu_tell(ELSEWHERE); }];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil usingBlock:^(NSNotification *n) { stoker_menu_tell(ELSEWHERE); }];
}

/// The furnace of the app's icon: bars at rest, a fire while jobs run. A colour says that something is wrong; without one it takes the menu bar's.
static NSImage *furnace(bool lit, int alarm) {
    NSImage *image = [NSImage imageWithSize:NSMakeSize(17, 18) flipped:NO drawingHandler:^BOOL(NSRect r) {
        bool dark = [[NSAppearance.currentDrawingAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameDarkAqua];
        NSColor *yellow = dark ? NSColor.systemYellowColor : [NSColor colorWithSRGBRed:0.78 green:0.52 blue:0 alpha:1];
        [alarm == BROKEN ? NSColor.systemRedColor : alarm == WAITS ? yellow : NSColor.blackColor set];
        NSBezierPath *body = [NSBezierPath bezierPath];
        [body moveToPoint:NSMakePoint(1.5, 9.5)];
        [body appendBezierPathWithArcWithCenter:NSMakePoint(8.5, 9.5) radius:7 startAngle:180 endAngle:0 clockwise:YES];
        [body appendBezierPathWithArcFromPoint:NSMakePoint(15.5, 1.5) toPoint:NSMakePoint(8.5, 1.5) radius:2];
        [body appendBezierPathWithArcFromPoint:NSMakePoint(1.5, 1.5) toPoint:NSMakePoint(1.5, 9.5) radius:2];
        [body closePath];
        body.lineWidth = 1.5;
        [body stroke];
        if (lit) {
            NSBezierPath *fire = [NSBezierPath bezierPath];
            [fire moveToPoint:NSMakePoint(8.5, 3.5)];
            [fire curveToPoint:NSMakePoint(4.5, 7.3) controlPoint1:NSMakePoint(6.2, 3.5) controlPoint2:NSMakePoint(4.5, 5)];
            [fire curveToPoint:NSMakePoint(6, 10.8) controlPoint1:NSMakePoint(4.5, 8.8) controlPoint2:NSMakePoint(5.2, 9.9)];
            [fire curveToPoint:NSMakePoint(7.1, 9) controlPoint1:NSMakePoint(6.1, 10) controlPoint2:NSMakePoint(6.5, 9.4)];
            [fire curveToPoint:NSMakePoint(8.9, 14.2) controlPoint1:NSMakePoint(7.2, 11.2) controlPoint2:NSMakePoint(7.7, 13)];
            [fire curveToPoint:NSMakePoint(12.5, 7.3) controlPoint1:NSMakePoint(9.3, 11.8) controlPoint2:NSMakePoint(12.5, 10.2)];
            [fire curveToPoint:NSMakePoint(8.5, 3.5) controlPoint1:NSMakePoint(12.5, 5) controlPoint2:NSMakePoint(10.8, 3.5)];
            [fire fill];
        } else {
            [body addClip];
            for (int i = 0; i < 3; i++) NSRectFill(NSMakeRect(4.75 + i * 3, 0, 1.5, 18));
        }
        return YES;
    }];
    image.template = alarm == FINE;
    return image;
}

/// Shows the furnace, with a number beside it if there is something to count. `about` is read aloud and shown on hover.
void stoker_menu_show(int lit, int alarm, const char *number, size_t number_length, const char *about, size_t about_length) {
    NSString *(^text)(const char *, size_t) = ^(const char *s, size_t n) { return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] ?: @""; };
    NSString *count = text(number, number_length), *said = text(about, about_length);
    NSString *all = [NSString stringWithFormat:@"%d %d %@ %@", lit, alarm, count, said];
    if ([all isEqualToString:shown]) return;
    shown = all;
    item.button.image = furnace(lit, alarm);
    item.button.image.accessibilityDescription = said;
    item.button.title = count;
    item.button.toolTip = said;
}

void stoker_menu_mark(bool open) { [item.button highlight:open]; }

void stoker_menu_place(NSPoint *hangs, NSRect *screen) {
    NSWindow *bar = item.button.window;
    NSRect at = [bar convertRectToScreen:[item.button convertRect:item.button.bounds toView:nil]];
    *screen = (bar.screen ?: NSScreen.mainScreen).visibleFrame;
    *hangs = NSMakePoint(NSMidX(at), MIN(NSMinY(at), NSMaxY(*screen)));
}

/// Waits until something happens, but no longer than `ms`, and answers what.
int stoker_menu_wait(uint32_t ms) {
    NSDate *until = [NSDate dateWithTimeIntervalSinceNow:ms / 1000.0];
    while (event == NOTHING) {
        @autoreleasepool {
            NSEvent *e = [NSApp nextEventMatchingMask:NSEventMaskAny untilDate:until inMode:NSDefaultRunLoopMode dequeue:YES];
            if (!e) break;
            [NSApp sendEvent:e];
        }
    }
    int what = event;
    event = NOTHING;
    return what;
}

int stoker_menu_light(void) {
    return [[NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameAqua];
}

int stoker_menu_still(void) {
    if (NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion) return 1;
    for (NSWindow *w in NSApp.windows) if (w.isVisible && (w.occlusionState & NSWindowOcclusionStateVisible)) return 0;
    return 1;
}
