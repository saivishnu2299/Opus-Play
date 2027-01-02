// One request owns one web view. Only the iframe plays; no media bytes cross the bridge.
// All session state is confined to the main queue.
#import <Cocoa/Cocoa.h>
#import <CommonCrypto/CommonDigest.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <QuartzCore/QuartzCore.h>
#import <WebKit/WebKit.h>
#include <math.h>

extern NSWindow *bl_video_window(void);
extern void bl_wake(void);
extern void bl_lights(int32_t on);
extern NSView *bl_mini_stage(void);
#include "../opus/look.h"

// What `bl_video_poll` answers; the page tells the ones from READY on.
enum { LOADING = 0, READY = 1, PLAYING = 2, PAUSED = 3, ENDED = 4, OVER_EARLY = 6,
       FAILED = -1, CANCELLED = -2, NOTHING = -3, BAD_LINK = -4, TOO_SHORT = -5, OFFLINE = -6, REFUSED = -7 };

// It lies over the window and can be seen through: the pointer is its own only where the picture is. The keys
// stay with the window always.
@interface BlVideoView : WKWebView
@property(nonatomic) BOOL shown;
@property(nonatomic) NSRect solid;
@end
@implementation BlVideoView
- (NSView *)hitTest:(NSPoint)p { return _shown && NSPointInRect(p, _solid) ? [super hitTest:p] : nil; }
- (BOOL)acceptsFirstResponder { return NO; }
- (BOOL)becomeFirstResponder { return NO; }
- (BOOL)acceptsFirstMouse:(NSEvent *)e { (void)e; return YES; }
@end

@interface BlVideo : NSObject <WKScriptMessageHandler, WKNavigationDelegate>
@property(nonatomic, strong) JSContext *rules;
@property(nonatomic, strong) NSDictionary *song, *plan;
@property(nonatomic, copy) NSString *track, *video;
@property(nonatomic, strong) NSArray<NSString *> *others;
@property(nonatomic, strong) NSArray *rows;
@property(nonatomic, strong) NSMutableArray<NSString *> *early; // what the page is told before it is there
@property(nonatomic, strong) BlVideoView *view;
@property(nonatomic, strong) NSURLSession *http;
@property(nonatomic, strong) NSAlert *sheet;
@property(nonatomic) NSRect frame, solid;
@property(nonatomic, copy) NSDictionary *look;
@property(nonatomic, copy) NSArray *words; // what is sung, [ms, words], and whether it shows over the picture
@property(nonatomic) BOOL captions, mini;
@property(nonatomic) int32_t wish;
@property(nonatomic) double wished;
@property(nonatomic) int32_t state;
@property(nonatomic) double position;
@property(nonatomic) BOOL started, shaded, left, options, byHand;
@property(nonatomic) NSUInteger timer;
@property(nonatomic) int32_t told; // whether the song played when the page heard of it last
@end

static BlVideo *current;
static NSString *const handler = @"bloodify";
static NSString *resource(NSString *name, NSString *ext) {
    NSURL *url = [NSBundle.mainBundle URLForResource:name withExtension:ext subdirectory:@"Video"];
    // A test of the window has no bundle; it says where the pages are.
    if (!url && getenv("BL_VIDEO")) url = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%s/%@.%@", getenv("BL_VIDEO"), name, ext]];
    return url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil;
}
// The window's own type, for what is written on the picture.
static NSString *typeface(void) {
    NSMutableString *css = NSMutableString.new;
    for (NSArray *f in @[@[@"Geist", @"geist-half", @600], @[@"Geist", @"geist-regular", @400], @[@"Bloodify", @"serif-title", @400]]) {
        NSData *font = [NSData dataWithContentsOfURL:[NSBundle.mainBundle URLForResource:f[1] withExtension:@"ttf" subdirectory:@"fonts"] ?: [NSURL fileURLWithPath:@"/"]];
        if (font) [css appendFormat:@"@font-face{font-family:%@;font-weight:%@;src:url(data:font/ttf;base64,%@)}", f[0], f[2], [font base64EncodedStringWithOptions:0]];
    }
    return css;
}
static NSString *stringOf(const uint8_t *s, uint64_t n) {
    return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] ?: @"";
}

