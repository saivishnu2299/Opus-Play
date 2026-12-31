// One request owns one web view. Only the visible iframe plays. No media bytes
// or credentials cross the bridge. All session state is confined to the main queue.
#import <Cocoa/Cocoa.h>
#import <JavaScriptCore/JavaScriptCore.h>
#import <Security/Security.h>
#import <WebKit/WebKit.h>
#include <math.h>

extern NSWindow *bl_video_window(void);
extern void bl_wake(void);

@interface BlVideo : NSObject <WKScriptMessageHandler, WKNavigationDelegate, NSURLSessionTaskDelegate>
@property(nonatomic, strong) JSContext *rules;
@property(nonatomic, strong) NSDictionary *song;
@property(nonatomic, copy) NSString *track, *video;
@property(nonatomic, strong) NSArray *pairs;
@property(nonatomic, strong) WKWebView *view;
@property(nonatomic, strong) NSURLSession *http;
@property(nonatomic, strong) NSAlert *sheet;
@property(nonatomic) NSRect frame;
@property(nonatomic) int32_t state;
@property(nonatomic) double position;
@property(nonatomic) BOOL started;
@property(nonatomic) NSUInteger timer;
- (void)find:(BOOL)options;
- (void)load:(NSString *)video timing:(NSString *)timing;
- (NSArray *)pairsFor:(NSString *)timing;
- (void)options:(NSArray *)candidates reason:(NSString *)reason;
- (void)finish:(int32_t)state;
- (void)arm:(int)seconds;
- (void)call:(NSString *)method args:(NSArray *)args;
@end

static BlVideo *current;
static NSUInteger retiring;
int32_t bl_video_silent(void) { return retiring == 0; }
static NSCache<NSString *, NSString *> *matches;
static NSString *const handler = @"bloodify";
static NSString *resource(NSString *name, NSString *ext) {
    NSURL *url = [NSBundle.mainBundle URLForResource:name withExtension:ext subdirectory:@"Video"];
    return url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil;
}
static NSString *stringOf(const uint8_t *s, uint64_t n) {
    return [[NSString alloc] initWithBytes:s length:n encoding:NSUTF8StringEncoding] ?: @"";
}
static NSDictionary *keyQuery(void) {
    return @{(__bridge id)kSecClass:(__bridge id)kSecClassGenericPassword,
             (__bridge id)kSecAttrService:@"Bloodify YouTube Data API",
             (__bridge id)kSecAttrAccount:@"youtube-v3"};
}
static NSString *readKey(void) {
    NSMutableDictionary *q = keyQuery().mutableCopy;
    q[(__bridge id)kSecReturnData] = @YES;
    CFTypeRef result = NULL;
    if (SecItemCopyMatching((__bridge CFDictionaryRef)q, &result) != errSecSuccess) return @"";
    return [[NSString alloc] initWithData:CFBridgingRelease(result) encoding:NSUTF8StringEncoding] ?: @"";
}
static BOOL storeKey(NSString *key) {
    NSDictionary *q = keyQuery();
    if (!key.length) {
        OSStatus status = SecItemDelete((__bridge CFDictionaryRef)q);
        return status == errSecSuccess || status == errSecItemNotFound;
    }
    NSDictionary *data = @{(__bridge id)kSecValueData:[key dataUsingEncoding:NSUTF8StringEncoding]};
    OSStatus status = SecItemUpdate((__bridge CFDictionaryRef)q, (__bridge CFDictionaryRef)data);
    if (status != errSecItemNotFound) return status == errSecSuccess;
    NSMutableDictionary *item = q.mutableCopy;
    [item addEntriesFromDictionary:data];
    return SecItemAdd((__bridge CFDictionaryRef)item, NULL) == errSecSuccess;
}

