// What of the Mac only Opus Play asks for.
#import <Cocoa/Cocoa.h>
#include "look.h"

/// Whether the person has set the Mac to dark. Our own windows may stand otherwise, so it is asked of the Mac.
int32_t bl_op_night(void) { return [[NSUserDefaults.standardUserDefaults stringForKey:@"AppleInterfaceStyle"] isEqualToString:@"Dark"]; }

OpLook op_look;

/// The colour of the record that plays and the line of its song, for what Bloodify draws by itself beside the window: the
/// small player and the video's own page. `on` 0: they stay as Bloodify draws them.
void bl_op_look(int32_t on, uint32_t ground, const uint8_t *line, uint64_t n) {
    op_look.on = on != 0;
    op_look.ground = ground;
    op_look.n = (int)(n < OP_LINE ? n : OP_LINE);
    for (int i = 0; i < op_look.n; i++) op_look.line[i] = line[i];
    op_look.rev++;
    op_mini_dress();
    bl_video_tell(@"ours", op_film_look());
}

NSArray *op_film_look(void) {
    NSMutableArray *line = NSMutableArray.new;
    for (int i = 0; i < op_look.n; i++) [line addObject:@(op_look.line[i])];
    return @[op_look.on ? @YES : @NO, [NSString stringWithFormat:@"#%06x", op_look.ground], line];
}

/// Our dress for the video's page, written behind its own rules; nothing where the window isn't ours.
NSString *op_film(void) {
    if (!op_look.on) return @"";
    NSURL *url = [NSBundle.mainBundle URLForResource:@"film" withExtension:@"js" subdirectory:@"Video"];
    if (!url && getenv("BL_VIDEO")) url = [NSURL fileURLWithPath:[NSString stringWithFormat:@"%s/../opus/film.js", getenv("BL_VIDEO")]];
    NSString *js = url ? [NSString stringWithContentsOfURL:url encoding:NSUTF8StringEncoding error:nil] : nil;
    NSData *first = [NSJSONSerialization dataWithJSONObject:op_film_look() options:0 error:nil];
    return js ? [NSString stringWithFormat:@"\n%@\nours(...%@);\n", js, [[NSString alloc] initWithData:first encoding:NSUTF8StringEncoding]] : @"";
}