// ---- the matches that were found, kept in one small file: track -> {id, pairs, end, hand, at}

static const NSUInteger MOST = 3000;
static const double STALE = 60 * 86400; // then YouTube is asked again; if it doesn't answer, the old one still holds
static NSString *g_file;
static NSMutableDictionary<NSString *, NSDictionary *> *g_kept;

static NSMutableDictionary *kept(void) {
    if (g_kept) return g_kept;
    NSData *data = g_file ? [NSData dataWithContentsOfFile:g_file] : nil;
    id all = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
    g_kept = [all isKindOfClass:NSMutableDictionary.class] ? all : NSMutableDictionary.new;
    for (NSString *k in g_kept.allKeys) if (![g_kept[k] isKindOfClass:NSDictionary.class] || ![g_kept[k][@"id"] isKindOfClass:NSString.class]) [g_kept removeObjectForKey:k];
    return g_kept;
}
static void keep(NSString *track, NSDictionary *match) {
    NSMutableDictionary *all = kept();
    if (match) {
        NSMutableDictionary *m = match.mutableCopy;
        m[@"at"] = @((int64_t)NSDate.date.timeIntervalSince1970);
        all[track] = m;
    } else [all removeObjectForKey:track];
    if (all.count > MOST) {
        NSArray *old = [all keysSortedByValueUsingComparator:^(NSDictionary *a, NSDictionary *b) { return [a[@"at"] compare:b[@"at"]]; }];
        [all removeObjectsForKeys:[old subarrayWithRange:NSMakeRange(0, all.count - MOST)]];
    }
    NSData *data = [NSJSONSerialization dataWithJSONObject:all options:NSJSONWritingSortedKeys error:nil];
    if (g_file) [data writeToFile:g_file atomically:YES];
}
void bl_video_home(const uint8_t *dir, uint64_t n) {
    g_file = [stringOf(dir, n) stringByAppendingPathComponent:@"videos.json"];
    g_kept = nil;
}

@implementation BlVideo
- (void)finish:(int32_t)state {
    if (current != self || _state < 0 || _state == ENDED || _state == OVER_EARLY) return;
    _timer++;
    _state = state;
    bl_wake();
}
- (void)arm:(int)seconds {
    NSUInteger token = ++_timer;
    __weak BlVideo *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds * (int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        BlVideo *v = weak;
        if (v && v == current && v.timer == token) [v finish:FAILED];
    });
}
- (JSValue *)rule:(NSString *)name args:(NSArray *)args { return [_rules[@"BloodifyVideo"] invokeMethod:name withArguments:args]; }
- (JSValue *)parse:(NSData *)data {
    NSString *text = data ? [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding] : nil;
    JSValue *v = text ? [_rules[@"JSON"] invokeMethod:@"parse" withArguments:@[text]] : nil;
    if (_rules.exception) { _rules.exception = nil; return nil; }
    return v;
}
// `done` gets nothing when there was no good answer. It is not called once the request is over.
- (void)fetch:(NSString *)url post:(NSDictionary *)body within:(double)seconds done:(void (^)(NSData *, NSInteger))done {
    NSURL *u = [NSURL URLWithString:url];
    if (!u) { done(nil, 0); return; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:u];
    request.timeoutInterval = seconds;
    if (body) {
        request.HTTPMethod = @"POST";
        request.HTTPBody = [NSJSONSerialization dataWithJSONObject:body options:0 error:nil];
        [request setValue:@"application/json" forHTTPHeaderField:@"Content-Type"];
    }
    if (!_http) {
        NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        cfg.URLCache = nil;
        cfg.HTTPCookieStorage = nil;
        _http = [NSURLSession sessionWithConfiguration:cfg delegate:nil delegateQueue:NSOperationQueue.mainQueue];
    }
    [[_http dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *res, NSError *error) {
        if (current != self || self.state < 0) return;
        NSInteger code = error ? 0 : [(NSHTTPURLResponse *)res statusCode];
        done(code == 200 && data.length < 8000000 ? data : nil, code);
        }] resume];
}
static NSString *escaped(NSString *s) {
    NSMutableCharacterSet *ok = NSCharacterSet.alphanumericCharacterSet.mutableCopy;
    [ok formIntersectionWithCharacterSet:[NSCharacterSet characterSetWithRange:NSMakeRange(0, 128)]];
    return [s stringByAddingPercentEncodingWithAllowedCharacters:ok] ?: @"";
}

