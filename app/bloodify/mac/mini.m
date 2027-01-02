// The mini player: a small window of its own that stays above everybody's. It is pulled to any size, and its size alone says
// how it is arranged: a row, a card, only the picture, the picture with the rest below it. The picture is the cover or the
// video. Every part has its place in each arrangement (`plan`), and what is seen is a mixture of them, so nothing is ever
// swapped for something else: it goes there.
//
// All that moves is a spring in one table. `place` lays the whole window out from that table and nothing else, so a move
// can be turned round in its middle: it goes on from where it is, with the speed it has. While nothing moves, nothing runs.
// All of it is called on the main thread.
#import <Cocoa/Cocoa.h>
#import <CoreText/CoreText.h>
#import <QuartzCore/QuartzCore.h>
#include <math.h>

extern void bl_say(int32_t what, double value);
extern void bl_wake(void);
extern int32_t bl_still(void);
extern int32_t bl_testing;
extern NSWindow *bl_video_window(void);

// What it says; `mac.blood` reads it.
enum { TOGGLE = 1, NEXT = 2, BEFORE = 3, SEEK = 6, LOUDER = 7, QUIETER = 8,
       CLOSED = 50, VIDEO = 51, MOVED = 52, CAPTIONS = 53, STEP = 54 };

// ---- springs

typedef struct { double at, speed, to, stiff, damp; } Spring;
// `time` is how long it takes about, `rest` 1 comes to rest without going over, less goes a little over.
static void aim(Spring *s, double to, double time, double rest) {
    double w = 2 * M_PI / time;
    s->to = to; s->stiff = w * w; s->damp = 2 * rest * w;
}
static void put(Spring *s, double at) { s->at = s->to = at; s->speed = 0; }
static bool run(Spring *s, double dt, double least) {
    if (s->at == s->to && s->speed == 0) return false;
    for (double left = dt; left > 0; left -= 1 / 960.0) {
        double h = fmin(left, 1 / 960.0);
        s->speed += (s->stiff * (s->to - s->at) - s->damp * s->speed) * h;
        s->at += s->speed * h;
    }
    if (fabs(s->to - s->at) < least && fabs(s->speed) < least * 12) put(s, s->to);
    return true;
}
static double in01(double x) { return fmin(1, fmax(0, x)); }
static double soft(double from, double to, double x) { x = in01((x - from) / (to - from)); return x * x * (3 - 2 * x); }
static double mix(double a, double b, double t) { return a + (b - a) * t; }

// The window's place and size; how much of each arrangement there is, all of them together 1; whether the picture is a cover's
// square or a video's; how far the video shows, the buttons over the picture; the line under the pointer; the cover under
// it; how far the window is there; play turning to pause; our sign over the one that YouTube draws.
enum { X, Y, W, H, ROW, CARD, FULL, FOOT, TALL, SHAPE, SEEN, HOT, VEIN, OVER, HERE, PLAYS, SIGN, SPRINGS };
// Only what one needs without the app: the rest is there.
enum { B_BEFORE, B_PLAY, B_NEXT, B_VIDEO, B_ZOOM, B_CLOSE, BUTTONS };

static const double ROUND = 16, EDGE = 14, LEAST_W = 72, LEAST_H = 48;
static const NSSize FIRST_CARD = { 348, 112 };

static NSColor *ink(uint32_t c, double a) { return [NSColor colorWithSRGBRed:(c >> 16) / 255.0 green:(c >> 8 & 255) / 255.0 blue:(c & 255) / 255.0 alpha:a]; }
#define TEXT 0xf6f0f0
#define DIM 0xb5aaac
#define BRIGHT 0xff3550
#define BACK 0x0a0708

static NSString *text(const uint8_t *s, uint64_t n) { return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] ?: @""; }

static NSString *g_fonts;
static NSFont *font(NSString *name, double size) {
    static NSMutableDictionary<NSString *, id> *kept;
    if (!kept) kept = NSMutableDictionary.new;
    if (!kept[name]) {
        NSURL *url = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%@/%@.ttf", g_fonts, name]];
        NSArray *all = CFBridgingRelease(CTFontManagerCreateFontDescriptorsFromURL((__bridge CFURLRef)url));
        kept[name] = all.firstObject ?: NSNull.null;
    }
    if (kept[name] == NSNull.null) return [NSFont systemFontOfSize:size weight:[name hasSuffix:@"half"] ? NSFontWeightSemibold : NSFontWeightRegular];
    return CFBridgingRelease(CTFontCreateWithFontDescriptor((__bridge CTFontDescriptorRef)kept[name], size, NULL));
}

// A sign in one colour, drawn as large as it is asked for: it is an outline and stays sharp at any size on the way.
static void sign(NSString *name, NSPoint mid, double size, uint32_t colour, double alpha) {
    static NSMutableDictionary<NSString *, NSImage *> *kept;
    if (!kept) kept = NSMutableDictionary.new;
    if (alpha <= 0.004 || size <= 0) return;
    NSString *key = [NSString stringWithFormat:@"%@ %x", name, colour];
    NSImage *i = kept[key];
    if (!i) {
        NSImageSymbolConfiguration *how = [NSImageSymbolConfiguration configurationWithPointSize:20 weight:NSFontWeightSemibold scale:NSImageSymbolScaleMedium];
        how = [how configurationByApplyingConfiguration:[NSImageSymbolConfiguration configurationWithPaletteColors:@[ink(colour, 1)]]];
        i = [[NSImage imageWithSystemSymbolName:name accessibilityDescription:nil] imageWithSymbolConfiguration:how];
        if (!i) return;
        kept[key] = i;
    }
    double k = size / 20, w = i.size.width * k, h = i.size.height * k;
    [i drawInRect:NSMakeRect(mid.x - w / 2, mid.y - h / 2, w, h) fromRect:NSZeroRect operation:NSCompositingOperationSourceOver fraction:alpha respectFlipped:YES hints:nil];
}

// The sign for playing in two halves that become the two bars of a pause, `t` from 0 to 1.
static void play_sign(NSPoint mid, double size, double t, uint32_t colour, double alpha) {
    static const double play[2][4][2] = { { { 0, 0 }, { .5, .25 }, { .5, .75 }, { 0, 1 } }, { { .5, .25 }, { 1, .5 }, { 1, .5 }, { .5, .75 } } };
    static const double bars[2][4][2] = { { { 0, 0 }, { .32, 0 }, { .32, 1 }, { 0, 1 } }, { { .68, 0 }, { 1, 0 }, { 1, 1 }, { .68, 1 } } };
    // A triangle's weight lies left of the middle of its box.
    double w = size * mix(0.86, 0.78, t), h = size * mix(1, 0.94, t), x = mid.x - w / 2 + size * 0.075 * (1 - t), y = mid.y - h / 2, r = size * 0.13;
    NSBezierPath *p = [NSBezierPath bezierPath];
    for (int q = 0; q < 2; q++) {
        for (int i = 0; i < 4; i++) {
            double u = mix(play[q][i][0], bars[q][i][0], t), v = mix(play[q][i][1], bars[q][i][1], t);
            // The halves of the triangle lie over each other a little, or there would be a line between them.
            if (q == 0 && (i == 1 || i == 2)) u += 0.04 * (1 - t);
            NSPoint a = NSMakePoint(x + r / 2 + u * (w - r), y + r / 2 + v * (h - r));
            if (i) [p lineToPoint:a]; else [p moveToPoint:a];
        }
        [p closePath];
    }
    p.lineWidth = r;
    p.lineJoinStyle = NSLineJoinStyleRound;
    [NSGraphicsContext saveGraphicsState];
    CGContextSetAlpha(NSGraphicsContext.currentContext.CGContext, alpha);
    CGContextBeginTransparencyLayer(NSGraphicsContext.currentContext.CGContext, NULL);
    [ink(colour, 1) set];
    [p fill];
    [p stroke];
    CGContextEndTransparencyLayer(NSGraphicsContext.currentContext.CGContext);
    [NSGraphicsContext restoreGraphicsState];
}

// ---- where everything is

typedef struct { double x, y, box, sign, rest, hot; } Spot; // its middle, its box, its sign; how much of it shows, without and with the pointer
typedef struct { NSRect picture, words, vein; double round, title, by, second, names, line, shade; Spot b[BUTTONS]; } Plan;

static double within(double x, double least, double most) { return fmin(most, fmax(least, x)); }

