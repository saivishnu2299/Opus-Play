// The small player in our look, as a part of `mac/mini.m`: the picture whole and with nothing on it, the song's line, and below
// it the names and the blue disc on the colour of the record. Bloodify moves, pulls and hears it as ever; only where things
// stand (`op_plan`) and how the line is drawn (`op_vein`) is ours.

static uint32_t op_mix(uint32_t a, uint32_t b, double t) {
    uint32_t out = 0;
    for (int i = 16; i >= 0; i -= 8) out |= (uint32_t)lround(mix(a >> i & 255, b >> i & 255, t)) << i;
    return out;
}

// What goes to the right end of a strip: three buttons, or as many as there is room for. Answers where they begin.
static double op_right(Plan *p, double right, double mid, double box, double room) {
    int n = room >= 4.2 * box ? 3 : room >= 2.8 * box ? 2 : 1;
    double x = right - box / 2;
    p->b[B_NEXT] = (Spot){ x, mid, box * 0.9, box * 0.36, n > 1, n > 1 };
    if (n > 1) x -= box * 1.08;
    p->b[B_PLAY] = (Spot){ x, mid, box, box * 0.34, 1, 1 };
    x -= box * 1.08;
    p->b[B_BEFORE] = (Spot){ n > 2 ? x : p->b[B_PLAY].x, mid, box * 0.9, box * 0.36, n > 2, n > 2 };
    return (n > 2 ? x : p->b[B_PLAY].x) - box / 2;
}

/// `p` is as Bloodify would have it.
static void op_plan(Plan *p, int how, double w, double h, double ratio) {
    p->round = 0;
    switch (how) {
        case ROW: case CARD: {
            p->picture = NSMakeRect(0, 0, h * ratio, h);
            double x = NSMaxX(p->picture), room = w - x, k = within(h / 76, 0.7, 2.2), air = 16 * k;
            if (h >= 150 && room >= 96) {
                // Beside a large picture: the names, the line, and the buttons below each other.
                double g = within(fmin(h / 240, room / 210), 0.6, 1.5), edge = 20 * g, wide = room - 2 * edge, box = within(46 * g, 28, 68), step = box * 1.25, high = within(h * 0.15, 20, 64);
                p->title = within(17 * g, 11, 25); p->by = p->title * 0.84; p->second = 1; p->names = 1;
                double text = p->title * 1.4 + p->by * 1.44, all = text + high + box + 32 * g, top = (h - all) / 2, mid = top + all - box / 2;
                bool three = wide >= 3 * step - 8;
                p->words = NSMakeRect(x + edge, top, wide, text);
                p->vein = NSMakeRect(x + edge, top + text + 12 * g, wide, high);
                p->b[B_BEFORE] = (Spot){ x + room / 2 - step, mid, box * 0.9, box * 0.36, three, three };
                p->b[B_PLAY] = (Spot){ x + room / 2, mid, box, box * 0.34, 1, 1 };
                p->b[B_NEXT] = (Spot){ x + room / 2 + step, mid, box * 0.9, box * 0.36, three, three };
                double c = within(g, 0.8, 1.2);
                p->b[B_CLOSE] = (Spot){ 20 * c, 20 * c, 24 * c, 11 * c, 0, 1 };
                p->b[B_ZOOM] = (Spot){ w - 20 * c, 20 * c, 26 * c, 13 * c, 0, top > 32 * c };
                p->b[B_VIDEO] = (Spot){ w - 50 * c, 20 * c, 26 * c, 14 * c, 0, top > 32 * c };
                break;
            }
            double left = op_right(p, w - air, h / 2, within(40 * k, 26, 64), room - air - 90 * k);
            double wide = fmax(10, left - x - air - 12 * k), high = within(h * 0.36, 14, 60);
            p->title = within(13 * k, 10, 22); p->by = p->title * 0.86;
            p->second = h >= 92 ? 1 : 0;
            p->names = wide > 50;
            double text = p->title * 1.4 + p->second * p->by * 1.44, all = text + 6 * k + high, top = (h - all) / 2;
            p->words = NSMakeRect(x + air, top, wide, text);
            p->vein = NSMakeRect(x + air, top + text + 6 * k, wide, high);
            if (wide <= 50) p->vein = NSMakeRect(x, h - 8, room, 8);
            double c = within(k, 0.7, 1.3);
            p->b[B_CLOSE] = (Spot){ 15 * c, 15 * c, 20 * c, 9 * c, 0, 1 };
            bool more = wide > 190;
            p->b[B_ZOOM] = (Spot){ left - 16 * c, top + p->title * 0.7, 26 * c, 12 * c, 0, more };
            p->b[B_VIDEO] = (Spot){ left - 44 * c, top + p->title * 0.7, 26 * c, 13 * c, 0, more };
            break;
        }
        case FULL:
            p->vein = NSMakeRect(0, h - 26, w, 26);
            p->words.origin.y = h - 70;
            break;
        default: {
            double ph = w / ratio, foot = h - ph, k = within(fmin(w / 392, foot / 104), 0.6, 1.7), band = within(foot * 0.27, 12, 44), air = 20 * k;
            p->picture = NSMakeRect(0, 0, w, ph);
            p->shade = 0.75;
            p->vein = NSMakeRect(0, ph, w, band);
            p->title = within(17 * k, 11, 26); p->by = within(14 * k, 10, 21); p->second = 1; p->names = 1;
            double text = p->title * 1.4 + p->by * 1.44, box = within(46 * k, 26, 72);
            if (foot - band > text + box + 26 * k && w < 300 * k) {
                // Narrow and deep: the names, and the buttons below them in the middle.
                double top = ph + band + (foot - band - text - box - 14 * k) / 2, mid = top + text + 14 * k + box / 2, step = box * 1.3;
                p->words = NSMakeRect(air, top, fmax(10, w - 2 * air), text);
                bool three = w >= 150;
                p->b[B_BEFORE] = (Spot){ w / 2 - step, mid, box * 0.9, box * 0.36, three, three };
                p->b[B_PLAY] = (Spot){ w / 2, mid, box, box * 0.34, 1, 1 };
                p->b[B_NEXT] = (Spot){ w / 2 + step, mid, box * 0.9, box * 0.36, three, three };
            } else {
                double mid = ph + band + (foot - band) / 2, left = op_right(p, w - air, mid, fmin(box, foot - band - 8), w - 2 * air - 90 * k);
                if (foot - band < text + 6) { p->second = 0; text = p->title * 1.4; }
                p->words = NSMakeRect(air, mid - text / 2, fmax(10, left - air - 10 * k), text);
            }
            corners(p, p->picture);
        }
    }
}