// ---- which video

- (void)find {
    NSDictionary *old = kept()[_track];
    double age = NSDate.date.timeIntervalSince1970 - [old[@"at"] doubleValue];
    if (_options) { [self search:^{ [self choose]; }]; return; }
    if (old && ([old[@"hand"] boolValue] || age < STALE)) { [self use:old]; return; }
    [self search:^{
        if (self.others.count) { NSString *id = self.others[0]; self.others = [self.others subarrayWithRange:NSMakeRange(1, self.others.count - 1)]; [self load:id]; }
        else if (old) [self use:old];
        else [self finish:self.rows ? NOTHING : OFFLINE];
    }];
}
- (void)use:(NSDictionary *)match {
    _byHand = [match[@"hand"] boolValue];
    if (match[@"pairs"]) _plan = @{@"pairs": match[@"pairs"], @"end": match[@"end"] ?: @0, @"total": _song[@"ms"]};
    [self load:match[@"id"]];
}
- (void)search:(void (^)(void))done {
    // What YouTube's own page asks, as somebody who isn't signed in. No key; nothing of the account goes along.
    NSDictionary *body = @{@"context": @{@"client": @{@"clientName": @"WEB", @"clientVersion": @"2.20240101.00.00", @"hl": @"en", @"gl": NSLocale.currentLocale.countryCode ?: @"US"}},
        @"query": [[self rule:@"query" args:@[_song]] toString], @"params": @"EgIQAQ=="};
    [self fetch:@"https://www.youtube.com/youtubei/v1/search?prettyPrint=false" post:body within:7 done:^(NSData *data, NSInteger code) {
        JSValue *answer = [self parse:data];
        NSDictionary *found = answer ? [[self rule:@"select" args:@[self.song, answer]] toDictionary] : nil;
        if ([found[@"rows"] count]) {
            self.others = found[@"ids"]; self.rows = found[@"rows"];
            done();
        } else if (code == 0) done(); // no network
        else [self searchElsewhere:done];
    }];
}
// YouTube refuses for a while, or its answer looks different by now.
- (void)searchElsewhere:(void (^)(void))done {
    NSString *what = [[self rule:@"lookup" args:@[_song]] toString];
    NSString *url = [@"https://www.wikidata.org/w/api.php?action=query&format=json&formatversion=2&generator=search&gsrlimit=4&prop=revisions&rvprop=content&rvslots=main&gsrsearch=" stringByAppendingString:escaped(what)];
    [self fetch:url post:nil within:7 done:^(NSData *data, NSInteger code) {
        (void)code;
        JSValue *answer = [self parse:data];
        NSArray *ids = answer ? [[self rule:@"curated" args:@[self.song, answer]] toArray] : nil;
        if (!ids.count) { if (answer) self.rows = @[]; done(); return; }
        NSMutableArray *told = NSMutableArray.new;
        __block NSUInteger open = ids.count;
        for (NSString *id in ids) {
            NSString *ask = [@"https://www.youtube.com/oembed?format=json&url=" stringByAppendingString:escaped([@"https://www.youtube.com/watch?v=" stringByAppendingString:id])];
            [self fetch:ask post:nil within:5 done:^(NSData *data, NSInteger code) {
                (void)code;
                NSDictionary *t = data ? [NSJSONSerialization JSONObjectWithData:data options:NSJSONReadingMutableContainers error:nil] : nil;
                if ([t isKindOfClass:NSMutableDictionary.class]) { ((NSMutableDictionary *)t)[@"id"] = id; [told addObject:t]; }
                if (--open) return;
                NSDictionary *found = [[self rule:@"confirm" args:@[self.song, told]] toDictionary];
                self.others = found[@"ids"]; self.rows = found[@"rows"] ?: @[];
                done();
            }];
        }
    }];
}

// ---- its scenes