// How a window of this size is arranged. `was` stays a little longer than it would come: at the border nothing flutters.
static int fits(double w, double h, double ratio, int was) {
    double pw = h * ratio, ph = w / ratio, side = w - pw, foot = h - ph;
    if (side >= fmax(54, 0.28 * pw) * (was == ROW || was == CARD ? 0.9 : 1)) return h < (was == ROW ? 96 : 90) ? ROW : CARD;
    if (foot >= fmax(46, 0.15 * ph) * (was == FOOT || was == TALL ? 0.9 : 1)) return foot < (was == FOOT ? 104 : 97) * within(w / 300, 0.85, 1.3) ? FOOT : TALL;
    return FULL;
}
// Names and buttons in one line, in a strip from `x` to `right`. When it gets short the names stay longest, but for play.
static void in_line(Plan *p, double x, double right, double top, double high, bool more) {
    double room = right - x, box = within(fmin(high * 0.42, room * 0.13), 24, 44), step = box * 1.2, mid = top + high / 2, sign = box * 0.44;
    double ts = within(fmin(high * 0.19, room * 0.062), 11, 19), bs = ts * 0.86;
    int n = room >= 3 * step + 62 ? 3 : room >= 2 * step + 58 ? 2 : room >= step + 54 ? 1 : room >= 3 * step - 6 ? -3 : room >= 2 * step - 4 ? -2 : -1;
    bool names = n > 0;
    int count = abs(n);
    double left = names ? right - count * step + (step - box) / 2 : x + (room - count * step) / 2 + (step - box) / 2;
    int k = 0;
    for (int b = B_BEFORE; b <= B_NEXT; b++) {
        bool is = b == B_PLAY || count == 3 || (b == B_NEXT && count == 2);
        p->b[b] = (Spot){ left + box / 2 + step * k, mid, b == B_PLAY ? box : box * 0.92, b == B_PLAY ? box * 0.37 : sign, is, is };
        if (is) k++;
    }
    if (count < 3) p->b[B_BEFORE].x = p->b[B_PLAY].x;
    if (count < 2) p->b[B_NEXT].x = p->b[B_PLAY].x;
    double wide = names ? left - 12 - x : 10;
    if (more && names && wide > 170) {
        p->b[B_ZOOM] = (Spot){ left - 24, mid, 28, 12.5, 0, 1 };
        p->b[B_VIDEO] = (Spot){ left - 56, mid, 28, 14, 0, 1 };
    }
    p->second = high >= 50 ? 1 : 0;
    p->title = ts; p->by = bs; p->names = names;
    double both = ts * 1.4 + p->second * bs * 1.38;
    p->words = NSMakeRect(x, mid - both / 2, fmax(10, wide), both);
}
// The three that lie over a picture in its upper corners.
static void corners(Plan *p, NSRect r) {
    double least = fmin(r.size.width, r.size.height), k = fmax(within(least / 200, 0.4, 0.6), fmin(least / 300, 1.2)), in = 28 * k;
    bool room = r.size.width >= 150 && r.size.height >= 84;
    p->b[B_CLOSE] = (Spot){ r.origin.x + in, r.origin.y + in, 32 * k, 13 * fmax(k, 0.7), 0, 1 };
    p->b[B_ZOOM] = (Spot){ NSMaxX(r) - in, r.origin.y + in, 32 * k, 14 * fmax(k, 0.8), 0, room };
    p->b[B_VIDEO] = (Spot){ NSMaxX(r) - in - 36 * fmax(k, 0.8), r.origin.y + in, 32 * k, 15 * fmax(k, 0.8), 0, room };
}
#include "../opus/look.h"
#include "../opus/mini.h"
static Plan plan(int how, double w, double h, double ratio) {
    Plan p = { .round = ROUND, .names = 1, .second = 1, .line = 1, .title = 15, .by = 13 };
    for (int b = 0; b < BUTTONS; b++) p.b[b] = (Spot){ w / 2, h / 2, 30, 14, 0, 0 };
    switch (how) {
        case ROW: {
            double air = within(h * 0.125, 6, 12), art = fmax(20, h - 2 * air), side = within(h * 0.17, 9, 15);
            p.picture = NSMakeRect(air, air, art * ratio, art);
            p.round = within(art * 0.1, 4, 8);
            in_line(&p, NSMaxX(p.picture) + side, w - side, 0, h - 1, true);
            p.b[B_CLOSE] = (Spot){ air + 12, air + 12, 18, 8, 0, 1 };
            p.vein = NSMakeRect(0, h - 2.5, w, 2.5);
            break;
        }
        case CARD: {
            // The same air on three sides of the picture. Beside it the names begin at its upper edge and the buttons end at its
            // lower one, both from one line on the left; in a high window they stay together in the middle.
            double air = 12 * within(h / 112, 1, 2), art = fmax(20, h - 2 * air), k = within(fmin(h / 112, (w - air - art * ratio) / 210), 0.8, 2.4);
            p.picture = NSMakeRect(air, air, art * ratio, art);
            p.round = 8 * fmin(k, 1.6);
            double x = NSMaxX(p.picture) + 16 * k, right = w - 16 * k, room = right - x, all = fmin(art, mix(art, 100 * k, soft(1.2, 1.7, art / (100 * k)))), top = (h - all) / 2, y = top + all - 17 * k;
            int n = room >= 102 * k ? 3 : room >= 62 * k ? 2 : 1;
            // The signs, not their boxes, stand on the lines: the first on that of the names, the last on the right one.
            double first = x + (n == 3 ? 11 : 17) * k, step = 40 * k;
            p.b[B_BEFORE] = (Spot){ first, y, 30 * k, 15 * k, n == 3, n == 3 };
            p.b[B_PLAY] = (Spot){ first + (n == 3) * step, y, 34 * k, 12.5 * k, 1, 1 };
            p.b[B_NEXT] = (Spot){ first + (n == 3 ? 2 : n == 2 ? 1 : 0) * step, y, 30 * k, 15 * k, n > 1, n > 1 };
            bool more = room >= 170 * k;
            p.b[B_VIDEO] = (Spot){ right - 41 * k, y, 30 * k, 15 * k, 0, more };
            p.b[B_ZOOM] = (Spot){ right - 7 * k, y, 30 * k, 13 * k, 0, more };
            double c = fmin(k, 1.4);
            p.b[B_CLOSE] = (Spot){ air + 15 * c, air + 15 * c, 20 * c, 9 * c, 0, 1 };
            p.title = 15 * k; p.by = 13 * k;
            p.words = NSMakeRect(x, top + k, fmax(10, room), 40 * k);
            p.vein = NSMakeRect(0, h - 2.5, w, 2.5);
            break;
        }
        case FULL: {
            double k = within(fmin(w, h * 1.3) / 300, 0.5, 1.7), m = within(fmin(w, h) / 300, 0.5, 1.2);
            p.picture = NSMakeRect(0, 0, w, h);
            bool three = w >= 160;
            p.b[B_BEFORE] = (Spot){ w / 2 - 68 * k, h / 2, 46 * k, 23 * k, 0, three };
            p.b[B_PLAY] = (Spot){ w / 2, h / 2, 60 * k, 22 * k, 0, 1 };
            p.b[B_NEXT] = (Spot){ w / 2 + 68 * k, h / 2, 46 * k, 23 * k, 0, three };
            corners(&p, p.picture);
            p.names = 0; p.shade = 1; p.line = 0;
            p.vein = NSMakeRect(20 * m, h - 20 * m - 2, w - 40 * m, h >= 100 ? 4 : 0);
            p.words = NSMakeRect(20 * m, h - 60 * m, fmax(10, w - 40 * m), 40);
            break;
        }
        case FOOT: {
            double ph = w / ratio, side = within(w * 0.05, 12, 18);
            p.picture = NSMakeRect(0, 0, w, ph);
            in_line(&p, side, w - side, ph, h - ph - 1, false);
            corners(&p, p.picture);
            p.round = 0; p.shade = 0.75;
            p.vein = NSMakeRect(0, h - 2.5, w, 2.5);
            break;
        }
        default: {
            double ph = w / ratio, foot = h - ph, k = within(fmin(w / 250, foot / 158), 0.62, 1.9), side = within(w * 0.073, 14, 22 * k), all = 122 * k;
            // Room that is left goes between them first, a little, and then above and below.
            double more = within((foot - all - 44 * k) / 4, 0, 10 * k), top = ph + fmax(0, foot - all - 2 * more) / 2;
            p.picture = NSMakeRect(0, 0, w, ph);
            p.title = 17 * k; p.by = 14 * k;
            p.words = NSMakeRect(side, top, fmax(10, w - 2 * side), 44 * k);
            p.vein = NSMakeRect(side, top + 58 * k + more, w - 2 * side, 4);
            double y = top + 98 * k + 2 * more, step = 62 * k;
            bool three = w >= 150;
            p.b[B_BEFORE] = (Spot){ w / 2 - step, y, 40 * k, 19 * k, three, three };
            p.b[B_PLAY] = (Spot){ w / 2, y, 46 * k, 17 * k, 1, 1 };
            p.b[B_NEXT] = (Spot){ w / 2 + step, y, 40 * k, 19 * k, three, three };
            corners(&p, p.picture);
            p.round = 0; p.shade = 0.75;
            break;
        }
    }
    if (op_look.on) op_plan(&p, how, w, h, ratio);
    return p;
}
static NSRect add(NSRect a, NSRect b, double k) { return NSMakeRect(a.origin.x + b.origin.x * k, a.origin.y + b.origin.y * k, a.size.width + b.size.width * k, a.size.height + b.size.height * k); }

// ---- its parts. They only draw: the pointer belongs to the window's one view.

@class BlMiniView;
@interface BlMiniButton : NSView
@property(nonatomic) int which;
@property(nonatomic) double glyph, disc, shade, bright, turn; // sizes; how much of the white and the dark ground; the sign's strength
@property(nonatomic) Spring over, down;
@property(nonatomic, copy) NSString *sign;
@property(nonatomic, weak) BlMiniView *home;
@end

@interface BlMiniText : NSView
@property(nonatomic, strong) NSTextField *title, *by;
- (void)setTitle:(double)title by:(double)by;
@end

// A few words on a dark ground, as wide as they are.
@interface BlMiniNote : NSView
@property(nonatomic, strong) NSTextField *text;
@property(nonatomic) double wide;
- (instancetype)initWithText:(NSString *)text;
@end

// Counts from above, as all of this does.
@interface BlMiniBox : NSView
@end
@interface BlMiniPanel : NSPanel
@end

@interface BlMiniView : NSView {
@public
    Spring s[SPRINGS];
    BOOL gone;
    Plan _now;
    NSSize _size[2], _small[2]; // of the song and of its video: now, and when it isn't the picture alone
    double _large[2];           // how wide it is as the picture alone
}
@property(nonatomic, strong) BlMiniPanel *panel;
@property(nonatomic, strong) NSView *all, *art, *stage, *screen, *veil, *lines;
@property(nonatomic, strong) CALayer *back, *lift, *picture, *dim, *rim, *track, *done, *head;
@property(nonatomic, strong) CAGradientLayer *scrim, *blood, *fade;
@property(nonatomic, strong) CAShapeLayer *wait;
@property(nonatomic, strong) BlMiniText *names;
@property(nonatomic, strong) BlMiniNote *note;
@property(nonatomic, strong) NSTextField *clock;
@property(nonatomic, strong) BlMiniButton *cap;
@property(nonatomic, strong) NSArray<BlMiniButton *> *buttons;
@property(nonatomic, strong) CADisplayLink *link;
@property(nonatomic) CFTimeInterval last;
@property(nonatomic, strong) dispatch_source_t beat;
@property(nonatomic) int how; // the arrangement it has, or goes to
@property(nonatomic) BOOL film; // the picture is the video, or waits for the next song's
@property(nonatomic) BOOL on, mayWatch, any, waits, inside, scrubs;
@property(nonatomic) int32_t video; // 0 the song, 1 its video is looked for, 2 it shows
@property(nonatomic) double at, total, since, scrub;
@property(nonatomic) NSUInteger rest;
@property(nonatomic) double signUntil;
@property(nonatomic) int pressed, under; // buttons, -1 for none
@property(nonatomic) BOOL drags, pulls, moved;
@property(nonatomic) NSPoint grip, grip0;
@property(nonatomic) NSRect pulled;
@property(nonatomic) NSInteger pullX, pullY;
@property(nonatomic, strong) NSMutableArray<NSArray<NSNumber *> *> *trail;
- (void)pressed:(int)which;
- (void)wake;
- (void)grow:(NSSize)n;
- (double)ratio;
- (void)note:(NSString *)what;
@end

