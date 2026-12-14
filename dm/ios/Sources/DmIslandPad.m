// nxnative-auto: the island touch gamepad (Animal Crossing: New Horizons), after raccoon-mortgage-simulator's Life layout in its island theme, as a view of its own so that
// DmGamepad.m (upstream's) changes by a few marked lines only. Shown when the app carries dm/pad_theme.txt saying "island" (build_ipa.sh copies the profile's pad_theme.txt), and only
// while DmGamepad.m offers touch controls (dm_pad_custom_offered: no physical controller connected, not hidden by keyboard use, not in Tap mode); otherwise it lets every touch through
// and DmGamepad.m does as it always does. DmGamepad.m's own touch controls are then made transparent (its controls layer, opacity 0) and this view, below its menu button, takes
// every other touch:
//   - A (largest, nearest the right thumb), B, X, Y round keys in the bottom-right corner; ZL / ZR pills in the top corners, "..." (left: the drawer) and + (right) inward of them;
//     the drawer holds L, R and - under ZL; a touch-mode key under ZR hides every control (every touch then reaches the game's touch screen) until it is pressed again.
//   - The left stick: a fat cat that leans into the push and squishes against its ring; a touch on the ring grabs it, one on the left half below the D-pad centres the ring there.
//   - The D-pad: one cross above the stick, a leaf in its middle, 8 directions.
//   - The right stick (not drawn): a touch on the right half no key takes, centred where it lands; a short tap there (under 0.3 s, moved under 12 points) is a tap on the picture.
//   - Touches no control takes go to the game's touch screen (dm_touch_set), as DmGamepad.m sends them.
// Sizes are raccoon's, in DmGamepad.m's unit u (430 points tall = 1, times the Touch controls size) and the same safe area rules.
#import <UIKit/UIKit.h>
#import <CoreText/CoreText.h>
#include <pthread.h>
#include "dm_input.h"
#include "front.h"
#import "DmLayout.h"
#import "DmGameMenu.h"
#import "DmIslandPad.h"

static const CGFloat
    I_A_X = 80, I_A_Y = 114, I_A_R = 48, I_B_X = 165, I_B_Y = 66, I_Y_X = 171, I_Y_Y = 147, I_X_X = 108, I_X_Y = 207, I_KEY_R = 33,
    I_TOP_Y = 24, I_TOP_H = 34, I_Z_X = 46, I_Z_W = 62, I_AUX_X = 118, I_AUX_W = 54,
    I_DRAWER_Y = 68, I_DRAWER_W = 52, I_DRAWER_H = 32, I_DRAWER_GAP = 10, I_TOUCH_R = 20, I_BADGE_H = 18,
    I_DPAD_Y = 271, I_DPAD_DX = 30, I_DPAD_R = 70, I_ARM_W = 25, I_DPAD_GRAB = 1.15,
    I_STICK_X = 81, I_PAD_Y = 82, I_STICK_R = 77, I_KNOB_R = 30, I_STICK_GRAB = 1.4, I_FULL = 0.8, I_DEAD = 0.1, I_RSTICK_R = 60,
    I_CORNER_IN = 0.5, I_RSWIPE = 0.5, I_TAP_MOVE = 12;
static const NSTimeInterval I_TAP_S = 0.3;
enum { K_A, K_B, K_X, K_Y, K_ZL, K_ZR, K_PLUS, K_L, K_R, K_MINUS, K_MORE, K_TOUCH, K_N };   // the keys; K_MORE (drawer) and K_TOUCH (touch mode) press no game button
static const uint64_t k_bit[K_N] = {DM_BTN_A, DM_BTN_B, DM_BTN_X, DM_BTN_Y, DM_BTN_ZL, DM_BTN_ZR, DM_BTN_PLUS, DM_BTN_L, DM_BTN_R, DM_BTN_MINUS, 0, 0};
static NSString *const k_name[K_N] = {@"A", @"B", @"X", @"Y", @"ZL", @"ZR", @"+", @"L", @"R", @"\u2212", nil, nil};
static NSString *const k_icon[K_N] = {@"hand.point.up.left", @"figure.run", @"bag", @"hand.raised", @"iphone", @"face.smiling", @"map", @"chevron.left", @"bubble.left",
                                      @"list.bullet", @"ellipsis", @"hand.tap"};   // A talk / use, B run, X pockets, Y pick up, ZL NookPhone, ZR reactions, + map, R chat
enum { T_NONE, T_KEY, T_DPAD, T_STICK, T_RSTICK, T_GAME };

static pthread_mutex_t g_mu = PTHREAD_MUTEX_INITIALIZER;
static uint64_t g_btn; static int32_t g_ax[4];
@class DmIslandPad;
static __weak DmIslandPad *g_island;

