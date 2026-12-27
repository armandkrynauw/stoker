#import <AppKit/AppKit.h>

/// The program in the menu bar has no place in the Dock, whatever a window asks for.
@interface StokerMenu : NSApplication <NSApplicationDelegate>
@end
@implementation StokerMenu
- (BOOL)setActivationPolicy:(NSApplicationActivationPolicy)policy { return [super setActivationPolicy:NSApplicationActivationPolicyAccessory]; }
@end

enum { NOTHING, PRESSED, ELSEWHERE };

static NSStatusItem *item;
static NSString *shown;
static int event;

static void tell(int what) {
    event = what;
    // Ends the wait for something to happen.
    [NSApp postEvent:[NSEvent otherEventWithType:NSEventTypeApplicationDefined location:NSZeroPoint modifierFlags:0 timestamp:0 windowNumber:0 context:nil subtype:0 data1:0 data2:0] atStart:NO];
}

@interface StokerItem : NSObject
@end
@implementation StokerItem
- (void)press:(id)sender { tell(PRESSED); }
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
    [NSEvent addGlobalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskRightMouseDown handler:^(NSEvent *e) { tell(ELSEWHERE); }];
    [NSWorkspace.sharedWorkspace.notificationCenter addObserverForName:NSWorkspaceDidActivateApplicationNotification object:nil queue:nil usingBlock:^(NSNotification *n) { tell(ELSEWHERE); }];
}

/// Shows a symbol, with a number beside it if there is something to count. `about` is read aloud and shown on hover.
void stoker_menu_show(const char *symbol, size_t symbol_length, const char *number, size_t number_length, const char *about, size_t about_length) {
    NSString *(^text)(const char *, size_t) = ^(const char *s, size_t n) { return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] ?: @""; };
    NSString *name = text(symbol, symbol_length), *count = text(number, number_length), *said = text(about, about_length);
    NSString *all = [@[name, count, said] componentsJoinedByString:@"\n"];
    if ([all isEqualToString:shown]) return;
    shown = all;
    item.button.image = [NSImage imageWithSystemSymbolName:name accessibilityDescription:said];
    item.button.title = count;
    item.button.toolTip = said;
}

/// Marks the item while its panel is open.
void stoker_menu_open(int open) { [item.button highlight:open != 0]; }

/// What was clicked since the last call, with the middle and the bottom of the item, and the left and right edge of its screen.
int stoker_menu_next(float *place, size_t count) {
    int what = event;
    event = NOTHING;
    if (count < 4 || !item.button.window) return what;
    NSRect at = [item.button.window convertRectToScreen:[item.button convertRect:item.button.bounds toView:nil]];
    NSRect screen = (item.button.window.screen ?: NSScreen.mainScreen).visibleFrame;
    place[0] = NSMidX(at);
    place[1] = MIN(NSMinY(at), NSMaxY(screen));
    place[2] = NSMinX(screen);
    place[3] = NSMaxX(screen);
    return what;
}

int stoker_menu_light(void) {
    return [[NSApp.effectiveAppearance bestMatchFromAppearancesWithNames:@[NSAppearanceNameAqua, NSAppearanceNameDarkAqua]] isEqualToString:NSAppearanceNameAqua];
}