@implementation BlMiniButton
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (void)drawRect:(NSRect)r {
    (void)r;
    NSRect b = self.bounds;
    NSPoint mid = NSMakePoint(NSMidX(b), NSMidY(b));
    double box = fmin(b.size.width, b.size.height) - 8, hover = in01(_over.at), press = in01(_down.at);
    // What is pressed gives way, and comes back a little further than it was.
    double k = 1 - 0.13 * _down.at + (_disc > 0 ? 0.05 : 0.04) * _over.at;
    double d = fmin(_disc > 0 ? _disc * k : box * (0.94 + 0.06 * hover), box);
    NSBezierPath *disc = [NSBezierPath bezierPathWithOvalInRect:NSMakeRect(mid.x - d / 2, mid.y - d / 2, d, d)];
    if (_disc > 0) { [ink(op_look.on ? OP_BLUE : TEXT, 1) set]; [disc fill]; if (hover > 0) { [[NSColor colorWithWhite:1 alpha:hover * (op_look.on ? 0.14 : 1)] set]; [disc fill]; } }
    else {
        if (_shade > 0) { [[NSColor colorWithWhite:0 alpha:_shade] set]; [disc fill]; }
        if (hover + press > 0) { [[NSColor colorWithWhite:1 alpha:0.12 * hover + 0.08 * press] set]; [disc fill]; }
    }
    if (_which == B_PLAY) play_sign(mid, _glyph * k, in01(_turn), op_look.on ? OP_PAPER : BACK, 1);
    else sign(_sign, mid, _glyph * k, TEXT, mix(_bright, 1, hover));
}
- (BOOL)isAccessibilityElement { return !self.hidden; }
- (NSAccessibilityRole)accessibilityRole { return NSAccessibilityButtonRole; }
- (NSString *)accessibilityLabel { return self.toolTip; }
- (BOOL)accessibilityPerformPress { [_home pressed:_which]; return YES; }
@end

@implementation BlMiniText
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
static NSTextField *label(NSString *what, NSString *face, double size, uint32_t colour, NSRect frame) {
    NSTextField *t = [NSTextField labelWithString:what];
    t.font = font(face, size);
    t.textColor = ink(colour, 1);
    t.lineBreakMode = NSLineBreakByClipping;
    t.frame = frame;
    return t;
}
- (instancetype)initWithTitle:(NSString *)title by:(NSString *)by {
    // As wide as the words are: what doesn't fit fades out at the edge instead of ending in dots.
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, 1600, 44)])) return nil;
    self.wantsLayer = YES;
    _title = label(title, @"geist-half", 15, 0xffffff, NSZeroRect);
    _by = label(by, @"geist-regular", 13, DIM, NSZeroRect);
    [self addSubview:_title];
    [self addSubview:_by];
    [self setTitle:15 by:13];
    return self;
}
- (void)setTitle:(double)title by:(double)by {
    if (_title.font.pointSize != title) _title.font = font(@"geist-half", title);
    if (_by.font.pointSize != by) _by.font = font(@"geist-regular", by);
    _title.frame = NSMakeRect(-2, 0, 1600, ceil(title * 1.4));
    _by.frame = NSMakeRect(-2, ceil(title * 1.4) + round(title * 0.06), 1600, ceil(by * 1.4));
    self.frame = NSMakeRect(0, 0, 1600, NSMaxY(_by.frame));
}
@end

@implementation BlMiniNote
- (BOOL)isFlipped { return YES; }
- (NSView *)hitTest:(NSPoint)p { (void)p; return nil; }
- (instancetype)initWithText:(NSString *)text {
    if (!(self = [super initWithFrame:NSZeroRect])) return nil;
    self.wantsLayer = YES;
    self.layer.backgroundColor = ink(0x140e0f, 0.86).CGColor;
    self.layer.cornerCurve = kCACornerCurveContinuous;
    _text = label(text, @"geist-half", 12, TEXT, NSZeroRect);
    _text.lineBreakMode = NSLineBreakByTruncatingTail;
    _wide = ceil(_text.intrinsicContentSize.width) + 2;
    [self addSubview:_text];
    return self;
}
@end

@implementation BlMiniBox
- (BOOL)isFlipped { return YES; }
@end
@implementation BlMiniPanel
- (BOOL)canBecomeKeyWindow { return YES; }
- (BOOL)canBecomeMainWindow { return NO; }
- (NSRect)constrainFrameRect:(NSRect)f toScreen:(NSScreen *)s { (void)s; return f; }
@end

// ---- the cover's colours, for the ground of the card: the picture small, blurred, and as dark as the rest of the app

static CGImageRef ground_of(CGImageRef art) CF_RETURNS_RETAINED {
    enum { N = 96, R = 15 };
    static uint8_t px[N * N * 4], tmp[N * N * 4];
    memset(px, 0, sizeof px);
    CGColorSpaceRef space = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
    CGContextRef c = CGBitmapContextCreate(px, N, N, 8, N * 4, space, (CGBitmapInfo)kCGImageAlphaNoneSkipLast);
    CGContextSetInterpolationQuality(c, kCGInterpolationMedium);
    CGContextDrawImage(c, CGRectMake(0, 0, N, N), art);
    // Three times the mean of its neighbours is as good as a real blur. First along the lines, then down them.
    for (int turn = 0; turn < 6; turn++) {
        int step = turn % 2 ? N : 1, line = turn % 2 ? 1 : N;
        for (int l = 0; l < N; l++) for (int q = 0; q < 3; q++) {
            int sum = 0;
            #define PX(i) px[(l * line + (int)fmin(N - 1, fmax(0, (i))) * step) * 4 + q]
            for (int i = -R; i <= R; i++) sum += PX(i);
            for (int i = 0; i < N; i++) { tmp[(l * line + i * step) * 4 + q] = (uint8_t)(sum / (2 * R + 1)); sum += PX(i + R + 1) - PX(i - R); }
            #undef PX
        }
        memcpy(px, tmp, sizeof px);
    }
    static const double dark[3] = { 0x0f, 0x0a, 0x0b };
    for (int i = 0; i < N * N; i++) {
        double r = px[i * 4], g = px[i * 4 + 1], b = px[i * 4 + 2], grey = 0.3 * r + 0.59 * g + 0.11 * b, v[3] = { r, g, b };
        // Bright covers are taken down further: the words on it are white.
        double part = 0.46 - 0.2 * grey / 255;
        for (int q = 0; q < 3; q++) px[i * 4 + q] = (uint8_t)lround(fmin(255, fmax(0, mix(dark[q], grey + (v[q] - grey) * 1.35, part))));
        px[i * 4 + 3] = 255;
    }
    CGImageRef out = CGBitmapContextCreateImage(c);
    CGContextRelease(c);
    CGColorSpaceRelease(space);
    return out;
}

// ----

static double now_s(void) { return CACurrentMediaTime(); }
static NSString *time_of(double ms) { long t = (long)(ms / 1000); return t >= 3600 ? [NSString stringWithFormat:@"%ld:%02ld:%02ld", t / 3600, t / 60 % 60, t % 60] : [NSString stringWithFormat:@"%ld:%02ld", t / 60, t % 60]; }

@implementation BlMiniView
- (BOOL)isFlipped { return YES; }
- (BOOL)acceptsFirstResponder { return YES; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }
- (BOOL)mouseDownCanMoveWindow { return NO; }
- (NSView *)hitTest:(NSPoint)p { return NSPointInRect([self convertPoint:p fromView:self.superview], self.bounds) ? self : nil; }

static CALayer *layer_in(CALayer *home) { CALayer *l = [CALayer layer]; [home addSublayer:l]; return l; }
static NSView *view_in(NSView *home) {
    NSView *v = [[BlMiniBox alloc] initWithFrame:NSZeroRect];
    v.wantsLayer = YES;
    v.layerContentsRedrawPolicy = NSViewLayerContentsRedrawNever;
    [home addSubview:v];
    return v;
}

