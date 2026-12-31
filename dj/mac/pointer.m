// The mouse as a hand on the record. macOS usually passes on only the last of several steps, and the window looks once a
// picture: too few for a scratch. So as long as the record is held every step is asked for and goes to the deck with its time.
#include "dj.h"
#import <Cocoa/Cocoa.h>

static struct { id ear; int deck; double per, x, y; bool spin; NSPoint last; double last_at; } h = {.deck = -1};
static NSPoint g_down;
static bool g_down_is;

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

// From the first moment of the decks on, so that the press that takes the record is known already.
void dj_pointer_open(void) {
    if (h.ear || ![NSThread isMainThread]) return;
    // The button may be let go where nobody tells us.
    [NSNotificationCenter.defaultCenter addObserverForName:NSApplicationDidResignActiveNotification object:nil queue:nil usingBlock:^(NSNotification *n) { (void)n; g_down_is = false; dj_pointer_free(); }];
    h.ear = [NSEvent addLocalMonitorForEventsMatchingMask:NSEventMaskLeftMouseDown | NSEventMaskLeftMouseDragged | NSEventMaskLeftMouseUp handler:^NSEvent *(NSEvent *e) {
        if (e.type == NSEventTypeLeftMouseDown) { g_down = place(e); g_down_is = true; return e; }
        if (h.deck >= 0) moved(place(e), e.timestamp);
        else g_down = place(e); // held, and the decks don't know it yet
        if (e.type == NSEventTypeLeftMouseUp) { g_down_is = false; dj_pointer_free(); }
        return e;
    }];
}

static void hold(int32_t deck, double per, bool spin, double x, double y) {
    if (deck < 0 || deck > 1) return;
    if (![NSThread isMainThread]) return;
    dj_pointer_open();
    // Let go before we heard of it.
    if (!g_down_is) return;
    h.deck = deck; h.per = per; h.spin = spin; h.x = x; h.y = y; h.last = g_down;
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