static CGFloat dist(CGPoint a, CGPoint b) { return hypot(a.x - b.x, a.y - b.y); }
static CGPoint side(CGRect s, int right, CGFloat dx, CGFloat y) { return CGPointMake(right ? CGRectGetMaxX(s) - dx : CGRectGetMinX(s) + dx, y); }
static CGPathRef circlePath(CGPoint c, CGFloat r) { return CGPathCreateWithEllipseInRect(CGRectMake(c.x - r, c.y - r, 2 * r, 2 * r), NULL); }
static void setPath(CAShapeLayer *l, CGPathRef p) { l.path = p; l.shadowPath = p; CGPathRelease(p); }
static CGPathRef crossPath(CGPoint c, CGFloat R, CGFloat w, CGFloat ro, CGFloat ri) {
    const CGPoint v[12] = {{-w, -R}, {w, -R}, {w, -w}, {R, -w}, {R, w}, {w, w}, {w, R}, {-w, R}, {-w, w}, {-R, w}, {-R, -w}, {-w, -w}};
    static const int inner[12] = {0, 0, 1, 0, 0, 1, 0, 0, 1, 0, 0, 1};
    CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, NULL, c.x, c.y - R);
    for (int i = 1; i <= 12; i++) { int k = i % 12, n = (i + 1) % 12;
        CGPathAddArcToPoint(p, NULL, c.x + v[k].x, c.y + v[k].y, c.x + v[n].x, c.y + v[n].y, inner[k] ? ri : ro); }
    CGPathCloseSubpath(p); return p;
}
// The fat cat (raccoon's island knob), in a 60-unit box
static CGPathRef catFace(CGFloat s) {
    CGAffineTransform m = CGAffineTransformMakeScale(s, s); CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, &m, 4, 37);
    CGPathAddCurveToPoint(p, &m, 4, 27, 7, 21, 11, 18); CGPathAddLineToPoint(p, &m, 13, 7); CGPathAddLineToPoint(p, &m, 24, 14);
    CGPathAddCurveToPoint(p, &m, 28, 13.2, 32, 13.2, 36, 14); CGPathAddLineToPoint(p, &m, 47, 7); CGPathAddLineToPoint(p, &m, 49, 18);
    CGPathAddCurveToPoint(p, &m, 53, 21, 56, 27, 56, 37); CGPathAddCurveToPoint(p, &m, 56, 50, 45, 57, 30, 57);
    CGPathAddCurveToPoint(p, &m, 15, 57, 4, 50, 4, 37); CGPathCloseSubpath(p); return p;
}
static CGPathRef catFeatures(CGFloat s) {
    CGAffineTransform m = CGAffineTransformMakeScale(s, s); CGMutablePathRef p = CGPathCreateMutable();
    CGPathAddEllipseInRect(p, &m, CGRectMake(21 - 2.4, 35 - 3, 4.8, 6)); CGPathAddEllipseInRect(p, &m, CGRectMake(39 - 2.4, 35 - 3, 4.8, 6));
    CGPathMoveToPoint(p, &m, 28, 39.5); CGPathAddLineToPoint(p, &m, 32, 39.5); CGPathAddLineToPoint(p, &m, 30, 41.8); CGPathCloseSubpath(p); return p;
}
static CGPathRef catLines(CGFloat s) {
    CGAffineTransform m = CGAffineTransformMakeScale(s, s); CGMutablePathRef p = CGPathCreateMutable();
    CGPathMoveToPoint(p, &m, 14.5, 11.5); CGPathAddLineToPoint(p, &m, 21, 15); CGPathAddLineToPoint(p, &m, 15.5, 18.5);
    CGPathMoveToPoint(p, &m, 45.5, 11.5); CGPathAddLineToPoint(p, &m, 39, 15); CGPathAddLineToPoint(p, &m, 44.5, 18.5);
    CGPathMoveToPoint(p, &m, 25.8, 43); CGPathAddQuadCurveToPoint(p, &m, 27.9, 46, 30, 43); CGPathAddQuadCurveToPoint(p, &m, 32.1, 46, 34.2, 43);
    static const CGFloat w[4][4] = {{0.5, 39, 12, 40}, {1.5, 45, 12, 43.5}, {59.5, 39, 48, 40}, {58.5, 45, 48, 43.5}};
    for (int i = 0; i < 4; i++) { CGPathMoveToPoint(p, &m, w[i][0], w[i][1]); CGPathAddLineToPoint(p, &m, w[i][2], w[i][3]); }
    return p;
}
static UIImage *symbolImage(NSString *name, CGFloat pt, CGFloat scale, UIColor *tint) {
    UIImage *s = [UIImage systemImageNamed:name withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:pt weight:UIImageSymbolWeightMedium]];
    if (!s) return nil;
    s = [s imageWithTintColor:tint renderingMode:UIImageRenderingModeAlwaysOriginal];
    UIGraphicsImageRendererFormat *f = [UIGraphicsImageRendererFormat preferredFormat]; f.scale = scale; f.opaque = NO;
    return [[[UIGraphicsImageRenderer alloc] initWithSize:s.size format:f] imageWithActions:^(UIGraphicsImageRendererContext *c) { (void)c; [s drawAtPoint:CGPointZero]; }];
}
static void placeIcon(CALayer *l, UIImage *img, CGPoint c) {
    l.contents = (__bridge id)img.CGImage; l.contentsScale = img ? img.scale : 1;
    CGSize z = img ? img.size : CGSizeZero; l.frame = CGRectMake(c.x - z.width / 2, c.y - z.height / 2, z.width, z.height);
}
static void placeLabel(CATextLayer *t, CGPoint c, CGFloat fs) {
    CTFontRef f = CTFontCreateUIFontForLanguage(kCTFontUIFontEmphasizedSystem, fs, NULL);
    t.font = f; t.fontSize = fs;
    CGFloat h = CTFontGetAscent(f) + CTFontGetDescent(f) + CTFontGetLeading(f), w = fs * 3;
    t.frame = CGRectMake(c.x - w / 2, c.y - h / 2, w, h); CFRelease(f);
}