- (void)scenes {
    if (_plan) { [self tell:@"plan" args:@[_plan]]; return; }
    NSString *video = _video;
    NSData *bytes = [video dataUsingEncoding:NSUTF8StringEncoding];
    uint8_t sum[CC_SHA256_DIGEST_LENGTH];
    CC_SHA256(bytes.bytes, (CC_LONG)bytes.length, sum);
    // Only the beginning of the hash: SponsorBlock doesn't learn which video it is.
    NSString *url = [NSString stringWithFormat:@"https://sponsor.ajay.app/api/skipSegments/%02x%02x%x?category=music_offtopic", sum[0], sum[1], sum[2] >> 4];
    [self fetch:url post:nil within:3 done:^(NSData *data, NSInteger code) {
        if (![video isEqual:self.video] || self.plan) return;
        JSValue *answer = [self parse:data];
        NSDictionary *s = [[self rule:@"scenes" args:@[answer ?: @[], video, self.song[@"ms"]]] toDictionary];
        self.plan = @{@"pairs": s[@"pairs"], @"end": s[@"end"], @"total": self.song[@"ms"]};
        // Without an answer it plays all the same, and asks again the next time.
        NSMutableDictionary *m = @{@"id": video}.mutableCopy;
        if (answer || code == 404) { m[@"pairs"] = s[@"pairs"]; m[@"end"] = s[@"end"]; }
        if (self.byHand) m[@"hand"] = @YES;
        keep(self.track, m);
        [self tell:@"plan" args:@[self.plan]];
    }];
}

// ---- the page