- (instancetype)init {
    if (!(self = [super initWithFrame:NSMakeRect(0, 0, FIRST_CARD.width, FIRST_CARD.height)])) return nil;
    _pressed = _under = -1;
    _trail = NSMutableArray.new;
    self.wantsLayer = YES;
    _all = view_in(self);
    _all.layer.cornerRadius = ROUND;
    _all.layer.cornerCurve = kCACornerCurveContinuous;
    _all.layer.masksToBounds = YES;
    _all.layer.backgroundColor = ink(0x0f0a0b, 1).CGColor;
    _back = layer_in(_all.layer);
    _back.contentsGravity = kCAGravityResizeAspectFill;
    _lift = layer_in(_all.layer);
    _lift.shadowOpacity = 0.5f;
    _lift.shadowRadius = 9;
    _lift.shadowOffset = CGSizeMake(0, 4);

    _art = view_in(_all);
    _art.layer.masksToBounds = YES;
    _art.layer.cornerCurve = kCACornerCurveContinuous;
    _art.layer.backgroundColor = ink(0x1d1617, 1).CGColor;
    _dim = layer_in(_art.layer);
    _dim.backgroundColor = NSColor.blackColor.CGColor;
    _dim.zPosition = 1;

    _stage = view_in(_all);
    _stage.layer.masksToBounds = YES;
    _stage.layer.cornerCurve = kCACornerCurveContinuous;
    _screen = view_in(_stage);
    _veil = view_in(_all);
    _scrim = [CAGradientLayer layer];
    NSMutableArray *dark = NSMutableArray.new;
    for (NSNumber *a in @[@0.62, @0.34, @0.3, @0.4, @0.74]) [dark addObject:(__bridge id)[NSColor colorWithWhite:0 alpha:a.doubleValue].CGColor];
    _scrim.colors = dark;
    _scrim.locations = @[@0, @0.24, @0.5, @0.72, @1];
    [_veil.layer addSublayer:_scrim];

    _lines = view_in(_all);
    _lines.layer.masksToBounds = YES;
    _fade = [CAGradientLayer layer];
    _fade.colors = @[(__bridge id)NSColor.blackColor.CGColor, (__bridge id)NSColor.blackColor.CGColor, (__bridge id)NSColor.clearColor.CGColor];
    _fade.startPoint = CGPointMake(0, 0.5);
    _fade.endPoint = CGPointMake(1, 0.5);
    _lines.layer.mask = _fade;

    NSView *vein = view_in(_all);
    _track = layer_in(vein.layer);
    _track.backgroundColor = [NSColor colorWithWhite:1 alpha:0.16].CGColor;
    _done = layer_in(vein.layer);
    _done.masksToBounds = YES;
    _blood = [CAGradientLayer layer];
    _blood.colors = @[(__bridge id)ink(0x8c0f24, 1).CGColor, (__bridge id)ink(BRIGHT, 1).CGColor];
    _blood.startPoint = CGPointMake(0, 0.5);
    _blood.endPoint = CGPointMake(1, 0.5);
    [_done addSublayer:_blood];
    _head = layer_in(vein.layer);
    _head.backgroundColor = NSColor.whiteColor.CGColor;
    _head.shadowOpacity = 0.4f;
    _head.shadowRadius = 4;
    _head.shadowOffset = CGSizeZero;

    _clock = label(@"", @"geist-half", 12, TEXT, NSMakeRect(0, 0, 60, 17));
    _clock.alignment = NSTextAlignmentCenter;
    _clock.wantsLayer = YES;
    _clock.accessibilityElement = NO;
    [_all addSubview:_clock];

    NSMutableArray *bs = NSMutableArray.new;
    static NSString *const names[] = { @"backward.fill", @"", @"forward.fill", @"play.tv", @"arrow.up.left.and.arrow.down.right", @"xmark" };
    for (int i = 0; i < BUTTONS; i++) {
        BlMiniButton *b = [[BlMiniButton alloc] initWithFrame:NSZeroRect];
        b.wantsLayer = YES;
        b.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
        b.which = i;
        b.sign = names[i];
        b.home = self;
        [_all addSubview:b];
        [bs addObject:b];
    }
    _buttons = bs;
    _cap = [[BlMiniButton alloc] initWithFrame:NSZeroRect];
    _cap.wantsLayer = YES;
    _cap.layerContentsRedrawPolicy = NSViewLayerContentsRedrawOnSetNeedsDisplay;
    _cap.which = B_PLAY;
    _cap.alphaValue = 0;
    _cap.accessibilityElement = NO;
    [_all addSubview:_cap positioned:NSWindowAbove relativeTo:_veil];
    _wait = [CAShapeLayer layer];
    _wait.fillColor = nil;
    _wait.strokeColor = ink(BRIGHT, 1).CGColor;
    _wait.lineWidth = 1.8;
    _wait.lineCap = kCALineCapRound;
    _wait.opacity = 0;
    _wait.zPosition = 4;
    [_all.layer addSublayer:_wait];
    // A fine edge of light, so that it stands off from a dark ground.
    _rim = layer_in(_all.layer);
    _rim.borderWidth = 1;
    _rim.borderColor = [NSColor colorWithWhite:1 alpha:0.11].CGColor;
    _rim.cornerRadius = ROUND;
    _rim.cornerCurve = kCACornerCurveContinuous;
    _rim.zPosition = 5;

    [self addTrackingArea:[[NSTrackingArea alloc] initWithRect:NSZeroRect options:NSTrackingMouseEnteredAndExited | NSTrackingMouseMoved | NSTrackingActiveAlways | NSTrackingInVisibleRect owner:self userInfo:nil]];
    [self said];
    return self;
}
- (void)viewDidChangeBackingProperties {
    [super viewDidChangeBackingProperties];
    double k = self.window.backingScaleFactor ?: 2;
    for (CALayer *l in @[_back, _dim, _scrim, _track, _done, _blood, _head, _wait, _rim]) l.contentsScale = k;
    _picture.contentsScale = k;
    for (BlMiniButton *b in _buttons) b.needsDisplay = YES;
}

// What the buttons are called and show. The words are for the pointer that rests, and for VoiceOver.
- (void)said {
    NSString *const say[] = { @"Previous", _on ? @"Pause" : @"Play", @"Next", _video ? @"Only the song" : @"Watch the video",
        _how != FULL ? _film ? @"Only the video" : @"Only the cover" : @"Make it small", @"Close the mini player" };
    NSString *const show[] = { @"backward.fill", @"", @"forward.fill", _video == 2 ? @"music.note" : @"play.tv",
        _how != FULL ? @"arrow.up.left.and.arrow.down.right" : @"arrow.down.right.and.arrow.up.left", @"xmark" };
    for (BlMiniButton *b in _buttons) {
        if (![b.toolTip isEqual:say[b.which]]) b.toolTip = say[b.which];
        if (![b.sign isEqual:show[b.which]]) { b.sign = show[b.which]; b.needsDisplay = YES; }
    }
}

// What of the arrangements there is right now, as one. What stands at the edges goes out at its one place and comes in at the
// other; the three in the middle, and the one that closes, travel.
static bool travels(int b) { return b <= B_NEXT || b == B_CLOSE; }
- (Plan)mixed {
    double w = self.bounds.size.width, h = self.bounds.size.height, ratio = mix(1, 16 / 9.0, s[SHAPE].at), full = in01(s[FULL].at);
    // The picture reaches the edges before the rest is at its place, and leaves them last: nothing opens between.
    double early = 1 - pow(1 - full, 2.6), left = full < 1 ? (1 - early) / (1 - full) : 0;
    Plan m = { 0 };
    int most = ROW;
    for (int a = ROW; a <= TALL; a++) if (s[a].at > s[most].at) most = a;
    for (int a = ROW; a <= TALL; a++) {
        double k = s[a].at;
        if (k == 0) continue;
        Plan p = plan(a, w, h, ratio);
        double e = a == FULL ? early : k * left;
        m.picture = add(m.picture, p.picture, e);
        m.round += p.round * e;
        m.words = add(m.words, p.words, k);
        m.vein = add(m.vein, p.vein, k);
        m.title += p.title * k; m.by += p.by * k; m.second += p.second * k; m.names += p.names * k; m.line += p.line * k; m.shade += p.shade * k;
        for (int b = 0; b < BUTTONS; b++) {
            Spot *o = &m.b[b], *i = &p.b[b];
            if (travels(b)) { o->x += i->x * k; o->y += i->y * k; o->box += i->box * k; o->sign += i->sign * k; o->rest += i->rest * k; o->hot += i->hot * k; }
            else if (a == most) { *o = *i; double on = soft(0.55, 1, k); o->rest *= on; o->hot *= on; }
        }
    }
    if (full >= 1) m.picture = self.bounds;
    // While the picture grows the names beside it give way: they are never written over its edge.
    double push = fmax(0, NSMaxX(m.picture) + 10 - m.words.origin.x) * soft(0.4, 0.75, s[ROW].at + s[CARD].at);
    m.words.origin.x += push; m.words.size.width = fmax(10, m.words.size.width - push);
    if (_video == 1) m.b[B_VIDEO].rest = m.b[B_VIDEO].hot;
    return m;
}
- (BOOL)beside { return _how == ROW || _how == CARD; }
- (NSRect)boxOf:(int)b { Spot o = _now.b[b]; return NSMakeRect(o.x - o.box / 2, o.y - o.box / 2, o.box, o.box); }
- (double)strength:(int)b { return in01(mix(_now.b[b].rest, _now.b[b].hot, in01(s[HOT].at))); }
- (double)place01 { return _scrubs ? _scrub : _total > 0 ? in01([self songAt] / _total) : 0; }
- (double)songAt { return fmin(_total, _at + (_on && !_waits ? (now_s() - _since) * 1000 : 0)); }