@implementation BlVideo
- (void)finish:(int32_t)state {
    if (current != self || _state < 0 || _state == 4) return;
    _timer++;
    _state = state;
    bl_wake();
}
- (void)arm:(int)seconds {
    NSUInteger token = ++_timer;
    __weak BlVideo *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds*(int64_t)NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        BlVideo *v = weak;
        if (v && v == current && v.timer == token) [v finish:-1];
    });
}
// Never forward the API key to redirects.
- (void)URLSession:(NSURLSession *)session task:(NSURLSessionTask *)task
 willPerformHTTPRedirection:(NSHTTPURLResponse *)response newRequest:(NSURLRequest *)request
 completionHandler:(void (^)(NSURLRequest *))completionHandler {
    (void)session; (void)task; (void)response; (void)request;
    completionHandler(nil);
}
- (void)get:(NSString *)path query:(NSDictionary *)params key:(NSString *)key done:(void (^)(NSArray *))done {
    NSURLComponents *url = [NSURLComponents componentsWithString:
        [@"https://www.googleapis.com/youtube/v3/" stringByAppendingString:path]];
    NSMutableArray *items = NSMutableArray.array;
    for (NSString *name in params) [items addObject:[NSURLQueryItem queryItemWithName:name value:params[name]]];
    url.queryItems = items;
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url.URL];
    request.timeoutInterval = 9;
    [request setValue:key forHTTPHeaderField:@"X-Goog-Api-Key"];
    if (!_http) {
        NSURLSessionConfiguration *cfg = NSURLSessionConfiguration.ephemeralSessionConfiguration;
        cfg.URLCache = nil;
        cfg.HTTPCookieStorage = nil;
        _http = [NSURLSession sessionWithConfiguration:cfg delegate:self delegateQueue:NSOperationQueue.mainQueue];
    }
    [[_http dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *res, NSError *error) {
        if (current != self || self.state != 0) return;
        NSInteger code = [(NSHTTPURLResponse *)res statusCode];
        if (error || code != 200 || !data || data.length > 2000000) {
            [self finish:code == 403 || code == 400 || code == 429 ? -3 : -1];
            return;
        }
        id json = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        if (![json isKindOfClass:NSDictionary.class] || ![json[@"items"] isKindOfClass:NSArray.class]) {
            [self finish:-1];
            return;
        }
        done(json[@"items"]);
    }] resume];
}
- (void)find:(BOOL)options {
    NSDictionary *saved = [NSUserDefaults.standardUserDefaults dictionaryForKey:_track];
    if (options) { [self options:@[] reason:@""]; return; }
    if (saved[@"id"]) { [self load:saved[@"id"] timing:saved[@"timing"]]; return; }
    NSString *cached = [matches objectForKey:_track];
    if (cached) { [self load:cached timing:@""]; return; }
    NSString *key = readKey();
    if (!key.length) { [self options:@[] reason:@""]; return; }
    NSString *search = [NSString stringWithFormat:@"%@ %@ official music video",_song[@"artist"],_song[@"title"]];
    [self get:@"search" query:@{@"part":@"snippet", @"type":@"video", @"maxResults":@"8",
        @"videoEmbeddable":@"true", @"videoSyndicated":@"true", @"q":search, @"fields":@"items(id/videoId)"}
        key:key done:^(NSArray *rows) {
        NSMutableArray *ids = NSMutableArray.array;
        for (NSDictionary *item in rows) {
            NSString *value = item[@"id"][@"videoId"];
            if ([value isKindOfClass:NSString.class] && value.length == 11) [ids addObject:value];
        }
        if (!ids.count) { [self options:@[] reason:@"No embeddable videos found."]; return; }
        [self get:@"videos" query:@{@"part":@"snippet,contentDetails,status", @"id":[ids componentsJoinedByString:@","],
            @"fields":@"items(id,snippet(title,channelTitle,liveBroadcastContent),contentDetails(duration,regionRestriction,contentRating),status(embeddable,privacyStatus,uploadStatus))"}
            key:key done:^(NSArray *videos) {
            NSDictionary *result = [[self.rules[@"BloodifyVideo"] invokeMethod:@"select" withArguments:@[self.song,videos]] toDictionary];
            if ([result[@"id"] length]) {
                [matches setObject:result[@"id"] forKey:self.track];
                [self load:result[@"id"] timing:@""];
            } else {
                [self options:result[@"rows"] ?: @[] reason:@"No clear match. Choose a version or paste a link."];
            }
        }];
    }];
}
- (void)options:(NSArray *)candidates reason:(NSString *)reason {
    if (current != self) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSDictionary *saved = [defaults dictionaryForKey:_track];
    NSString *known = saved[@"id"] ?: [matches objectForKey:_track] ?: @"";
    BOOL hasKey = readKey().length != 0;
    NSAlert *alert = [[NSAlert alloc] init];
    _sheet = alert;
    alert.messageText = @"YouTube video";
    alert.informativeText = [NSString stringWithFormat:@"%@%@Automatic matching sends this song’s title and artist to Google. Use your YouTube Data API v3 key or paste a video link without a key. The video plays its own audio. This experiment is restricted by Spotify’s developer policy.", reason, reason.length ? @"\n\n" : @""];
    [alert addButtonWithTitle:@"Continue"];
    [alert addButtonWithTitle:@"Cancel"];
    if (hasKey || known.length) [alert addButtonWithTitle:@"Forget settings"];
    NSView *box = [[NSView alloc] initWithFrame:NSMakeRect(0,0,386,203)];
    NSPopUpButton *choose = [[NSPopUpButton alloc] initWithFrame:NSMakeRect(0,171,386,28) pullsDown:NO];
    [choose addItemWithTitle:candidates.count ? @"Choose a matching video…" : @"Find automatically or use the link below"];
    for (NSDictionary *r in candidates) {
        [choose addItemWithTitle:[NSString stringWithFormat:@"%ld. %@ — %@",(long)choose.numberOfItems,r[@"title"],r[@"channel"]]];
    }
    choose.enabled = candidates.count > 0;
    [box addSubview:choose];
    NSSecureTextField *secret = [[NSSecureTextField alloc] initWithFrame:NSMakeRect(0,137,386,25)];
    secret.placeholderString = hasKey ? @"Key in Keychain · type to replace" : @"YouTube Data API v3 key · stored in Keychain";
    [box addSubview:secret];
    NSTextField *link = [[NSTextField alloc] initWithFrame:NSMakeRect(0,103,386,25)];
    link.placeholderString = @"Video URL or ID · overrides automatic matching";
    link.stringValue = known;
    [box addSubview:link];
    NSTextField *times = [[NSTextField alloc] initWithFrame:NSMakeRect(0,69,386,25)];
    times.placeholderString = @"Optional sync points in seconds · 0=15, 90=125";
    times.stringValue = saved[@"timing"] ?: @"";
    [box addSubview:times];
    NSTextField *help = [NSTextField wrappingLabelWithString:@"Enter song=video times, starting at song time 0. A 15s intro is 0=15. To search again, clear the link and timing. Forget removes this match and your API key."];
    help.frame = NSMakeRect(0,0,386,62);
    help.font = [NSFont systemFontOfSize:12];
    [box addSubview:help];
    alert.accessoryView = box;
    [alert beginSheetModalForWindow:bl_video_window() completionHandler:^(NSModalResponse response) {
        self.sheet = nil;
        if (current != self) return;
        if (response == NSAlertThirdButtonReturn) {
            [defaults removeObjectForKey:self.track];
            [matches removeAllObjects];
            [self finish:storeKey(@"") ? -2 : -3];
            return;
        }
        if (response != NSAlertFirstButtonReturn) { [self finish:-2]; return; }
        NSString *key = [secret.stringValue stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        if (key.length && ([key rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location != NSNotFound || !storeKey(key))) {
            [self finish:-3]; return;
        }
        NSString *input = link.stringValue;
        NSInteger index = choose.indexOfSelectedItem;
        if (!input.length && index > 0) input = candidates[index-1][@"id"];
        if (!input.length) {
            if (times.stringValue.length || candidates.count || reason.length || !(hasKey || key.length)) { [self finish:-4]; return; }
            [defaults removeObjectForKey:self.track];
            [matches removeObjectForKey:self.track];
            [self find:NO];
            return;
        }
        NSString *video = [[self.rules[@"BloodifyVideo"] invokeMethod:@"videoID" withArguments:@[input]] toString];
        if (!video.length || ![self pairsFor:times.stringValue]) { [self finish:-4]; return; }
        [defaults setObject:@{@"id":video,@"timing":times.stringValue} forKey:self.track];
        [self load:video timing:times.stringValue];
    }];
}
- (NSArray *)pairsFor:(NSString *)timing {
    JSValue *pairs = [_rules[@"BloodifyVideo"] invokeMethod:@"timing" withArguments:@[timing ?: @"", _song[@"ms"]]];
    return pairs.isArray ? pairs.toArray : nil;
}
- (void)load:(NSString *)video timing:(NSString *)timing {
    if (current != self) return;
    _pairs = [self pairsFor:timing];
    NSString *checked = [[_rules[@"BloodifyVideo"] invokeMethod:@"videoID" withArguments:@[video]] toString];
    if (!_pairs || !checked.length || ![checked isEqual:video]) { [self finish:-4]; return; }
    _video = checked;
    NSString *html = resource(@"player",@"html"), *logic = resource(@"match",@"js"), *player = resource(@"player",@"js");
    if (!html || !logic || !player) { [self finish:-1]; return; }
    html = [html stringByReplacingOccurrencesOfString:@"/* MATCH */" withString:logic];
    html = [html stringByReplacingOccurrencesOfString:@"/* PLAYER */" withString:player];
    WKWebViewConfiguration *config = [[WKWebViewConfiguration alloc] init];
    config.websiteDataStore = WKWebsiteDataStore.nonPersistentDataStore;
    config.mediaTypesRequiringUserActionForPlayback = WKAudiovisualMediaTypeNone;
    [config.userContentController addScriptMessageHandler:self name:handler];
    _view = [[WKWebView alloc] initWithFrame:_frame configuration:config];
    _view.navigationDelegate = self;
    // YouTube requires the native app ID as the base URL for a local wrapper.
    NSString *base = [NSString stringWithFormat:@"https://%@/",NSBundle.mainBundle.bundleIdentifier];
    [_view loadHTMLString:html baseURL:[NSURL URLWithString:base]];
    [self arm:15];
}
- (void)webView:(WKWebView *)view decidePolicyForNavigationAction:(WKNavigationAction *)action
 decisionHandler:(void (^)(WKNavigationActionPolicy))decide {
    (void)view;
    NSURL *url = action.request.URL;
    BOOL https = [url.scheme isEqual:@"https"];
    BOOL local = [url.absoluteString isEqual:@"about:blank"] ||
        (https && [url.host isEqualToString:NSBundle.mainBundle.bundleIdentifier]);
    BOOL main = action.targetFrame.isMainFrame;
    if (action.navigationType == WKNavigationTypeLinkActivated && https && (!action.targetFrame || main)) {
        [NSWorkspace.sharedWorkspace openURL:url];
    }
    decide(action.targetFrame && (main ? local : https || local) ? WKNavigationActionPolicyAllow : WKNavigationActionPolicyCancel);
}
- (void)webViewWebContentProcessDidTerminate:(WKWebView *)view { (void)view; [self finish:-1]; }
- (void)webView:(WKWebView *)view didFailProvisionalNavigation:(WKNavigation *)nav withError:(NSError *)error {
    (void)view; (void)nav; (void)error; [self finish:-1];
}
- (void)webView:(WKWebView *)view didFailNavigation:(WKNavigation *)nav withError:(NSError *)error {
    (void)view; (void)nav; (void)error; [self finish:-1];
}
- (void)userContentController:(WKUserContentController *)sender didReceiveScriptMessage:(WKScriptMessage *)msg {
    (void)sender;
    if (current != self || msg.webView != _view || !msg.frameInfo.isMainFrame ||
        ![msg.name isEqual:handler] || ![msg.body isKindOfClass:NSDictionary.class]) return;
    NSNumber *state = msg.body[@"state"], *ms = msg.body[@"ms"];
    if (![state isKindOfClass:NSNumber.class] || ![ms isKindOfClass:NSNumber.class]) return;
    int next = state.intValue;
    if (next == -1) { [self finish:-1]; return; }
    if (next == 1 && !_started && _state == 0) { [self finish:1]; return; }
    if (!_started || next < 2 || next > 5 || !isfinite(ms.doubleValue)) return;
    _position = fmax(0, fmin([_song[@"ms"] doubleValue],ms.doubleValue));
    [self finish:next];
}
- (void)call:(NSString *)method args:(NSArray *)args {
    NSData *data = [NSJSONSerialization dataWithJSONObject:args options:0 error:nil];
    if (!data) { [self finish:-1]; return; }
    NSString *json = [[NSString alloc] initWithData:data encoding:NSUTF8StringEncoding];
    NSString *code = [NSString stringWithFormat:@"window.bridge.%@(...%@)",method,json];
    [_view evaluateJavaScript:code completionHandler:^(id value, NSError *error) {
        (void)value; if (error) [self finish:-1];
    }];
}
@end

void bl_video_close(void) {
    BlVideo *v = current;
    if (!v) return;
    current = nil;
    if (v.state == -1) [matches removeObjectForKey:v.track];
    [v.http invalidateAndCancel];
    if (v.sheet) [bl_video_window() endSheet:v.sheet.window returnCode:NSAlertSecondButtonReturn];
    [v.view.configuration.userContentController removeScriptMessageHandlerForName:handler];
    v.view.navigationDelegate = nil;
    WKWebView *view = v.view;
    [view removeFromSuperview];
    v.view = nil;
    if (v.started && view) {
        // Removing an NSView alone does not stop WebKit's media process.
        retiring++;
        [view pauseAllMediaPlaybackWithCompletionHandler:^{
            [view stopLoading];
            retiring--;
            bl_wake();
        }];
    } else {
        [view stopLoading];
    }
}
void bl_video_open(const uint8_t *uri, uint64_t un, const uint8_t *title, uint64_t tn,
                   const uint8_t *by, uint64_t bn, uint64_t duration, int32_t options) {
    bl_video_close();
    if (!matches) { matches = NSCache.new; matches.countLimit = 128; }
    BlVideo *v = current = BlVideo.new;
    v.track = [@"video." stringByAppendingString:stringOf(uri,un)];
    v.song = @{@"title":stringOf(title,tn),@"artist":stringOf(by,bn),@"ms":@(duration),@"region":NSLocale.currentLocale.countryCode ?: @""};
    v.rules = JSContext.new;
    NSString *logic = resource(@"match",@"js");
    if (!logic || !bl_video_window()) { [v finish:-1]; return; }
    [v.rules evaluateScript:logic];
    if (v.rules.exception || v.rules[@"BloodifyVideo"].isUndefined) { [v finish:-1]; return; }
    // 'frame' follows in this same turn. Do not create an iframe at zero size.
    dispatch_async(dispatch_get_main_queue(), ^{ if (current == v) [v find:options != 0]; });
}
void bl_video_frame(double left, double top, double width, double height) {
    NSView *parent = bl_video_window().contentView;
    if (!current || !parent) return;
    CGFloat y = parent.isFlipped ? top : NSHeight(parent.bounds) - top - height;
    NSRect frame = NSMakeRect(round(left),round(y),floor(width),floor(height));
    if (!NSEqualRects(current.frame,frame)) {
        current.frame = frame;
        current.view.frame = frame;
    }
}
int32_t bl_video_poll(double *ms) {
    *ms = current.position;
    return current ? current.state : -1;
}
void bl_video_start(uint64_t ms, int32_t play, double volume) {
    BlVideo *v = current;
    if (!v || v.state != 1 || v.started) return;
    v.position = ms;
    v.started = YES;
    v.state = 6;
    [bl_video_window().contentView addSubview:v.view positioned:NSWindowAbove relativeTo:nil];
    [v arm:15];
    [v call:@"start" args:@[@{@"id":v.video,@"ms":@(ms),@"play":@(play != 0),
        @"pairs":v.pairs,@"total":v.song[@"ms"],@"volume":@(volume)}]];
}
void bl_video_command(int32_t play, double seek, double volume) {
    if (!current.started || current.state < 0 || current.state == 4) return;
    if (seek >= 0) current.position = seek;
    if (play >= 0 && current.state != 6) current.state = play ? 2 : 3;
    [current call:@"command" args:@[@(play),@(seek),@(volume)]];
}
