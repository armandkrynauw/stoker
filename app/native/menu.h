#import <AppKit/AppKit.h>
#include <stdbool.h>

/// What happened: nothing, a click on the icon, or something that closes the panel. From `ACTS` on it is what was pressed in the panel.
enum { NOTHING, PRESSED, ELSEWHERE, ACTS = 10 };

/// Has the wait for something to happen end with `what`.
void stoker_menu_tell(int what);
/// Marks the icon while its panel is open.
void stoker_menu_mark(bool open);
/// Where a panel hangs from the icon, and the part of that screen it may use.
void stoker_menu_place(NSPoint *hangs, NSRect *screen);