- (void)place {
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    // Its edges on whole half points: the one that stands still must not tremble while the other goes.
    double l = round(s[X].at * 2) / 2, b = round(s[Y].at * 2) / 2, r = round((s[X].at + s[W].at) * 2) / 2, t = round((s[Y].at + s[H].at) * 2) / 2;
    NSRect frame = NSMakeRect(l, b, fmax(40, r - l), fmax(40, t - b));
    BOOL sized = !NSEqualSizes(frame.size, _panel.frame.size);
    if (sized) [_panel setFrame:frame display:NO]; else if (!NSEqualPoints(frame.origin, _panel.frame.origin)) [_panel setFrameOrigin:frame.origin];
    double w = frame.size.width, h = frame.size.height, hot = in01(s[HOT].at), here = in01(s[HERE].at);
    self.frame = NSMakeRect(0, 0, w, h);
    NSRect all = self.bounds;
    Plan p = _now = [self mixed];
    double full = in01(s[FULL].at), beside = in01(s[ROW].at + s[CARD].at);

    // It comes out of the ground, and goes back a little.
    double k = mix(0.94, 1, s[HERE].at);
    CATransform3D m = CATransform3DMakeTranslation(w / 2 * (1 - k), h / 2 * (1 - k), 0);
    self.layer.sublayerTransform = here >= 1 ? CATransform3DIdentity : CATransform3DScale(m, k, k, 1);
    if (_panel.alphaValue != here) _panel.alphaValue = here;

    // In a very small window a corner this round would be all there is.
    double turn = op_look.on ? 0 : fmin(ROUND, fmin(w, h) * 0.2);
    _all.frame = all;
    _all.layer.cornerRadius = _rim.cornerRadius = turn;
    _back.frame = NSInsetRect(all, -8, -8);
    _back.opacity = (float)(1 - soft(0.8, 1, full));
    _rim.frame = all;

    // The cover, and the video in the same place, larger than it where the place has another shape.
    NSRect a = p.picture;
    _art.frame = _stage.frame = a;
    _art.layer.cornerRadius = _stage.layer.cornerRadius = fmin(p.round, mix(p.round, turn, full));
    double most = fmax(a.size.width, a.size.height), vw = fmax(a.size.width, a.size.height * 16 / 9), vh = vw * 9 / 16;
    for (CALayer *c in _art.layer.sublayers) if (c != _dim) c.frame = CGRectMake((a.size.width - most) / 2, (a.size.height - most) / 2, most, most);
    _dim.frame = _art.bounds;
    _dim.opacity = (float)(0.45 * in01(s[OVER].at) * beside);
    _lift.frame = a;
    CGPathRef edge = CGPathCreateWithRoundedRect(CGRectMake(0, 0, fmax(17, a.size.width), fmax(17, a.size.height)), 8, 8, NULL);
    _lift.shadowPath = edge;
    CGPathRelease(edge);
    _lift.opacity = (float)soft(0.5, 1, beside);
    _screen.frame = NSMakeRect(round((a.size.width - vw) / 2), round((a.size.height - vh) / 2), round(vw), round(vh));
    _stage.alphaValue = in01(s[SEEN].at);
    _veil.frame = a;
    _scrim.frame = _veil.bounds;
    _scrim.opacity = (float)(hot * in01(p.shade));
    // Where our buttons don't lie over the video, the sign that YouTube draws on it lies under this one.
    double cap = within(fmin(a.size.width, a.size.height) * 0.42, 22, 64);
    _cap.frame = NSMakeRect(NSMidX(a) - cap / 2 - 4, NSMidY(a) - cap / 2 - 4, cap + 8, cap + 8);
    _cap.alphaValue = in01(s[SIGN].at) * in01(s[SEEN].at) * (1 - full);
    if (_cap.disc != cap || _cap.turn != s[PLAYS].at) { _cap.disc = cap; _cap.glyph = cap * 0.36; _cap.turn = s[PLAYS].at; _cap.needsDisplay = YES; }

    // The names give the room free early, and take it late.
    double ts = round(p.title * 2) / 2, bs = round(p.by * 2) / 2, side = [self beside] && _now.b[B_ZOOM].hot > 0 && _how == ROW ? 74 * hot : 0;
    if (ts != _names.title.font.pointSize || bs != _names.by.font.pointSize) [_names setTitle:ts by:bs];
    _names.by.alphaValue = in01(p.second);
    _lines.frame = NSMakeRect(p.words.origin.x, p.words.origin.y, fmax(4, p.words.size.width), fmax(p.words.size.height, ts * 1.4 + bs * 1.4));
    _lines.alphaValue = soft(0.68, 1, p.names);
    _fade.frame = _lines.bounds;
    double tw = _lines.bounds.size.width, end = in01((tw - side) / tw);
    _fade.locations = @[@0, @(fmax(0, end - 28 / tw)), @(end)];

    for (BlMiniButton *btn in _buttons) {
        int i = btn.which;
        double strong = [self strength:i];
        Spot o = p.b[i];
        NSRect box = [self boxOf:i];
        double disc = i == B_PLAY ? o.box : 0, shade = i == B_CLOSE ? 0.58 * beside : 0, bright = mix(i <= B_NEXT || i == B_CLOSE ? 0.92 : 0.72, 0.95, 1 - beside);
        // A little room round it for what grows under the pointer.
        btn.frame = NSInsetRect(box, -4, -4);
        btn.alphaValue = strong;
        btn.hidden = strong < 0.004;
        BOOL again = btn.glyph != o.sign || btn.disc != disc || btn.shade != shade || btn.bright != bright || btn.turn != s[PLAYS].at;
        btn.glyph = o.sign; btn.disc = disc; btn.shade = shade; btn.bright = bright; btn.turn = s[PLAYS].at;
        if (again || sized) btn.needsDisplay = YES;
    }
    if (_note) {
        double long_ = fmin(w - 16, _note.wide + 24), tall = fmin(28, h - 12), low = [self beside] ? (h - tall) / 2 : NSMaxY(a) - tall - fmax(10, fmin(16, h * 0.08));
        _note.frame = NSMakeRect(round((w - long_) / 2), round(low), round(long_), round(tall));
        _note.layer.cornerRadius = tall / 2;
        _note.text.frame = NSMakeRect(12, round((tall - 17) / 2), round(long_ - 24), 17);
    }
    // The ring round the sign for the video turns as long as one is looked for.
    NSRect ring = NSInsetRect([self boxOf:B_VIDEO], -1, -1);
    _wait.frame = ring;
    _wait.opacity = _video == 1 ? (float)[self strength:B_VIDEO] : 0;
    CGMutablePathRef arc = CGPathCreateMutable();
    CGPathAddArc(arc, NULL, ring.size.width / 2, ring.size.height / 2, fmax(1, ring.size.width / 2 - 1.5), 0, 4.2, false);
    _wait.path = arc;
    CGPathRelease(arc);
    [self placeVein];
    [CATransaction commit];
    if (sized || here < 1) [_panel invalidateShadow];
}

// The song's line: along the lower edge, or with some air round it.
- (NSRect)veinRect {
    NSRect r = _now.vein;
    double thick = r.size.height > 0.5 ? r.size.height + 2.5 * s[VEIN].at : 0;
    r.origin.y = _now.vein.origin.x < 1 ? NSMaxY(r) - thick : NSMidY(r) - thick / 2;
    r.size.height = thick;
    return r;
}
- (void)placeVein {
    double v = in01(s[VEIN].at), at = [self place01], in = in01(_now.vein.origin.x / 12);
    NSRect r = [self veinRect];
    double alpha = in01(mix(_now.line, 1, in01(s[HOT].at))) * (_any ? 1 : 0.4), round_ = r.size.height / 2 * in;
    _track.frame = r;
    _track.cornerRadius = round_;
    _track.opacity = (float)alpha;
    _done.frame = NSMakeRect(r.origin.x, r.origin.y, r.size.width * at, r.size.height);
    _done.cornerRadius = round_;
    _done.opacity = (float)alpha;
    _blood.frame = CGRectMake(0, 0, r.size.width * at, r.size.height);
    double d = 11 * v, x = r.origin.x + r.size.width * at;
    _head.frame = CGRectMake(fmin(fmax(x - d / 2, r.origin.x), NSMaxX(r) - d), NSMidY(r) - d / 2, d, d);
    _head.cornerRadius = d / 2;
    _head.opacity = (float)(alpha * v);
    NSString *t = time_of(at * _total);
    if (![_clock.stringValue isEqual:t]) _clock.stringValue = t;
    double cw = 60, cx = fmin(fmax(x - cw / 2, 4), self.bounds.size.width - cw - 4);
    _clock.frame = NSMakeRect(cx, r.origin.y - 23 - 2 * v, cw, 17);
    _clock.alphaValue = _any ? v * alpha * soft(0.6, 1, in01(s[FULL].at)) : 0;
    if (op_look.on) op_vein(_track, _done, _blood, _head, r, at, alpha);
}

// ---- moving

- (void)wake {
    if (_link || gone) return;
    NSScreen *screen = _panel.screen ?: NSScreen.mainScreen;
    _last = 0;
    _link = [screen displayLinkWithTarget:self selector:@selector(tick:)];
    [_link addToRunLoop:NSRunLoop.mainRunLoop forMode:NSRunLoopCommonModes];
}
- (void)tick:(CADisplayLink *)link {
    double t = link.timestamp, dt = _last ? fmin(t - _last, 0.05) : 1 / 120.0;
    _last = t;
    [self step:dt];
}
- (void)step:(double)dt {
    bool any = false;
    for (int i = 0; i < SPRINGS; i++) if (run(&s[i], dt, i <= H ? 0.05 : 0.0015)) any = true;
    for (BlMiniButton *b in _buttons) {
        Spring o = b.over, d = b.down;
        bool moved = run(&o, dt, 0.004);
        moved = run(&d, dt, 0.004) || moved;
        if (moved) { b.over = o; b.down = d; b.needsDisplay = YES; any = true; }
    }
    [self place];
    if (s[HERE].at == 0 && s[HERE].to == 0 && gone) { [self leave]; return; }
    if (!any) { [_link invalidate]; _link = nil; [self look]; }
}
// Where less is to move only what fades still does.
- (void)go:(int)what to:(double)to in:(double)time rest:(double)rest {
    if (bl_still() && (what <= SHAPE || what == PLAYS)) put(&s[what], to); else aim(&s[what], to, time, rest);
    [self wake];
}

- (NSScreen *)screenNow {
    NSPoint mid = NSMakePoint(s[X].at + s[W].at / 2, s[Y].at + s[H].at / 2);
    for (NSScreen *x in NSScreen.screens) if (NSPointInRect(mid, x.frame)) return x;
    return bl_video_window().screen ?: NSScreen.mainScreen;
}
- (double)ratio { return _film ? 16 / 9.0 : 1; }
// All of them at once and alike, so that together they stay one.
- (void)arrange:(int)how in:(double)time {
    if (how == _how && s[how].to == 1) return;
    _how = how;
    for (int a = ROW; a <= TALL; a++) [self go:a to:a == how ? 1 : 0 in:time rest:0.9];
    [self go:OVER to:0 in:0.2 rest:1];
    [self said];
}
- (NSSize)held:(NSSize)n {
    NSSize room = [self screenNow].visibleFrame.size;
    return NSMakeSize(round(within(n.width, LEAST_W, room.width)), round(within(n.height, LEAST_H, room.height)));
}
// To another size, from the corner of the screen it lies next to.
- (void)grow:(NSSize)n {
    n = [self held:n];
    NSRect room = NSInsetRect([self screenNow].visibleFrame, EDGE, EDGE);
    double x = s[X].to, y = s[Y].to, w = s[W].to, h = s[H].to;
    if (x + w / 2 > NSMidX(room)) x += w - n.width;
    if (y + h / 2 > NSMidY(room)) y += h - n.height;
    if (!bl_testing) {
        x = fmax(NSMinX(room), fmin(NSMaxX(room) - n.width, x));
        y = fmax(NSMinY(room), fmin(NSMaxY(room) - n.height, y));
    }
    [self go:X to:x in:0.46 rest:0.86];
    [self go:Y to:y in:0.46 rest:0.86];
    [self go:W to:n.width in:0.46 rest:0.86];
    [self go:H to:n.height in:0.46 rest:0.86];
    [self arrange:fits(n.width, n.height, [self ratio], 0) in:0.46];
    [self keep:n];
    bl_say(MOVED, 0);
    [self stir];
}
// What was chosen last, for the song and for its video apart.
- (void)keep:(NSSize)n {
    int k = _film ? 1 : 0;
    _size[k] = n;
    if (_how == FULL) _large[k] = n.width; else _small[k] = n;
}
// Only the picture, or what it was before.
- (void)zoom {
    int k = _film ? 1 : 0;
    if (_how != FULL) [self grow:NSMakeSize(_large[k], round(_large[k] / [self ratio]))]; else [self grow:_small[k]];
}
- (void)film:(BOOL)on {
    if (on == _film) return;
    _film = on;
    [self go:SHAPE to:on ? 1 : 0 in:0.46 rest:0.9];
    [self grow:_size[on ? 1 : 0]];
}

// ---- the pointer