// Loaded at once: YouTube's script comes while the search still runs.
- (BOOL)prepare {
    NSString *html = resource(@"player", @"html"), *logic = resource(@"match", @"js"), *player = resource(@"player", @"js");
    if (!html || !logic || !player) return NO;
    html = [html stringByReplacingOccurrencesOfString:@"/* FONT */" withString:typeface()];
    html = [html stringByReplacingOccurrencesOfString:@"/* MATCH */" withString:logic];
    html = [html stringByReplacingOccurrencesOfString:@"/* PLAYER */" withString:[player stringByAppendingString:op_film()]];
    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    [config.userContentController addScriptMessageHandler:self name:handler];
    _view = [[BlVideoView alloc] initWithFrame:_frame configuration:config];
    _view.navigationDelegate = self;
    _view.alphaValue = 0;
    _view.solid = _solid;
    // Seen through where there is no picture. There is no other way to say so on a Mac.
    @try { [_view setValue:@NO forKey:@"drawsBackground"]; } @catch (NSException *e) { (void)e; }
    _view.underPageBackgroundColor = NSColor.clearColor;
    _early = NSMutableArray.new;
    [self js:@"names" args:@[_song[@"title"], _song[@"artist"], _song[@"ms"]]];
    if (_look) [self js:@"look" args:@[_look]];
    if (_words) [self js:@"words" args:@[_words, @(_captions)]];
    [self hang:_mini && bl_mini_stage() ? bl_mini_stage() : bl_video_window().contentView];
    // YouTube requires the native app ID as the base URL for a local wrapper.
    NSString *base = [NSString stringWithFormat:@"https://%@/", NSBundle.mainBundle.bundleIdentifier ?: @"com.awesamarth.bloodify"];
    [_view loadHTMLString:html baseURL:[NSURL URLWithString:base]];
    return YES;
}
// Into one of the windows. In the mini player it is always as large as its place there, which grows and shrinks while the
// large window's clock may rest.
- (void)hang:(NSView *)parent {
    if (_view.superview != parent) [parent addSubview:_view positioned:NSWindowAbove relativeTo:nil];
    _view.autoresizingMask = _mini ? NSViewWidthSizable | NSViewHeightSizable : NSViewNotSizable;
    if (_mini) _view.frame = _frame = parent.bounds;
}
- (void)load:(NSString *)video {
    NSString *checked = [[self rule:@"videoID" args:@[video ?: @""]] toString];
    if (!checked.length || ![checked isEqual:video]) { [self finish:BAD_LINK]; return; }
    _video = checked;
    if (!_view && ![self prepare]) { [self finish:FAILED]; return; }
    // Long, because the song plays on meanwhile: an advertisement may come first.
    [self arm:45];
    [self js:@"show" args:@[checked]];
    [self scenes];
}
// This one may not be shown outside YouTube, or is gone: the next that would do.
- (void)another {
    NSDictionary *old = kept()[_track];
    if ([old[@"id"] isEqual:_video] && !_byHand) keep(_track, nil);
    if (_byHand || (!_others.count && _rows)) { [self finish:_byHand ? REFUSED : NOTHING]; return; }
    [self dropView];
    _plan = nil;
    if (_others.count) { NSString *id = _others[0]; _others = [_others subarrayWithRange:NSMakeRange(1, _others.count - 1)]; [self load:id]; }
    else [self find]; // it came from the file: look afresh
}
- (void)dropView {
    BlVideoView *view = _view;
    if (!view) return;
    _view = nil;
    view.navigationDelegate = nil;
    [view.configuration.userContentController removeScriptMessageHandlerForName:handler];
    [view removeFromSuperview];
    // Removing an NSView alone does not stop WebKit's media process.
    [view pauseAllMediaPlaybackWithCompletionHandler:^{ [view stopLoading]; }];
}
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
 decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    (void)view;
    NSURL *url = action.request.URL;
    BOOL https = [url.scheme isEqual:@"https"];
    BOOL main = action.targetFrame.isMainFrame;
    BOOL local = [url.absoluteString isEqual:@"about:blank"] || (https && [url.host isEqualToString:NSBundle.mainBundle.bundleIdentifier ?: @"com.awesamarth.bloodify"]);
    if (action.navigationType == WKNavigationTypeLinkActivated && https && (!action.targetFrame || main)) [NSWorkspace.sharedWorkspace openURL:url];
    decide(action.targetFrame && (main ? local : https || local) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view { if (view == _view) [self finish:FAILED]; }
- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)error { (void)nav; (void)error; if (view == _view) [self finish:OFFLINE]; }
- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)nav withError:(NSError *)error { (void)nav; (void)error; if (view == _view) [self finish:FAILED]; }
- (void)userContentController:(WKUserContentController *)sender didReceiveScriptMessage:(WKScriptMessage *)msg {
    (void)sender;
    if (current != self || msg.webView != _view || !msg.frameInfo.isMainFrame || ![msg.body isKindOfClass:NSDictionary.class]) return;
    if (msg.body[@"loaded"]) {
        NSArray *codes = _early;
        _early = nil;
        for (NSString *code in codes) [_view evaluateJavaScript:code completionHandler:nil];
        return;
    }
    if ([msg.body[@"do"] isKindOfClass:NSString.class]) {
        NSUInteger k = [@[@"big", @"play", @"back", @"on", @"match", @"before", @"next", @"mute", @"seek", @"level", @"words", @"mini"] indexOfObject:msg.body[@"do"]];
        NSNumber *to = msg.body[@"to"];
        if (k != NSNotFound && _view.shown) {
            _wish = (int32_t)k + 1;
            _wished = [to isKindOfClass:NSNumber.class] ? fmax(0, fmin(1, to.doubleValue)) : 0;
            bl_wake();
        }
        return;
    }
    // The window's three lights come and go with the buttons, as over the visualizer.
    if ([msg.body[@"awake"] isKindOfClass:NSNumber.class]) { if (_view.shown && [_look[@"big"] boolValue]) bl_lights([msg.body[@"awake"] boolValue]); return; }
    NSNumber *state = msg.body[@"state"], *ms = msg.body[@"ms"];
    NSArray *pairs = msg.body[@"pairs"];
    if (![state isKindOfClass:NSNumber.class] || ![ms isKindOfClass:NSNumber.class] || !isfinite(ms.doubleValue)) return;
    int next = state.intValue;
    if (next == REFUSED && !_started) { [self another]; return; }
    if (next < 0) { [self finish:next == TOO_SHORT ? TOO_SHORT : FAILED]; return; }
    if (next == READY) { if (!_started && _state == LOADING) [self finish:READY]; return; }
    if (!_started) return;
    if ([pairs isKindOfClass:NSArray.class]) {
        _plan = @{@"pairs": pairs, @"end": _plan[@"end"], @"total": _plan[@"total"]};
        keep(_track, @{@"id": _video, @"pairs": pairs, @"end": _plan[@"end"], @"hand": @YES});
    }
    _position = fmax(0, fmin([_song[@"ms"] doubleValue], ms.doubleValue));
    [self finish:next];
}
- (void)js:(NSString *)function args:(NSArray *)args {
    NSData *data = [NSJSONSerialization dataWithJSONObject:args options:0 error:nil];
    if (!data) { [self finish:FAILED]; return; }
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *code = [NSString stringWithFormat:@"%@(...%@)", function, json];
    if (_early) [_early addObject:code]; else [_view evaluateJavaScript:code completionHandler:nil];
}
- (void)tell:(NSString *)name args:(NSArray *)args { [self js:@"tell" args:@[name, args]]; }