@interface DmIslandPad : UIView
- (void)arrange:(DmLayout)layout;
- (void)reset;
@end
@implementation DmIslandPad {
    DmLayout _layout;
    NSMapTable<UITouch *, NSNumber *> *_owner;       // touch -> T_* | key << 8, or the game finger slot << 8
    UITouch *_stick[2], *_game[16]; CGPoint _stickNow[2], _lCentre, _rCentre, _rDownAt; NSTimeInterval _rDownT; BOOL _lFloat;
    BOOL _drawer, _touchMode, _active, _tapOn; CGPoint _tapAt;
    uint64_t _bits; unsigned _grip;
    CALayer *_root;
    CAShapeLayer *_key[K_N], *_badge[K_N], *_dpad, *_dpadArm[4], *_ring, *_knob, *_catFill, *_catLine;
    CALayer *_icon[K_N], *_armIcon[4], *_leaf;
    CATextLayer *_badgeText[K_N];
    UIColor *_idle, *_on, *_line, *_ringFill;
    UIImpactFeedbackGenerator *_feedback;
    NSTimer *_poll; int _scaleSeen, _opacitySeen;
}
- (instancetype)initWithFrame:(CGRect)f {
    if (!(self = [super initWithFrame:f])) return nil;
    self.multipleTouchEnabled = YES; self.opaque = NO; self.backgroundColor = UIColor.clearColor;
    self.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
    _layout = dm_layout(self.bounds, UIEdgeInsetsZero, NO, CGRectNull, DM_PICTURE_16_9);
    _owner = [NSMapTable strongToStrongObjectsMapTable];
    const char *fb = getenv("DM_TOUCH_HAPTICS");
    if (!fb || atoi(fb)) { _feedback = [[UIImpactFeedbackGenerator alloc] initWithStyle:UIImpactFeedbackStyleLight]; [_feedback prepare]; }
    _root = [CALayer layer]; [self.layer addSublayer:_root];
    [self applyColors];
    _dpad = [self shape]; _dpad.fillColor = _idle.CGColor;
    for (int i = 0; i < 4; i++) { _dpadArm[i] = [self shape]; _dpadArm[i].strokeColor = nil; _dpadArm[i].shadowOpacity = 0; _dpadArm[i].fillColor = UIColor.clearColor.CGColor;
                                  _armIcon[i] = [CALayer layer]; [_root addSublayer:_armIcon[i]]; }
    _leaf = [CALayer layer]; [_root addSublayer:_leaf];
    _ring = [self shape]; _ring.fillColor = _ringFill.CGColor;
    _knob = [self shape];
    _catFill = [CAShapeLayer layer]; _catFill.fillColor = [UIColor colorWithWhite:1 alpha:0.9].CGColor; [_knob addSublayer:_catFill];
    _catLine = [CAShapeLayer layer]; _catLine.fillColor = nil; _catLine.strokeColor = [UIColor colorWithWhite:1 alpha:0.85].CGColor; _catLine.lineCap = kCALineCapRound; [_knob addSublayer:_catLine];
    for (int k = 0; k < K_N; k++) {
        _key[k] = [self shape];
        _icon[k] = [CALayer layer]; [_key[k] addSublayer:_icon[k]];
        if (k_name[k]) {
            _badge[k] = [CAShapeLayer layer]; _badge[k].fillColor = [UIColor colorWithWhite:1 alpha:0.94].CGColor; [_key[k] addSublayer:_badge[k]];
            _badgeText[k] = [CATextLayer layer]; _badgeText[k].string = k_name[k]; _badgeText[k].alignmentMode = kCAAlignmentCenter;
            _badgeText[k].foregroundColor = [UIColor colorWithWhite:0.42 alpha:1].CGColor; [_badge[k] addSublayer:_badgeText[k]];
        }
    }
    _active = YES;
    _poll = [NSTimer scheduledTimerWithTimeInterval:0.25 target:self selector:@selector(pollUpstream) userInfo:nil repeats:YES];
    [self applyVisibility];
    return self;
}
- (void)dealloc { [_poll invalidate]; }
- (CAShapeLayer *)shape {
    CAShapeLayer *l = [CAShapeLayer layer];
    l.fillColor = _idle.CGColor; l.strokeColor = _line.CGColor; l.lineWidth = 2;
    l.shadowColor = UIColor.blackColor.CGColor; l.shadowOpacity = 0.2; l.shadowRadius = 3; l.shadowOffset = CGSizeMake(0, 1);
    [_root addSublayer:l]; return l;
}
- (void)applyColors {   // raccoon's island glass, scaled by the Touch controls opacity of the in-game menu
    CGFloat o = dm_pad_opacity() / 100.0; _opacitySeen = dm_pad_opacity();
    _idle = [UIColor colorWithWhite:1 alpha:0.16 * o]; _on = [UIColor colorWithWhite:1 alpha:0.5 * o]; _line = [UIColor colorWithWhite:1 alpha:0.7 * o];
    _ringFill = [UIColor colorWithWhite:1 alpha:0.08 * o];
    _root.opacity = o < 1 ? (float)(0.4 + 0.6 * o) : 1;   // the icons and badges follow, a little less
}
// DmGamepad.m decides whether touch controls are offered at all (a controller, keyboard use, Tap mode), and the size and opacity: followed four times a second
- (void)pollUpstream {
    BOOL a = dm_pad_custom_offered();
    if (a != _active) { _active = a; [self reset]; [self applyVisibility]; }
    if (dm_pad_scale() != _scaleSeen) [self setNeedsLayout];
    if (dm_pad_opacity() != _opacitySeen) { [self applyColors]; [self setNeedsLayout]; }
}
- (void)applyVisibility {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _root.hidden = !_active;
    for (int k = 0; k < K_N; k++) {
        BOOL drawerKey = k == K_L || k == K_R || k == K_MINUS;
        _key[k].hidden = (_touchMode && k != K_TOUCH) || (drawerKey && !_drawer);
    }
    _dpad.hidden = _ring.hidden = _knob.hidden = _leaf.hidden = _touchMode;
    for (int i = 0; i < 4; i++) _dpadArm[i].hidden = _armIcon[i].hidden = _touchMode;
    [CATransaction commit];
}
- (void)arrange:(DmLayout)layout {
    if (CGRectEqualToRect(_layout.controls, layout.controls) && CGRectEqualToRect(_layout.game, layout.game) && _layout.separated == layout.separated && _layout.topSafeOnly == layout.topSafeOnly) return;
    [self reset]; _layout = layout; [self setNeedsLayout];
}
// ---- Geometry (DmGamepad.m's rules) ----
- (CGRect)safe { return CGRectIntersection(_layout.controls, UIEdgeInsetsInsetRect(self.bounds, dm_game_safe_insets(self.bounds, self.safeAreaInsets, _layout.topSafeOnly))); }
- (CGRect)corner { if (_layout.separated) return self.safe; UIEdgeInsets i = self.safeAreaInsets; i.left *= I_CORNER_IN; i.right *= I_CORNER_IN; return UIEdgeInsetsInsetRect(self.bounds, i); }
- (CGFloat)u {
    CGFloat base = _layout.separated ? MIN(MIN(self.safe.size.height / 430.0, self.safe.size.width / 700.0), 1.3) : MIN(self.bounds.size.height / 430.0, 1.3);
    return base * (dm_pad_scale() / 100.0);
}
- (CGPoint)keyPos:(int)k { CGRect s = self.corner; CGFloat u = self.u, x, y;
    switch (k) { case K_A: x = I_A_X; y = I_A_Y; break; case K_B: x = I_B_X; y = I_B_Y; break; case K_X: x = I_X_X; y = I_X_Y; break; default: x = I_Y_X; y = I_Y_Y; }
    return side(s, 1, x * u, CGRectGetMaxY(s) - y * u); }
