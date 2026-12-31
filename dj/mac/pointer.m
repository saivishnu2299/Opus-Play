// The mouse as a hand on the record. macOS usually passes on only the last of several steps, and the window looks once a
// picture: too few for a scratch. So as long as the record is held every step is asked for and goes to the deck with its time.
#include "dj.h"
#import <Cocoa/Cocoa.h>

static struct { id ear; int deck; double per, x, y; bool spin; NSPoint last; double last_at; } h = {.deck = -1};
static NSPoint g_down;
static double g_down_at;

static NSPoint place(NSEvent *e) {
    NSPoint p = e.locationInWindow;
    if (e.window) p.y = e.window.contentView.bounds.size.height - p.y;
    return p;
}

static void moved(NSPoint p, double at) {
    double by;
    if (h.spin) {
        double a = atan2(h.last.y - h.y, h.last.x - h.x), b = atan2(p.y - h.y, p.x - h.x), d = b - a;
        if (d > M_PI) d -= 2 * M_PI;
        if (d < -M_PI) d += 2 * M_PI;
        by = d / (2 * M_PI) * h.per;
    } else by = (h.last.x - p.x) * h.per; // the sound sticks to the hand
    h.last = p;
    if (by != 0) dj_scratch(h.deck, (uint64_t)(at * 1e9), by);
}

static void begin(void) {
    if (h.ear) return;
    h.ear = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp handler:^NSEvent *(NSEvent *e) {
        if (e.type == NSEventTypeLeftMouseDown) { g_down = place(e); g_down_at = e.timestamp; }
        else if (h.deck >= 0) {
            moved(place(e), e.timestamp);
            if (e.type == NSEventTypeLeftMouseUp) dj_pointer_free();
        }
        return e;
    }];
}

static void hold(int32_t deck, double per, bool spin, double x, double y) {
    if (deck < 0 || deck > 1) return;
    if (![NSThread isMainThread]) return;
    begin();
    // Let go before we heard of it.
    if (!([NSEvent pressedMouseButtons] & 1)) return;
    h.deck = deck; h.per = per; h.spin = spin; h.x = x; h.y = y; h.last = g_down;
    if (!g_down_at) { NSWindow *w = NSApp.keyWindow; if (w) { h.last = w.mouseLocationOutsideOfEventStream; h.last.y = w.contentView.bounds.size.height - h.last.y; } }
    NSEvent.mouseCoalescingEnabled = NO;
    dj_do(deck, DJ_TOUCH, 1, 0);
}

void dj_pointer_hold(int32_t deck, double per) { hold(deck, per, false, 0, 0); }
void dj_pointer_spin(int32_t deck, double x, double y, double per) { hold(deck, per, true, x, y); }

void dj_pointer_free(void) {
    if (h.deck < 0) return;
    dj_do(h.deck, DJ_TOUCH, 0, 0);
    h.deck = -1;
    NSEvent.mouseCoalescingEnabled = YES;
}

int32_t dj_pointer_held(void) { return h.deck; }