- (NSPoint)pointer {
    NSPoint p = [_panel convertPointFromScreen:NSEvent.mouseLocation];
    return [self convertPoint:p fromView:nil];
}
// While nothing moves under it the pointer sends nothing; after a move it is asked where it is.
- (void)look {
    if (bl_testing || _drags || _pulls || _pressed >= 0) return;
    BOOL in = NSPointInRect([self pointer], self.bounds) && [NSWindow windowNumberAtPoint:NSEvent.mouseLocation belowWindowWithWindowNumber:0] == _panel.windowNumber;
    if (in != _inside) { _inside = in; if (in) [self at:[self pointer]]; [self stir]; }
}
// Shows the buttons; over a picture they go again when the pointer rests.
- (void)stir {
    NSUInteger k = ++_rest;
    BOOL signs = _film && (!_on || now_s() < _signUntil);
    BOOL show = _inside || _scrubs || (signs && _how == FULL);
    [self go:HOT to:show ? 1 : 0 in:show ? 0.24 : 0.36 rest:1];
    [self go:SIGN to:signs ? 1 : 0 in:signs ? 0.15 : 0.4 rest:1];
    double left = _film && _on && now_s() < _signUntil ? _signUntil - now_s() : _inside && _on && ![self beside] ? 2.8 : 0;
    if (left <= 0) return;
    __weak BlMiniView *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(left * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        BlMiniView *v = weak;
        if (!v || v.rest != k) return;
        if (v.on) [v go:SIGN to:0 in:0.4 rest:1];
        if (v.scrubs || v.under >= 0 || v.pressed >= 0 || [v beside]) return;
        [v go:HOT to:0 in:0.5 rest:1];
    });
}
- (int)buttonAt:(NSPoint)p {
    for (int i = 0; i < BUTTONS; i++) if ([self strength:i] > 0.3 && NSPointInRect(p, NSInsetRect([self boxOf:i], -1, -1))) return i;
    return -1;
}
- (BOOL)onVein:(NSPoint)p {
    NSRect r = [self veinRect];
    return _any && _total > 0 && r.size.height > 0 && p.y > NSMinY(r) - (r.origin.x < 1 ? 5 : 9) && p.y < NSMaxY(r) + 9 && p.x >= NSMinX(r) - 4 && p.x <= NSMaxX(r) + 4 && (_how != FULL || s[HOT].at > 0.3);
}
- (void)light:(int)b {
    if (b == _under) return;
    for (BlMiniButton *x in _buttons) if (x.which == b || x.which == _under) {
        Spring o = x.over;
        aim(&o, x.which == b ? 1 : 0, x.which == b ? 0.16 : 0.28, 1);
        x.over = o;
    }
    _under = b;
    [self wake];
}
// Which edges a press at `p` pulls. The song's line goes before the lower edge, but for its corners.
- (void)edgesAt:(NSPoint)p x:(NSInteger *)x y:(NSInteger *)y {
    double w = self.bounds.size.width, h = self.bounds.size.height, near = fmin(6, h * 0.1), far = fmin(20, fmin(w, h) * 0.22);
    *x = *y = 0;
    bool left = p.x < far, right = p.x > w - far, top = p.y < far, low = p.y > h - far;
    bool at = p.x < near || p.x > w - near || p.y < near || p.y > h - near;
    if (at && (left || right) && (top || low)) { *x = left ? -1 : 1; *y = top ? -1 : 1; return; }
    if (p.x < near) *x = -1; else if (p.x > w - near) *x = 1;
    else if (p.y < near) *y = -1; else if (p.y > h - (_how == FULL || _how == TALL ? near : 2)) *y = 1;
}
- (void)at:(NSPoint)p {
    NSInteger x, y;
    [self edgesAt:p x:&x y:&y];
    int b = x || y ? -1 : [self buttonAt:p];
    BOOL vein = b < 0 && !x && !y && [self onVein:p];
    [self light:b];
    [self go:VEIN to:vein || _scrubs ? 1 : 0 in:0.22 rest:0.9];
    [self go:OVER to:[self beside] && b < 0 && !x && !y && NSPointInRect(p, _art.frame) ? 1 : 0 in:0.22 rest:1];
    NSCursor *c = NSCursor.arrowCursor;
    if (x || y) {
        if (@available(macOS 15.0, *)) {
            NSCursorFrameResizePosition at = x < 0 ? y < 0 ? NSCursorFrameResizePositionTopLeft : y > 0 ? NSCursorFrameResizePositionBottomLeft : NSCursorFrameResizePositionLeft
                : x > 0 ? y < 0 ? NSCursorFrameResizePositionTopRight : y > 0 ? NSCursorFrameResizePositionBottomRight : NSCursorFrameResizePositionRight
                : y < 0 ? NSCursorFrameResizePositionTop : NSCursorFrameResizePositionBottom;
            c = [NSCursor frameResizeCursorFromPosition:at inDirections:NSCursorFrameResizeDirectionsAll];
        }
    } else if (b >= 0 || vein) c = NSCursor.pointingHandCursor;
    [c set];
}
- (void)mouseEntered:(NSEvent *)e { _inside = YES; [self at:[self convertPoint:e.locationInWindow fromView:nil]]; [self stir]; }
// The window with the keyboard hears of every move, also of those beside it.
- (void)mouseMoved:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    if (!NSPointInRect(p, self.bounds)) { if (_inside) [self mouseExited:e]; return; }
    _inside = YES;
    [self at:p];
    [self stir];
}
- (void)mouseExited:(NSEvent *)e {
    (void)e;
    if (_drags || _pulls || _scrubs || _pressed >= 0) return;
    _inside = NO;
    [self light:-1];
    [self go:VEIN to:0 in:0.3 rest:1];
    [self go:OVER to:0 in:0.3 rest:1];
    [NSCursor.arrowCursor set];
    [self stir];
}
- (void)press:(int)b down:(BOOL)down {
    BlMiniButton *x = _buttons[(NSUInteger)b];
    Spring d = x.down;
    aim(&d, down ? 1 : 0, down ? 0.12 : 0.34, down ? 1 : 0.5);
    x.down = d;
    [self wake];
}
- (double)along:(NSPoint)p { NSRect r = [self veinRect]; return in01((p.x - r.origin.x) / r.size.width); }
- (void)mouseDown:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    NSInteger x, y;
    [self edgesAt:p x:&x y:&y];
    _moved = NO;
    _grip = _grip0 = [_panel convertPointToScreen:e.locationInWindow];
    if (x || y) { _pulls = YES; _pullX = x; _pullY = y; _pulled = _panel.frame; return; }
    int b = [self buttonAt:p];
    if (b >= 0) { _pressed = b; [self press:b down:YES]; return; }
    if ([self onVein:p]) { _scrubs = YES; _scrub = [self along:p]; [self at:p]; [self wake]; return; }
    // Taken hold of, it stands where it is.
    _drags = YES;
    _pulled = _panel.frame;
    put(&s[X], s[X].at); put(&s[Y], s[Y].at);
    [_trail removeAllObjects];
}
- (void)mouseDragged:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil], g = [_panel convertPointToScreen:e.locationInWindow];
    if (_scrubs) { _scrub = [self along:p]; [self wake]; return; }
    if (_pressed >= 0) {
        BOOL on = NSPointInRect(p, NSInsetRect([self boxOf:_pressed], -8, -8));
        if (on != (_buttons[(NSUInteger)_pressed].down.to > 0.5)) [self press:_pressed down:on];
        return;
    }
    if (_pulls) { [self pullTo:g]; return; }
    if (!_drags) return;
    if (!_moved && hypot(g.x - _grip0.x, g.y - _grip0.y) < 3) return;
    _moved = YES;
    put(&s[X], _pulled.origin.x + g.x - _grip0.x);
    put(&s[Y], _pulled.origin.y + g.y - _grip0.y);
    [_trail addObject:@[@(e.timestamp), @(g.x), @(g.y)]];
    if (_trail.count > 12) [_trail removeObjectAtIndex:0];
    [self place];
}
- (void)mouseUp:(NSEvent *)e {
    NSPoint p = [self convertPoint:e.locationInWindow fromView:nil];
    if (_scrubs) {
        _scrubs = NO;
        _at = _scrub * _total;
        _since = now_s();
        bl_say(SEEK, _at / 1000);
        [self at:p];
        _inside = NSPointInRect(p, self.bounds);
        [self stir];
        return;
    }
    if (_pressed >= 0) {
        int b = _pressed;
        _pressed = -1;
        [self press:b down:NO];
        if (NSPointInRect(p, NSInsetRect([self boxOf:b], -8, -8))) [self pressed:b];
        _inside = NSPointInRect(p, self.bounds);
        if (_inside) [self at:p]; else [self mouseExited:e];
        return;
    }
    if (_pulls) { _pulls = NO; [self keep:NSMakeSize(s[W].to, s[H].to)]; bl_say(MOVED, 0); _inside = NSPointInRect(p, self.bounds); [self stir]; return; }
    if (!_drags) return;
    _drags = NO;
    if (_moved) { [self letGo:e.timestamp]; return; }
    // A press that moved nothing: a small cover opens, two on a large one make it small.
    if ([self beside] ? NSPointInRect(p, _art.frame) : e.clickCount == 2) [self zoom];
}
// Thrown, it goes on a little and comes to rest beside the screen's edge when that is near.
- (void)letGo:(double)now {
    double vx = 0, vy = 0;
    NSArray<NSNumber *> *a = nil, *z = _trail.lastObject;
    for (NSArray<NSNumber *> *x in _trail) if (now - x[0].doubleValue < 0.09) { a = x; break; }
    if (a && z && z[0].doubleValue - a[0].doubleValue > 0.005 && now - z[0].doubleValue < 0.06) {
        double dt = z[0].doubleValue - a[0].doubleValue;
        vx = (z[1].doubleValue - a[1].doubleValue) / dt; vy = (z[2].doubleValue - a[2].doubleValue) / dt;
    }
    NSRect room = NSInsetRect([self screenNow].visibleFrame, EDGE, EDGE);
    double x = s[X].at + vx * 0.13, y = s[Y].at + vy * 0.13, right = NSMaxX(room) - s[W].to, top = NSMaxY(room) - s[H].to;
    const double near = 34;
    x = x < NSMinX(room) + near ? NSMinX(room) : x > right - near ? right : x;
    y = y < NSMinY(room) + near ? NSMinY(room) : y > top - near ? top : y;
    s[X].speed = vx; s[Y].speed = vy;
    [self go:X to:x in:0.42 rest:0.9];
    [self go:Y to:y in:0.42 rest:0.9];
    bl_say(MOVED, 0);
    [self stir];
}
// To `n`, while the edges that aren't pulled stay. Near its own shape a picture that is alone keeps to it: so a cover is pulled
// larger by its corner without a thought, and into another arrangement by pulling on.
- (void)size:(NSSize)n from:(NSRect)was x:(NSInteger)px y:(NSInteger)py {
    double ratio = [self ratio], off = n.width / (n.height * ratio) - 1;
    if (px && py) {
        // The further from it, the less it holds: it lets go without a jerk.
        double holds = 1 - soft(0.07, 0.17, fabs(off)), w = (n.width + n.height * ratio) / 2;
        n = NSMakeSize(mix(n.width, w, holds), mix(n.height, w / ratio, holds));
    } else if (fabs(off) < 0.05) { if (px) n.width = n.height * ratio; else n.height = n.width / ratio; }
    n = [self held:n];
    double x = px < 0 ? NSMaxX(was) - n.width : NSMinX(was), y = py > 0 ? NSMaxY(was) - n.height : NSMinY(was);
    // A breath behind the pointer: enough that nothing jumps where the shape catches.
    double time = bl_still() ? 0 : 0.09;
    if (time > 0) { aim(&s[X], x, time, 1); aim(&s[Y], y, time, 1); aim(&s[W], n.width, time, 1); aim(&s[H], n.height, time, 1); }
    else { put(&s[X], x); put(&s[Y], y); put(&s[W], n.width); put(&s[H], n.height); }
    [self arrange:fits(n.width, n.height, ratio, _how) in:0.4];
    [self wake];
    if (time == 0) [self place];
}
- (void)pullTo:(NSPoint)g {
    double dx = (g.x - _grip0.x) * _pullX, dy = -(g.y - _grip0.y) * _pullY;
    [self size:NSMakeSize(_pulled.size.width + dx, _pulled.size.height + dy) from:_pulled x:_pullX y:_pullY];
}
// Two fingers make it larger and smaller as it is.
- (void)magnifyWithEvent:(NSEvent *)e {
    NSRect was = NSMakeRect(s[X].to, s[Y].to, s[W].to, s[H].to), room = [self screenNow].visibleFrame;
    double k = 1 + e.magnification;
    [self size:NSMakeSize(was.size.width * k, was.size.height * k) from:was x:NSMidX(was) > NSMidX(room) ? -1 : 1 y:NSMidY(was) > NSMidY(room) ? 1 : -1];
    if (e.phase == NSEventPhaseEnded) { [self keep:NSMakeSize(s[W].to, s[H].to)]; bl_say(MOVED, 0); }
}