- (CGFloat)keyR:(int)k { return (k == K_A ? I_A_R : I_KEY_R) * self.u; }
- (CGRect)pillRect:(int)k { CGRect s = self.safe; CGFloat u = self.u, w, h = I_TOP_H, x, y = I_TOP_Y; int right = 0;
    switch (k) {
    case K_ZL: case K_ZR: w = I_Z_W; x = I_Z_X; right = k == K_ZR; break;
    case K_PLUS: case K_MORE: w = I_AUX_W; x = I_AUX_X; right = k == K_PLUS; break;
    default: { int i = k == K_L ? 0 : k == K_R ? 1 : 2;   // the drawer, left-aligned under ZL
        w = I_DRAWER_W; h = I_DRAWER_H; y = I_DRAWER_Y; x = I_Z_X - I_Z_W / 2 + I_DRAWER_W / 2 + i * (I_DRAWER_W + I_DRAWER_GAP); } }
    CGPoint c = side(s, right, x * u, CGRectGetMinY(s) + y * u); w *= u; h *= u;
    return CGRectMake(c.x - w / 2, c.y - h / 2, w, h); }
- (CGPoint)touchCenter { CGRect s = self.safe; return side(s, 1, I_Z_X * self.u, CGRectGetMinY(s) + I_DRAWER_Y * self.u); }   // under ZR
- (CGPoint)stickHome { CGRect s = self.corner; return side(s, 0, I_STICK_X * self.u, CGRectGetMaxY(s) - I_PAD_Y * self.u); }
- (CGPoint)stickCentre:(int)i { return i ? _rCentre : _lFloat ? _lCentre : self.stickHome; }
- (CGFloat)stickR:(int)i { return (i ? I_RSTICK_R : I_STICK_R) * self.u; }
- (CGPoint)dpadCenter {   // above the stick and a little inward, the cross kept under the drawer on a short screen
    CGPoint h = self.stickHome; CGFloat u = self.u;
    CGFloat top = CGRectGetMinY(self.safe) + (I_DRAWER_Y + I_DRAWER_H / 2 + 2) * u + I_DPAD_R * u;
    return CGPointMake(h.x + I_DPAD_DX * u, MAX(h.y - (I_DPAD_Y - I_PAD_Y) * u, top));
}
- (CGFloat)dpadR { return I_DPAD_R * self.u; }
- (CGFloat)keyDistance:(int)k point:(CGPoint)p {   // normalized: <= 1 is a hit; round keys take a little beyond their edge, pills 8 u around them
    CGFloat u = self.u;
    if (k <= K_Y) return dist(p, [self keyPos:k]) / MAX([self keyR:k] * 1.2, 22);
    if (k == K_TOUCH) return dist(p, self.touchCenter) / MAX(I_TOUCH_R * u * 1.2, 22);
    CGRect r = [self pillRect:k];
    return MAX(fabs(p.x - CGRectGetMidX(r)) / (r.size.width / 2 + 8 * u), fabs(p.y - CGRectGetMidY(r)) / (r.size.height / 2 + 8 * u));
}
- (int)keyAt:(CGPoint)p {
    int best = -1; CGFloat bd = 1;
    for (int k = 0; k < K_N; k++) {
        if (_touchMode && k != K_TOUCH) continue;
        if ((k == K_L || k == K_R || k == K_MINUS) && !_drawer) continue;
        CGFloat d = [self keyDistance:k point:p];
        if (d <= bd) { bd = d; best = k; }
    }
    return best;
}
- (BOOL)dpadTakes:(CGPoint)p { return !_touchMode && dist(p, self.dpadCenter) / MAX(self.dpadR * I_DPAD_GRAB, 22) < 1; }
- (BOOL)stickTakes:(CGPoint)p {
    if (_touchMode || _stick[0]) return NO;
    if (dist(p, self.stickHome) / MAX([self stickR:0] * I_STICK_GRAB, 22) < 1) return YES;
    CGRect b = _layout.controls;
    return CGRectContainsPoint(b, p) && p.x < CGRectGetMidX(b) && p.y > self.dpadCenter.y + self.dpadR * I_DPAD_GRAB;
}
- (void)stickGrab:(CGPoint)p {   // on the ring: the ring stays; below the D-pad away from it: the ring is centred on the finger, kept clear of the D-pad and on the left half
    _lFloat = dist(p, self.stickHome) / MAX([self stickR:0] * I_STICK_GRAB, 22) >= 1;
    if (!_lFloat) return;
    CGRect b = _layout.controls; CGFloat R = [self stickR:0], top = self.dpadCenter.y + self.dpadR * I_DPAD_GRAB + R;
    CGFloat x = MIN(MAX(p.x, CGRectGetMinX(b) + R), CGRectGetMidX(b) - R), y = MIN(MAX(p.y, top), CGRectGetMaxY(b) - R);
    _lCentre = CGPointMake(x, MAX(y, top));
}
- (BOOL)rightTakes:(CGPoint)p { CGRect b = _layout.controls; return !_touchMode && !_stick[1] && p.x >= CGRectGetMaxX(b) - b.size.width * I_RSWIPE; }
- (uint64_t)dpadAt:(CGPoint)p {
    CGPoint c = self.dpadCenter; CGFloat dx = p.x - c.x, dy = p.y - c.y;
    if (hypot(dx, dy) < self.dpadR * 0.2) return 0;
    double a = atan2(-dy, dx) * 180 / M_PI; uint64_t m = 0;
    if (a > -67.5 && a < 67.5) m |= DM_BTN_RIGHT;
    if (a > 22.5 && a < 157.5) m |= DM_BTN_UP;
    if (a > 112.5 || a < -112.5) m |= DM_BTN_LEFT;
    if (a < -22.5 && a > -157.5) m |= DM_BTN_DOWN;
    return m;
}
- (CGPoint)knobOffset:(int)i {
    if (!_stick[i]) return CGPointZero;
    CGPoint h = [self stickCentre:i]; CGFloat dx = _stickNow[i].x - h.x, dy = _stickNow[i].y - h.y, d = hypot(dx, dy), R = [self stickR:i];
    if (d > R) { dx *= R / d; dy *= R / d; }
    return CGPointMake(dx, dy);
}
// ---- Touch ----
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)e { return _active && [super pointInside:p withEvent:e]; }   // inactive: DmGamepad.m takes every touch
- (BOOL)gameBegin:(UITouch *)t {
    if (!dm_game_touch_begins(_layout, [t locationInView:self])) return NO;
    for (int i = 0; i < 16; i++) if (!_game[i]) { _game[i] = t; [_owner setObject:@(T_GAME | (uint64_t)i << 8) forKey:t]; return YES; }
    return NO;
}
- (void)pushGame {
    CGRect b = _layout.game;
    if (b.size.width <= 0 || b.size.height <= 0) { dm_touch_set(NULL, 0); return; }
    dm_touch t[17]; int n = 0;
    for (int i = 0; i < 16; i++) if (_game[i]) { CGPoint p = dm_game_touch_point(b, [_game[i] locationInView:self]); t[n++] = (dm_touch){(uint32_t)i, (float)p.x, (float)p.y}; }
    if (_tapOn) { CGPoint p = dm_game_touch_point(b, _tapAt); t[n++] = (dm_touch){16, (float)p.x, (float)p.y}; }
    dm_touch_set(t, n);
}
- (void)gameTapAt:(CGPoint)p {   // a short tap on the game's touch screen: held about six frames, as the game samples its touch screen once a frame
    if (CGRectIsEmpty(_layout.game) || (_layout.separated && !CGRectContainsPoint(_layout.game, p))) return;
    _tapAt = p; _tapOn = YES; [self pushGame];
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 100 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{ self->_tapOn = NO; [self pushGame]; });
}
- (void)toggle:(int)k {
    if (k == K_TOUCH) { [self reset]; _touchMode = !_touchMode; } else _drawer = !_drawer;
    [self applyVisibility];
}
- (void)touchesBegan:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e {
    BOOL game = NO;
    for (UITouch *t in ts) {
        CGPoint p = [t locationInView:self];
        if (_layout.separated && !CGRectContainsPoint(_layout.controls, p)) { game |= [self gameBegin:t]; continue; }
        int k = [self keyAt:p];
        if (k == K_MORE || k == K_TOUCH) { [self toggle:k]; [_owner setObject:@(T_NONE) forKey:t]; [_feedback impactOccurredWithIntensity:0.6]; continue; }
        if (k >= 0) { [_owner setObject:@(T_KEY | (uint64_t)k << 8) forKey:t]; continue; }
        if (_touchMode) { game |= [self gameBegin:t]; continue; }
        if ([self dpadTakes:p]) [_owner setObject:@(T_DPAD) forKey:t];
        else if ([self stickTakes:p]) { [self stickGrab:p]; [_owner setObject:@(T_STICK) forKey:t]; _stick[0] = t; _stickNow[0] = p; }
        else if ([self rightTakes:p]) { [_owner setObject:@(T_RSTICK) forKey:t]; _stick[1] = t; _stickNow[1] = _rCentre = _rDownAt = p; _rDownT = t.timestamp; }
        else game |= [self gameBegin:t];
    }
    if (game) [self pushGame];
    [self recompute];
}
- (void)touchesMoved:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e {
    BOOL game = NO;
    for (UITouch *t in ts) {
        uint64_t v = [_owner objectForKey:t].unsignedLongLongValue; int c = (int)(v & 0xff); CGPoint p = [t locationInView:self];
        if (c == T_STICK) _stickNow[0] = p;
        else if (c == T_RSTICK) { _stickNow[1] = p; CGFloat d = dist(p, _rCentre), R = [self stickR:1];   // the centre follows a finger past the radius, so turning back responds at once
            if (d > R) _rCentre = CGPointMake(p.x - (p.x - _rCentre.x) * R / d, p.y - (p.y - _rCentre.y) * R / d); }
        else if (c == T_GAME) game = YES;
    }
    if (game) [self pushGame];
    [self recompute];
}
- (void)endTouches:(NSSet<UITouch *> *)ts tapped:(BOOL)ended {
    BOOL game = NO;
    for (UITouch *t in ts) {
        uint64_t v = [_owner objectForKey:t].unsignedLongLongValue; int c = (int)(v & 0xff);
        if (c == T_GAME && (v >> 8) < 16) { _game[v >> 8] = nil; game = YES; }
        if (ended && t == _stick[1]) { CGPoint p = [t locationInView:self];   // the right stick barely held and not moved: a tap on the picture
            if (t.timestamp - _rDownT < I_TAP_S && dist(p, _rDownAt) < I_TAP_MOVE) [self gameTapAt:_rDownAt]; }
        [_owner removeObjectForKey:t]; for (int i = 0; i < 2; i++) if (t == _stick[i]) { _stick[i] = nil; if (!i) _lFloat = NO; }
    }
    if (game) [self pushGame];
    [self recompute];
}
- (void)touchesEnded:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e { [self endTouches:ts tapped:YES]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)ts withEvent:(UIEvent *)e { [self endTouches:ts tapped:NO]; }
- (void)reset {
    [_owner removeAllObjects]; _stick[0] = _stick[1] = nil; _lFloat = NO; for (int i = 0; i < 16; i++) _game[i] = nil;
    [self pushGame]; [self recompute];
}
- (void)recompute {
    uint64_t bits = 0;
    for (UITouch *t in _owner) { uint64_t v = [_owner objectForKey:t].unsignedLongLongValue; int c = (int)(v & 0xff);
        if (c == T_KEY) bits |= k_bit[v >> 8] | 1ull << (40 + (v >> 8));   // bits 40+: which key is held, for drawing (never sent: masked below)
        else if (c == T_DPAD) bits |= [self dpadAt:[t locationInView:self]]; }
    int32_t ax[4] = {0};
    for (int i = 0; i < 2; i++) {
        CGPoint o = [self knobOffset:i]; CGFloat R = [self stickR:i], d = hypot(o.x, o.y), dz = R * I_DEAD;
        if (d <= dz) continue;
        CGFloat m = fmin((d - dz) / (R * I_FULL - dz), 1) / d;
        ax[i * 2] = (int32_t)lrint(o.x * m * DM_STICK_MAX); ax[i * 2 + 1] = (int32_t)lrint(-o.y * m * DM_STICK_MAX);
    }
    unsigned grip = (_stick[0] ? 1u : 0) | (_stick[1] ? 2u : 0);
    if ((bits & ~_bits) || (grip & ~_grip)) { [_feedback impactOccurredWithIntensity:0.6]; [_feedback prepare]; }   // one short feedback per press edge or stick grab
    _grip = grip;
    BOOL changed = bits != _bits; _bits = bits;
    pthread_mutex_lock(&g_mu); g_btn = bits & ((1ull << 40) - 1); memcpy(g_ax, ax, sizeof ax); pthread_mutex_unlock(&g_mu);
    dm_gamepad_publish();
    if (changed || _stick[0] || _lFloat) [self refresh]; else [self refreshKnob];
}
// ---- Drawing ----
- (void)layoutSubviews {
    [super layoutSubviews];
    _scaleSeen = dm_pad_scale();
    CGFloat u = self.u, scale = MAX(self.traitCollection.displayScale, 1), bh = I_BADGE_H * MIN(MAX(u, 0.85), 1.15);
    UIColor *white = [UIColor colorWithWhite:1 alpha:0.95];
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    _root.frame = self.layer.bounds;
    for (int k = 0; k < K_N; k++) {
        CGPoint c; CGFloat pt; CGPoint badgeAt;
        if (k <= K_Y) { c = [self keyPos:k]; CGFloat r = [self keyR:k]; pt = r * 0.72; setPath(_key[k], circlePath(c, r)); badgeAt = CGPointMake(c.x + r * 0.74, c.y - r * 0.74); }
        else if (k == K_TOUCH) { c = self.touchCenter; CGFloat r = I_TOUCH_R * u; pt = r * 0.95; setPath(_key[k], circlePath(c, r)); badgeAt = c; }
        else { CGRect rc = [self pillRect:k]; c = CGPointMake(CGRectGetMidX(rc), CGRectGetMidY(rc)); pt = rc.size.height * 0.44;
               setPath(_key[k], CGPathCreateWithRoundedRect(rc, rc.size.height / 2, rc.size.height / 2, NULL)); badgeAt = CGPointMake(CGRectGetMaxX(rc) - bh * 0.3, CGRectGetMinY(rc) + bh * 0.15); }
        placeIcon(_icon[k], symbolImage(k_icon[k], pt, scale, white), c);
        if (_badge[k]) {
            NSUInteger n = k_name[k].length; CGFloat w = MAX(bh, bh * 0.36 * n + bh * 0.5);
            CGPathRef bp = CGPathCreateWithRoundedRect(CGRectMake(badgeAt.x - w / 2, badgeAt.y - bh / 2, w, bh), bh / 2, bh / 2, NULL); _badge[k].path = bp; CGPathRelease(bp);
            _badgeText[k].contentsScale = scale; placeLabel(_badgeText[k], badgeAt, bh * 0.62);
        }
    }
    CGPoint c = self.dpadCenter; CGFloat R = self.dpadR, w = I_ARM_W * u, ro = 14 * u, in = 3 * u;
    setPath(_dpad, crossPath(c, R, w, ro, 6 * u)); _dpad.lineWidth = 2.5;
    static const struct { CGFloat dx, dy; const char *sym; } arms[4] = {{0, -1, "arrowtriangle.up.fill"}, {1, 0, "arrowtriangle.right.fill"}, {0, 1, "arrowtriangle.down.fill"}, {-1, 0, "arrowtriangle.left.fill"}};
    for (int i = 0; i < 4; i++) {
        CGFloat dx = arms[i].dx, dy = arms[i].dy, len = R - w;
        CGRect r = dx ? CGRectMake(dx > 0 ? c.x + w : c.x - R + in, c.y - w + in, len - in, 2 * (w - in)) : CGRectMake(c.x - w + in, dy > 0 ? c.y + w : c.y - R + in, 2 * (w - in), len - in);
        setPath(_dpadArm[i], CGPathCreateWithRoundedRect(r, MIN(ro - in, r.size.width / 2), MIN(ro - in, r.size.height / 2), NULL));
        placeIcon(_armIcon[i], symbolImage(@(arms[i].sym), 19 * u, scale, white), CGPointMake(c.x + dx * R * 0.62, c.y + dy * R * 0.62));
    }
    placeIcon(_leaf, symbolImage(@"leaf.fill", 12 * u, scale, [UIColor colorWithRed:0.55 green:0.85 blue:0.45 alpha:0.95]), c);
    setPath(_ring, circlePath(CGPointZero, [self stickR:0])); _ring.lineWidth = 2;
    CGFloat k = I_KNOB_R * u * 1.05, s = 2 * k / 60;
    _knob.bounds = CGRectMake(0, 0, 2 * k, 2 * k); setPath(_knob, catFace(s));
    _catFill.frame = _catLine.frame = _knob.bounds; _catLine.lineWidth = MAX(1.3 * s * 1.6, 1);
    CGPathRef fp = catFeatures(s); _catFill.path = fp; CGPathRelease(fp);
    CGPathRef lp = catLines(s); _catLine.path = lp; CGPathRelease(lp);
    [CATransaction commit];
    [self refresh];
}
- (void)safeAreaInsetsDidChange { [super safeAreaInsetsDidChange]; [self setNeedsLayout]; }
- (void)refreshKnob {
    CGPoint h = [self stickCentre:0], o = [self knobOffset:0];
    _ring.position = h;
    _knob.position = CGPointMake(h.x + o.x, h.y + o.y); _knob.fillColor = (_stick[0] ? _on : _idle).CGColor;
    CGFloat R = [self stickR:0]; CGAffineTransform t = CGAffineTransformMakeRotation(R > 0 ? o.x / R * 0.14 : 0);   // the cat leans into the push
    if (_stick[0] && R > 0) {   // and squishes against the ring when the finger goes past it: flatter along the push, wider across it
        CGFloat dx = _stickNow[0].x - h.x, dy = _stickNow[0].y - h.y, over = (hypot(dx, dy) - R * 0.92) / (R * 0.45), q = over <= 0 ? 0 : over >= 1 ? 1 : over * over * (3 - 2 * over);
        if (q > 0) { CGFloat a = atan2(dy, dx); t = CGAffineTransformConcat(CGAffineTransformRotate(CGAffineTransformScale(CGAffineTransformMakeRotation(a), 1 - 0.22 * q, 1 + 0.14 * q), -a), t); }
    }
    _knob.affineTransform = t;
}
- (void)refresh {
    [CATransaction begin]; [CATransaction setDisableActions:YES];
    for (int k = 0; k < K_N; k++) _key[k].fillColor = ((_bits >> (40 + k)) & 1 || (k == K_MORE && _drawer) || (k == K_TOUCH && _touchMode) ? _on : _idle).CGColor;
    _dpad.fillColor = _idle.CGColor; _dpad.strokeColor = _line.CGColor;
    static const uint64_t armBit[4] = {DM_BTN_UP, DM_BTN_RIGHT, DM_BTN_DOWN, DM_BTN_LEFT};
    for (int i = 0; i < 4; i++) _dpadArm[i].fillColor = (_bits & armBit[i] ? _on : UIColor.clearColor).CGColor;   // only a pressed arm fills its part of the cross
    _ring.fillColor = _ringFill.CGColor; _ring.strokeColor = _line.CGColor;
    [self refreshKnob];
    [CATransaction commit];
}
@end