// ---- seen and unseen

- (void)show {
    BOOL shown = _started && !_shaded && !_left;
    if (shown == _view.shown) return;
    _view.shown = shown;
    BOOL still = NSWorkspace.sharedWorkspace.accessibilityDisplayShouldReduceMotion;
    [NSAnimationContext runAnimationGroup:^(NSAnimationContext *c) {
        c.duration = still || self.shaded ? 0 : 0.22;
        self.view.animator.alphaValue = shown ? 1 : 0;
    }];
}

// ---- by hand

- (void)choose {
    if (current != self) return;
    NSDictionary *old = kept()[_track];
    NSArray *candidates = _rows ?: @[];
    NSAlert *alert = [[NSAlert alloc] init];
    _sheet = alert;
    alert.messageText = [NSString stringWithFormat:@"Video for “%@”", _song[@"title"]];
    alert.informativeText = candidates.count ? @"Choose one of the videos YouTube finds, or paste a link." : @"YouTube’s search doesn’t answer now. Paste a link to a video.";
    [alert addButtonWithTitle:@"Use This Video"];
    [alert addButtonWithTitle:@"Cancel"];
    if (old) [alert addButtonWithTitle:@"Match Automatically"];
    NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(0, 0, 386, 141)];
    NSPopUpButton *choose = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0, 109, 386, 28) pullsDown:NO];
    NSInteger marked = 0;
    for (NSDictionary *r in candidates) {
        int s = [r[@"ms"] intValue] / 1000;
        // Not `addItemWithTitle`, which takes two of one name for the same.
        NSMenuItem *item = [[NSMenuItem alloc] initWithTitle:[NSString stringWithFormat:@"%@ — %@ (%d:%02d)", r[@"title"], r[@"channel"], s / 60, s % 60] action:nil keyEquivalent:@""];
        [choose.menu addItem:item];
        if ([r[@"id"] isEqual:old[@"id"]]) marked = choose.numberOfItems - 1;
    }
    if (!candidates.count) [choose addItemWithTitle:@"No videos found"];
    choose.enabled = candidates.count > 0;
    [choose selectItemAtIndex:marked];
    [box addSubview:choose];
    NSTextField *link = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 76, 386, 25)];
    link.placeholderString = @"Or a YouTube link";
    BOOL listed = candidates.count && [candidates[marked][@"id"] isEqual:old[@"id"]];
    if (old && !listed) link.stringValue = [@"https://youtu.be/" stringByAppendingString:old[@"id"]];
    [box addSubview:link];
    NSTextField *times = [[NSTextField alloc] initWithFrame:NSMakeRect(0, 43, 386, 25)];
    times.placeholderString = @"Sync points, found automatically when empty · 0=15, 90=125";
    NSString *was = old[@"pairs"] ? [[self rule:@"written" args:@[old[@"pairs"]]] toString] : @"";
    times.stringValue = was;
    [box addSubview:times];
    NSTextField *help = [NSTextField wrappingLabelWithString:@"song=video, in seconds. A 15 s opening is 0=15; a further 20 s scene at 1:30 is 90=125."];
    help.frame = NSMakeRect(0, 0, 386, 36);
    help.font = [NSFont systemFontOfSize:11];
    help.textColor = NSColor.secondaryLabelColor;
    [box addSubview:help];
    alert.accessoryView = box;
    [alert beginSheetModalForWindow:bl_video_window() completionHandler:^(NSModalResponse response) {
        self.sheet = nil;
        if (current != self) return;
        if (response == NSAlertThirdButtonReturn) {
            keep(self.track, nil);
            self.options = NO;
            [self find];
            return;
        }
        if (response != NSAlertFirstButtonReturn) { [self finish:CANCELLED]; return; }
        NSString *input = link.stringValue;
        if (!input.length && candidates.count) input = candidates[choose.indexOfSelectedItem][@"id"];
        NSString *video = [[self rule:@"videoID" args:@[input]] toString];
        JSValue *pairs = [self rule:@"timing" args:@[times.stringValue, self.song[@"ms"]]];
        if (!video.length || !pairs.isArray) { [self finish:BAD_LINK]; return; }
        // Points that belong to the video from before say nothing of another one.
        BOOL typed = times.stringValue.length && !([times.stringValue isEqual:was] && ![video isEqual:old[@"id"]]);
        NSMutableDictionary *m = @{@"id": video, @"hand": @YES}.mutableCopy;
        if (typed) { m[@"pairs"] = pairs.toArray; m[@"end"] = [video isEqual:old[@"id"]] ? old[@"end"] ?: @0 : @0; }
        keep(self.track, m);
        [self use:m];
    }];
}
@end