// The bars of the line, `w` by `h`, standing on its lower edge.
static CGPathRef op_bars(double w, double h) CF_RETURNS_RETAINED {
    CGMutablePathRef p = CGPathCreateMutable();
    const double step = 4, wide = 2.2;
    int n = (int)fmin(600, floor(w / step));
    uint8_t top = 96;
    for (int i = 0; i < op_look.n; i++) if (op_look.line[i] > top) top = op_look.line[i];
    for (int i = 0; i < n; i++) {
        double x = op_look.n ? op_look.line[(int)((double)i / n * op_look.n)] / (double)top : 0, high = fmax(1.5, x * x * (h - 7));
        CGPathAddRect(p, NULL, CGRectMake(i * step + 0.6, h - 1 - high, wide, high));
    }
    CGPathAddRect(p, NULL, CGRectMake(0, h - 1, w, 1));
    return p;
}

/// The line in the place of Bloodify's: what was heard is bright, and the blue knob stands where the song is.
static void op_vein(CALayer *track, CALayer *done, CALayer *blood, CALayer *head, NSRect r, double at, double alpha) {
    static CAShapeLayer *rest, *heard;
    static unsigned rev;
    static NSSize was;
    if (rest.superlayer != track || heard.superlayer != done) {
        rest = [CAShapeLayer layer]; heard = [CAShapeLayer layer];
        [track addSublayer:rest]; [done addSublayer:heard];
        heard.fillColor = ink(OP_PAPER, 1).CGColor;
        rev = 0; was = NSZeroSize;
    }
    if (rev != op_look.rev || !NSEqualSizes(was, r.size)) {
        rev = op_look.rev; was = r.size;
        CGPathRef p = op_bars(r.size.width, r.size.height);
        rest.path = heard.path = p;
        CGPathRelease(p);
        rest.fillColor = ink(op_mix(op_look.ground, OP_PAPER, 0.36), 1).CGColor;
    }
    track.backgroundColor = nil;
    track.cornerRadius = done.cornerRadius = 0;
    blood.hidden = YES;
    double d = within(r.size.height * 0.42, 7, 13), x = r.origin.x + r.size.width * at;
    head.frame = CGRectMake(fmin(fmax(x - d / 2, r.origin.x), NSMaxX(r) - d), NSMaxY(r) - 0.5 - d / 2, d, d);
    head.cornerRadius = d / 2;
    head.opacity = (float)alpha;
    head.backgroundColor = ink(OP_BLUE, 1).CGColor;
    head.borderColor = ink(OP_PAPER, 1).CGColor;
    head.borderWidth = 1.5;
    head.shadowOpacity = 0;
}