// ---- The calls DmGamepad.m makes ----
static BOOL island_wanted(void) {
    static int want = -1;
    if (want < 0) {
        const char *e = getenv("DM_PAD_THEME");   // env.txt can turn it off (DM_PAD_THEME=default)
        NSString *f = [NSBundle.mainBundle.resourcePath stringByAppendingPathComponent:@"dm/pad_theme.txt"];
        NSString *s = [[NSString stringWithContentsOfFile:f encoding:NSUTF8StringEncoding error:nil] stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
        want = e ? !strcmp(e, "island") : [s isEqualToString:@"island"];
        if (want) fprintf(stderr, "front end: island touch gamepad (dm/pad_theme.txt)\n");
    }
    return want;
}
void dm_island_attach(UIView *pad) {
    if (!island_wanted()) return;
    CALayer *controls = pad.layer.sublayers.firstObject;   // DmGamepad.m's controls layer (the first it adds, before its menu button's view): made transparent; this view takes its touches
    if (controls && controls != pad.subviews.firstObject.layer) controls.opacity = 0;
    DmIslandPad *v = [[DmIslandPad alloc] initWithFrame:pad.bounds];
    [pad insertSubview:v atIndex:0];   // below DmGamepad.m's menu button, which keeps its own touches
    g_island = v;
}
void dm_island_arrange(UIView *pad, DmLayout layout) { (void)pad; [g_island arrange:layout]; }
void dm_island_reset(void) { DmIslandPad *v = g_island; if (v) dispatch_async(dispatch_get_main_queue(), ^{ [v reset]; }); }
void dm_island_state(uint64_t *buttons, int32_t axes[4]) {
    pthread_mutex_lock(&g_mu); *buttons = g_btn; memcpy(axes, g_ax, sizeof g_ax); pthread_mutex_unlock(&g_mu);
}