- (void)pressed:(int)b {
    switch (b) {
        case B_BEFORE: if (_any) bl_say(BEFORE, 0); break;
        case B_PLAY: if (_any) bl_say(TOGGLE, 0); break;
        case B_NEXT: if (_any) bl_say(NEXT, 0); break;
        case B_VIDEO: bl_say(VIDEO, 0); break;
        case B_ZOOM: [self zoom]; break;
        default: bl_say(CLOSED, 0); break;
    }
}

// ---- keys, once it was pressed on

- (BOOL)performKeyEquivalent:(NSEvent *)e {
    if (!(e.modifierFlags & NSEventModifierFlagCommand)) return NO;
    unichar c = e.charactersIgnoringModifiers.length ? [e.charactersIgnoringModifiers characterAtIndex:0] : 0;
    if (c == NSLeftArrowFunctionKey) { [self pressed:B_BEFORE]; return YES; }
    if (c == NSRightArrowFunctionKey) { [self pressed:B_NEXT]; return YES; }
    if (c == NSUpArrowFunctionKey) { bl_say(LOUDER, 0); return YES; }
    if (c == NSDownArrowFunctionKey) { bl_say(QUIETER, 0); return YES; }
    if (c == 'w') { [self pressed:B_CLOSE]; return YES; }
    return NO;
}
- (void)keyDown:(NSEvent *)e {
    unichar c = e.charactersIgnoringModifiers.length ? [e.charactersIgnoringModifiers characterAtIndex:0] : 0;
    switch (c) {
        case ' ': if (!e.isARepeat) [self pressed:B_PLAY]; break;
        case 27: [self pressed:B_CLOSE]; break;
        case 'v': if (!e.isARepeat && (_mayWatch || _video)) [self pressed:B_VIDEO]; break;
        case 'z': case 'f': if (!e.isARepeat) [self pressed:B_ZOOM]; break;
        case 'l': if (!e.isARepeat && _film) bl_say(CAPTIONS, 0); break;
        case NSLeftArrowFunctionKey: bl_say(STEP, -5); break;
        case NSRightArrowFunctionKey: bl_say(STEP, 5); break;
        default: break; // no sound for a key that does nothing here
    }
}

// ---- what is told of the song

static void move(CALayer *l, NSString *what, double from, double to, double time, double after, CAMediaTimingFunction *how) {
    CABasicAnimation *a = [CABasicAnimation animationWithKeyPath:what];
    a.fromValue = @(from); a.toValue = @(to); a.duration = time;
    a.beginTime = after > 0 ? [l convertTime:CACurrentMediaTime() fromLayer:nil] + after : 0;
    a.fillMode = kCAFillModeBoth; a.removedOnCompletion = NO; a.timingFunction = how;
    [l addAnimation:a forKey:what];
}
- (void)title:(NSString *)title by:(NSString *)by step:(int)step {
    BlMiniText *old = _names, *n = [[BlMiniText alloc] initWithTitle:title by:by];
    if ([old.title.stringValue isEqual:title] && [old.by.stringValue isEqual:by]) return;
    _names = n;
    [_lines addSubview:n];
    _lines.toolTip = by.length ? [NSString stringWithFormat:@"%@ — %@", title, by] : nil;
    if (!old) return;
    // The next one comes from the right, the one before from the left.
    double way = bl_still() || !step ? 0 : step > 0 ? 1 : -1;
    CAMediaTimingFunction *out = [CAMediaTimingFunction functionWithControlPoints:0.4 :0 :1 :1], *in = [CAMediaTimingFunction functionWithControlPoints:0.16 :1 :0.3 :1];
    move(old.layer, @"opacity", 1, 0, 0.12, 0, out);
    if (way) move(old.layer, @"transform.translation.x", 0, -12 * way, 0.12, 0, out);
    move(n.layer, @"opacity", 0, 1, 0.34, 0.1, in);
    if (way) move(n.layer, @"transform.translation.x", 24 * way, 0, 0.5, 0.1, in);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 160 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [old removeFromSuperview]; });
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 700 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [n.layer removeAllAnimations]; });
}
- (void)cover:(CGImageRef)image {
    CALayer *old = _picture, *n = [CALayer layer];
    n.contentsScale = _panel.backingScaleFactor ?: 2;
    n.contentsGravity = kCAGravityResizeAspectFill;
    n.minificationFilter = kCAFilterTrilinear;
    if (image) n.contents = (__bridge id)image; else {
        // Nothing to show: the sign for music on the same dark.
        n.contents = [NSImage imageWithSize:NSMakeSize(300, 300) flipped:YES drawingHandler:^BOOL(NSRect r) { [ink(0x1d1617, 1) set]; NSRectFill(r); sign(@"music.note", NSMakePoint(150, 150), 96, TEXT, 0.16); return YES; }];
    }
    NSRect a = _art.bounds;
    double most = fmax(a.size.width, a.size.height);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    n.frame = CGRectMake((a.size.width - most) / 2, (a.size.height - most) / 2, most, most);
    [_art.layer addSublayer:n];
    _picture = n;
    CGImageRef ground = image ? ground_of(image) : NULL;
    if (old) {
        CATransition *f = [CATransition animation];
        f.duration = 0.6;
        [_back addAnimation:f forKey:@"contents"];
        CAMediaTimingFunction *in = [CAMediaTimingFunction functionWithControlPoints:0.22 :0.8 :0.3 :1];
        move(n, @"opacity", 0, 1, 0.42, 0, in);
        if (!bl_still()) move(n, @"transform.scale", 1.09, 1, 0.75, 0, in);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 480 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [old removeFromSuperlayer]; });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 900 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [n removeAllAnimations]; });
    }
    _back.contents = (__bridge id)ground;
    CGImageRelease(ground);
    [CATransaction commit];
}
// Says something for a moment: in the artist's place, or, where only the picture is, on it.
- (void)note:(NSString *)what {
    if (!what.length) return;
    BlMiniNote *old = _note, *n = [[BlMiniNote alloc] initWithText:what];
    _note = n;
    old.alphaValue = 0;
    [old removeFromSuperview];
    [_all addSubview:n];
    [self place];
    CAMediaTimingFunction *in = [CAMediaTimingFunction functionWithControlPoints:0.16 :1 :0.3 :1];
    move(n.layer, @"opacity", 0, 1, 0.3, 0, in);
    if (!bl_still()) move(n.layer, @"transform.translation.y", 8, 0, 0.45, 0, in);
    __weak BlMiniView *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 2600 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        move(n.layer, @"opacity", 1, 0, 0.3, 0, in);
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 320 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [n removeFromSuperview]; if (weak.note == n) weak.note = nil; });
    });
}
- (void)run {
    // Four times a second is less than a pixel each: the line glides.
    BOOL shall = _on && !_waits && !gone;
    if (shall == (_beat != nil)) return;
    if (!shall) { dispatch_source_cancel(_beat); _beat = nil; return; }
    _beat = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    __weak BlMiniView *weak = self;
    dispatch_source_set_event_handler(_beat, ^{
        BlMiniView *v = weak;
        if (!v || v.link || (v.panel.occlusionState & NSWindowOcclusionStateVisible) == 0) return;
        if (v.how == FULL && v->s[HOT].at == 0) return;
        [CATransaction begin];
        [CATransaction setDisableActions:YES];
        [v placeVein];
        [CATransaction commit];
    });
    dispatch_source_set_timer(_beat, dispatch_time(DISPATCH_TIME_NOW, 0), 250 * NSEC_PER_MSEC, 30 * NSEC_PER_MSEC);
    dispatch_resume(_beat);
}
- (void)on:(BOOL)on at:(double)at total:(double)total video:(int32_t)video may:(BOOL)may any:(BOOL)any waits:(BOOL)waits {
    BOOL first = _since == 0, was = _on, looked = _video == 1;
    int32_t had = _video;
    _on = on; _at = at; _total = total; _since = now_s(); _mayWatch = may; _any = any; _waits = waits; _video = video;
    if (first) { put(&s[PLAYS], on ? 1 : 0); } else if (was != on) [self go:PLAYS to:on ? 1 : 0 in:0.3 rest:0.8];
    if ((video == 2 && had != 2) || (video == 2 && on && !was)) {
        // YouTube draws its own sign over a video that begins, for three seconds: ours lies over it so long.
        _signUntil = now_s() + 2.9;
    }
    [self go:SEEN to:video == 2 ? 1 : 0 in:video == 2 ? 0.4 : 0.16 rest:1];
    // Between two songs it stays the video's.
    if (video != 1) [self film:video == 2];
    if (looked != (video == 1)) {
        if (video == 1) {
            CABasicAnimation *turn = [CABasicAnimation animationWithKeyPath:@"transform.rotation.z"];
            turn.toValue = @(2 * M_PI); turn.duration = 0.95; turn.repeatCount = HUGE_VALF;
            [_wait addAnimation:turn forKey:@"turn"];
        } else [_wait removeAnimationForKey:@"turn"];
    }
    [self said];
    [self run];
    if (first || was != on || had != video) [self stir]; else [self wake];
}