void bl_video_close(void) {
    BlVideo *v = current;
    if (!v) return;
    current = nil;
    [v.http invalidateAndCancel];
    if ([v.look[@"big"] boolValue]) bl_lights(1);
    if (v.sheet) [bl_video_window() endSheet:v.sheet.window returnCode:NSAlertSecondButtonReturn];
    [v dropView];
}
void bl_video_open(const uint8_t *uri, uint64_t un, const uint8_t *title, uint64_t tn,
                   const uint8_t *by, uint64_t bn, uint64_t duration, int32_t options) {
    bl_video_close();
    BlVideo *v = current = BlVideo.new;
    v.track = stringOf(uri, un);
    v.song = @{@"title": stringOf(title, tn), @"artist": stringOf(by, bn), @"ms": @(duration)};
    v.options = options != 0;
    v.rules = JSContext.new;
    NSString *logic = resource(@"match", @"js");
    if (!logic || !bl_video_window()) { [v finish:FAILED]; return; }
    [v.rules evaluateScript:logic];
    if (v.rules.exception || v.rules[@"BloodifyVideo"].isUndefined) { [v finish:FAILED]; return; }
    // 'frame' follows in this same turn. Do not create an iframe at zero size.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (current != v) return;
        if (!v.options && ![v prepare]) { [v finish:FAILED]; return; }
        [v find];
    });
}
// The view is as large as the window, `width` by `height`. The picture lies in it at `x`, `y`, `wide`, or, when it is `big`,
// as large as it can be; with 2 for `big` it fills the picture's place in the mini player. `loud` is the place of the volume's
// slider. `shade`: something of the window's own lies over it, and is to be seen.
void bl_video_frame(double width, double height, double x, double y, double wide, double zoom, double loud, int32_t big, int32_t shade) {
    BlVideo *v = current;
    NSView *parent = big == 2 ? bl_mini_stage() : bl_video_window().contentView;
    if (!v || !parent) return;
    // From one window into the other it goes as it is, and runs on.
    v.mini = big == 2;
    if (v.view && v.view.superview != parent) {
        v.frame = NSZeroRect;
        [v hang:parent];
    }
    if (v.mini) {
        // The mini player lays it out, and its buttons are its own: nothing on the picture hears the pointer.
        if (v.view && !NSEqualRects(v.view.frame, parent.bounds)) v.view.frame = v.frame = parent.bounds;
        v.view.solid = v.solid = NSZeroRect;
        NSDictionary *look = @{@"mini": @YES, @"w": @0, @"h": @0, @"x": @0, @"y": @0, @"wide": @0, @"k": @1, @"loud": @(round(loud * 100) / 100), @"big": @NO};
        if (![look isEqual:v.look]) {
            if ([v.look[@"big"] boolValue]) bl_lights(1);
            v.look = look;
            if (v.view) [v js:@"look" args:@[look]];
        }
        v.shaded = NO;
        [v show];
        return;
    }
    width = floor(width); height = floor(height);
    NSRect frame = NSMakeRect(0, parent.isFlipped ? 0 : NSHeight(parent.bounds) - height, width, height);
    double high = wide * 9 / 16;
    NSRect solid = big ? frame : NSMakeRect(x, parent.isFlipped ? y : NSHeight(parent.bounds) - y - high, wide, high);
    if (!NSEqualRects(v.frame, frame)) v.view.frame = v.frame = frame;
    v.view.solid = v.solid = solid;
    NSDictionary *look = @{@"w": @(width), @"h": @(height), @"x": @(round(x)), @"y": @(round(y)), @"wide": @(round(wide)), @"k": @(zoom), @"loud": @(round(loud * 100) / 100), @"big": big ? @YES : @NO};
    if (![look isEqual:v.look]) {
        if (!big && [v.look[@"big"] boolValue]) bl_lights(1);
        v.look = look;
        if (v.view) [v js:@"look" args:@[look]];
    }
    v.shaded = shade != 0;
    [v show];
}
// What was pressed on the picture, once: 1 larger or smaller, 2 play or pause, 3 and 4 the song back and on, 5 another
// video, 6 and 7 the song before and the next, 8 mute, 9 a place in the song and 10 a volume, both `to` 0 to 1, 11 the words
// over the picture or none, 12 the mini player.
int32_t bl_video_wish(double *to) {
    int32_t wish = current.wish;
    *to = current.wished;
    current.wish = 0;
    return wish;
}
int32_t bl_video_poll(double *ms) {
    *ms = current.position;
    return current ? current.state : FAILED;
}
// Where the song is, while the video still runs after it.
void bl_video_song(uint64_t ms, int32_t on) {
    static double told;
    double now = CACurrentMediaTime();
    if (now - told < 0.09 && on == current.told) return;
    told = now;
    if (current) current.told = on;
    if (current && !current.started && current.view && !current.early) [current tell:@"song" args:@[@(ms), @(on != 0)]];
}
// The song has been told to stop. Its last tenth and the video's first sound together: that is less of a break than none.
void bl_video_lift(double volume) { if (current.state == READY && !current.started) [current tell:@"lift" args:@[@(volume)]]; }
void bl_video_start(uint64_t ms, int32_t play, double volume) {
    BlVideo *v = current;
    if (!v || v.state != READY || v.started) return;
    v.started = YES;
    v.state = play ? PLAYING : PAUSED;
    v.position = ms;
    [v show];
    [v tell:@"start" args:@[@(play != 0), @(volume)]];
}
void bl_video_command(int32_t play, double seek, double volume) {
    if (!current.started || current.state < 0 || current.state == ENDED) return;
    if (seek >= 0) current.position = seek;
    if (play >= 0) current.state = play ? PLAYING : PAUSED;
    [current tell:@"command" args:@[@(play), @(seek), @(volume)]];
}
void bl_video_tell(NSString *name, NSArray *args) { if (current.view && op_look.on) [current js:name args:args]; }
void bl_video_nudge(double ms) { if (current.started) [current tell:@"nudge" args:@[@(ms)]]; }
// The words of the song, a line each: its ms, a tab, what is sung. None takes them away. `on`: they show over the picture.
void bl_video_words(const uint8_t *text, uint64_t n, int32_t on) {
    BlVideo *v = current;
    if (!v) return;
    NSMutableArray *all = NSMutableArray.new;
    for (NSString *l in [stringOf(text, n) componentsSeparatedByString:@"\n"]) {
        NSRange tab = [l rangeOfString:@"\t"];
        if (tab.location != NSNotFound) [all addObject:@[@([l substringToIndex:tab.location].longLongValue), [l substringFromIndex:tab.location + 1]]];
    }
    v.words = all;
    v.captions = on != 0;
    if (v.view) [v js:@"words" args:@[all, @(v.captions)]];
}
// The picture goes; its sound stays until the song is heard again.
void bl_video_leave(void) { current.left = YES; [current show]; }