// ---- comes and goes

- (void)arrive {
    put(&s[HERE], 0);
    [self place];
    _panel.alphaValue = 0;
    [_panel orderFrontRegardless];
    if (bl_still()) aim(&s[HERE], 1, 0.2, 1); else aim(&s[HERE], 1, 0.36, 0.78);
    [self wake];
    [self look];
}
- (void)close {
    if (gone) return;
    aim(&s[HERE], 0, 0.2, 1);
    [self wake];
    gone = YES;
    [self run];
    BlMiniView *me = self; // until it is out of sight
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 500 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ [me leave]; });
}
- (void)leave {
    if (!_panel) return;
    [_link invalidate];
    _link = nil;
    [_panel orderOut:nil];
    _panel.contentView = [[NSView alloc] init];
    _panel = nil;
}
@end

static BlMiniView *g_mini;

// What is kept of it, `PLACE` numbers: a corner of it on the screen and which one (1 right, 2 top); how large it is with the
// song and with its video; how wide with only the picture of each; how large when it isn't only that.
enum { PLACE = 13 };
// `at` is what `bl_mini_place` told the last time. All zero the first time: then it opens as a card at the lower right of the
// screen the window is on. `film` is 1 when it opens with the video.
void bl_mini_open(int32_t film, const double *at, uint64_t n, const uint8_t *fonts, uint64_t fn) {
    if (g_mini) return;
    @autoreleasepool {
        g_fonts = text(fonts, fn);
        BlMiniView *v = [[BlMiniView alloc] init];
        bool had = n >= PLACE && at[3] > 0;
        #define SIZE(i, w, h) (had && at[i] >= LEAST_W && at[(i) + 1] >= LEAST_H ? NSMakeSize(at[i], at[(i) + 1]) : NSMakeSize(w, h))
        v->_size[0] = SIZE(3, FIRST_CARD.width, FIRST_CARD.height);
        v->_size[1] = SIZE(5, 480, 270);
        v->_small[0] = SIZE(9, FIRST_CARD.width, FIRST_CARD.height);
        v->_small[1] = SIZE(11, 432, 112);
        #undef SIZE
        if (op_look.on && !had) { v->_size[0] = v->_small[0] = NSMakeSize(300, 412); v->_size[1] = v->_small[1] = NSMakeSize(480, 354); }
        v->_large[0] = had && at[7] >= LEAST_W ? at[7] : 300;
        v->_large[1] = had && at[8] >= LEAST_W ? at[8] : 480;
        v.film = film != 0;
        BlMiniPanel *p = [[BlMiniPanel alloc] initWithContentRect:v.frame styleMask:NSWindowStyleMaskBorderless | NSWindowStyleMaskNonactivatingPanel backing:NSBackingStoreBuffered defer:NO];
        p.releasedWhenClosed = NO;
        p.level = NSFloatingWindowLevel;
        p.collectionBehavior = NSWindowCollectionBehaviorCanJoinAllSpaces | NSWindowCollectionBehaviorFullScreenAuxiliary | NSWindowCollectionBehaviorIgnoresCycle;
        p.opaque = NO;
        p.backgroundColor = NSColor.clearColor;
        p.hasShadow = YES;
        p.hidesOnDeactivate = NO;
        p.becomesKeyOnlyIfNeeded = NO;
        p.allowsToolTipsWhenApplicationIsInactive = YES;
        p.title = @"Mini Player";
        p.accessibilityLabel = @"Mini Player";
        p.appearance = [NSAppearance appearanceNamed:NSAppearanceNameDarkAqua];
        NSView *home = [[NSView alloc] initWithFrame:v.frame];
        home.wantsLayer = YES;
        p.contentView = home;
        [home addSubview:v];
        v.panel = p;
        p.initialFirstResponder = v;
        [p makeFirstResponder:v];
        NSScreen *screen = bl_video_window().screen ?: NSScreen.mainScreen, *there = nil;
        if (had) for (NSScreen *q in NSScreen.screens) if (NSPointInRect(NSMakePoint(at[0], at[1]), NSInsetRect(q.frame, -2, -2))) there = q;
        NSRect room = NSInsetRect((there ?: screen).visibleFrame, EDGE, EDGE);
        NSSize size = v->_size[film ? 1 : 0];
        size = NSMakeSize(fmin(size.width, room.size.width), fmin(size.height, room.size.height));
        double x = NSMaxX(room) - size.width, y = NSMinY(room);
        if (there) {
            int corner = (int)at[2];
            x = within(corner & 1 ? at[0] - size.width : at[0], NSMinX(room), NSMaxX(room) - size.width);
            y = within(corner & 2 ? at[1] - size.height : at[1], NSMinY(room), NSMaxY(room) - size.height);
        }
        if (bl_testing) { x = -4000; y = -4000; }
        put(&v->s[X], x); put(&v->s[Y], y); put(&v->s[W], size.width); put(&v->s[H], size.height);
        put(&v->s[SHAPE], film ? 1 : 0);
        v.how = fits(size.width, size.height, v.ratio, 0);
        put(&v->s[v.how], 1);
        g_mini = v;
        op_mini_dress();
        [v said];
        [v arrive];
    }
}
void bl_mini_close(void) {
    BlMiniView *v = g_mini;
    g_mini = nil;
    [v close];
}
// The corner it tells is the one next to the screen's: from there it grows.
void bl_mini_place(double *out, uint64_t n) {
    BlMiniView *v = g_mini;
    if (!v || n < PLACE) return;
    NSRect room = [v screenNow].visibleFrame;
    double x = v->s[X].to, y = v->s[Y].to, w = v->s[W].to, h = v->s[H].to;
    bool right = x + w / 2 > NSMidX(room), top = y + h / 2 > NSMidY(room);
    double all[PLACE] = { right ? x + w : x, top ? y + h : y, (right ? 1 : 0) + (top ? 2 : 0),
        v->_size[0].width, v->_size[0].height, v->_size[1].width, v->_size[1].height, v->_large[0], v->_large[1],
        v->_small[0].width, v->_small[0].height, v->_small[1].width, v->_small[1].height };
    memcpy(out, all, sizeof all);
}
// `step` is 1 for the next song, -1 for the one before, 0 for another.
void bl_mini_song(const uint8_t *title, uint64_t tn, const uint8_t *by, uint64_t bn, int32_t step) {
    @autoreleasepool { [g_mini title:tn ? text(title, tn) : @"Nothing plays yet" by:text(by, bn) step:step]; }
}
// Its cover, `side` pixels wide and high; 0 when it has none.
void bl_mini_art(const uint8_t *rgba, uint64_t n, uint32_t side) {
    if (!g_mini) return;
    @autoreleasepool {
        CGImageRef i = NULL;
        if (side && n == (uint64_t)side * side * 4) {
            CGDataProviderRef p = CGDataProviderCreateWithCFData((__bridge CFDataRef)[NSData dataWithBytes:rgba length:n]);
            CGColorSpaceRef c = CGColorSpaceCreateWithName(kCGColorSpaceSRGB);
            i = CGImageCreate(side, side, 8, 32, side * 4, c, kCGImageAlphaPremultipliedLast | (CGBitmapInfo)kCGBitmapByteOrder32Big, p, NULL, true, kCGRenderingIntentDefault);
            CGColorSpaceRelease(c);
            CGDataProviderRelease(p);
        }
        [g_mini cover:i];
        CGImageRelease(i);
    }
}
// `what`: 1 it plays, 2 it may have a video, 4 there is a song, 8 the song is still on its way.
void bl_mini_state(int32_t what, double at, double total, int32_t video) {
    [g_mini on:what & 1 at:at total:total video:video may:(what & 2) != 0 any:(what & 4) != 0 waits:(what & 8) != 0];
}
void bl_mini_note(const uint8_t *what, uint64_t n) { @autoreleasepool { [g_mini note:text(what, n)]; } }
// Where the video's view belongs while the mini player is open.
NSView *bl_mini_stage(void) { return g_mini.screen; }

// The window's own clock rests while nobody sees it. What waits for the video needs one all the same.
void bl_mini_beat(double ms) {
    static dispatch_source_t beat;
    static double had;
    if (ms == had) return;
    had = ms;
    if (!beat) {
        beat = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        dispatch_source_set_event_handler(beat, ^{ bl_wake(); });
        dispatch_resume(beat);
    }
    dispatch_source_set_timer(beat, ms > 0 ? dispatch_time(DISPATCH_TIME_NOW, 0) : DISPATCH_TIME_FOREVER, ms > 0 ? (uint64_t)(ms * NSEC_PER_MSEC) : DISPATCH_TIME_FOREVER, NSEC_PER_MSEC);
}

// In the colour of the record, when the window is ours.
void op_mini_dress(void) {
    if (!g_mini || !op_look.on) return;
    g_mini.all.layer.backgroundColor = ink(op_look.ground, 1).CGColor;
    g_mini.back.hidden = g_mini.lift.hidden = g_mini.rim.hidden = YES;
    [g_mini place];
}

// ---- for tests

BlMiniView *bl_mini_view(void) { return g_mini; }
// A press on the button with this number, as the pointer makes one.
void bl_mini_press(int32_t which) { [g_mini pressed:which]; }
