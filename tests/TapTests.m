// Replay contact frames through the real recognizers, replacing only peer I/O.
// Do not start an app, request Accessibility, or register an input listener.
#import <Cocoa/Cocoa.h>
static bool buttonHeld;
#define CGEventSourceButtonState(source, button) (buttonHeld)
#import "../jitouch/Jitouch/Gesture.m"
#include <assert.h>

static JTFocus focus;
static NSMutableArray *sent;
BOOL JTPeerConnected(void) { return YES; }
BOOL JTPeerFresh(int64_t stamp) { return YES; }
BOOL JTIsSender(void) { return YES; }
JTFocus JTCurrentFocus(void) { return focus; }
BOOL JTStartPeer(NSString *role, NSString *path, void (^handler)(NSString *, int64_t)) { abort(); }
BOOL JTCanReceiveGesture(NSString *gesture, NSDictionary *binding, int64_t stamp) { abort(); }
void JTSendGesture(NSString *gesture) { [sent addObject:gesture]; }

static void contacts(int count, float secondX, double time) {
    Finger fingers[3] = {0};
    for (int i = 0; i < count; ++i) {
        fingers[i].state = MTTouchStateTouching;
        fingers[i].identifier = i + 1;
        fingers[i].size = 1;
        fingers[i].px = i == 0 ? .5 : (i == 1 ? secondX : .75);
        fingers[i].py = .5;
    }
    trackpadCallback(NULL, fingers, count, time, 0);
}

static void replay(int mask, double time, float dx, float dy) {
    Finger fingers[4] = {0};
    int count = 0;
    for (int i = 0; i < 4; ++i) {
        if (!(mask & (1 << i))) continue;
        Finger *f = &fingers[count++];
        f->identifier = i + 1;
        f->state = MTTouchStateTouching;
        f->size = 1;
        f->px = .20 + .19 * i + dx * (1 - i);
        f->py = .50 + (i ? dy : 0);
    }
    trackpadCallback(NULL, fingers, count, time, 0);
}

static void expect(NSArray *list) {
    if (![sent isEqual:list]) NSLog(@"Expected %@, saw %@", list, sent);
    assert([sent isEqual:list]);
    [sent removeAllObjects];
}

int main(void) {
    @autoreleasepool {
        sent = [NSMutableArray array];
        clickSpeed = .25;
        enAll = enTPAll = YES;
        focus = JTFocusBothAway;
        for (int i = 1; i <= 2; ++i) {
            contacts(1, 0, i);
            contacts(2, i == 1 ? .32 : .68, i + .10);
            contacts(1, 0, i + .16);
            contacts(0, 0, i + .18);
        }
        contacts(3, .33, 3);
        contacts(0, 0, 3.1);
        NSArray *expected = @[@"One-Fix Left-Tap", @"One-Fix Right-Tap", @"Three-Finger Tap"];
        assert([sent isEqual:expected]);

        contacts(3, .33, 4);
        contacts(0, 0, 4.5); // held too long
        contacts(3, .33, 5);
        CGEventCallback(NULL, kCGEventLeftMouseDown, NULL, NULL);
        contacts(0, 0, 5.1); // physical click
        contacts(3, .33, 6);
        focus = JTFocusLocal;
        contacts(0, 0, 6.1); // crossed before lift
        focus = JTFocusUnknown;
        contacts(3, .33, 7);
        contacts(0, 0, 7.1);
        assert([sent isEqual:expected]);
        focus = JTFocusBothAway;
        contacts(3, .33, 8);
        contacts(0, 0, 8.1);
        assert(sent.count == 4 && [sent.lastObject isEqual:@"Three-Finger Tap"]);
        puts("PASS: contact replay, click/hold suppression, crossing, invalid focus and recovery");
        [sent removeAllObjects];
        charRegIndexRingDistance = .33;
        for (int i = 0; i < 3; i++) {
            int fixed = 7 ^ (1 << i);
            replay(fixed, 10+i, 0, 0);
            replay(7, 10.04+i, 0, 0);
            replay(fixed, 10.08+i, 0, 0);
            replay(7, 10.13+i, 0, 0);
            replay(fixed, 10.17+i, 0, 0);
            replay(0, 10.19+i, 0, 0);
        }
        expect(@[@"Two-Fix Index-Double-Tap", @"Two-Fix Middle-Double-Tap", @"Two-Fix Ring-Double-Tap"]);
        for (int i = 0; i < 2; i++) {
            buttonHeld = i;
            replay(7, 14+i, 0, 0);
            replay(7, 14.06+i, 0, -.16);
            replay(7, 14.12+i, 0, -.22);
            replay(0, 14.18+i, 0, 0);
        }
        buttonHeld = NO;
        expect(@[@"One-Fix Two-Slide-Down", @"One-Fix-Press Two-Slide-Down"]);
        replay(7, 16, 0, 0);
        replay(7, 16.05, 0, .18);
        replay(0, 16.1, 0, 0);
        expect(@[]);
        replay(7, 17, -.06, 0);
        replay(7, 17.05, .12, 0);
        replay(0, 17.1, 0, 0);
        expect(@[@"Three-Finger Pinch-In"]);
        for (int i = 0; i < 2; i++) {
            replay(1, 20+i, 0, 0);
            replay(3, 20.1+i, 0, 0);
            replay(3, 20.16+i, 0, i ? .15 : -.15);
            replay(0, 20.21+i, 0, 0);
            replay(1, 20.26+i, 0, 0);
            replay(0, 20.32+i, 0, 0);
        }
        expect(@[@"Peer Move", @"Peer End", @"Peer Resize", @"Peer End"]);
        for (int i = 0; i < 2; i++) {
            replay(i ? 8 : 1, 23+i, 0, 0);
            replay(i ? 12 : 3, 23.04+i, 0, 0);
            replay(i ? 14 : 7, 23.08+i, 0, 0);
            replay(15, 23.12+i, 0, 0);
            replay(0, 23.17+i, 0, 0);
            expect(@[@"Peer Four Begin", @"Peer Four End", i ? @"Pinky-To-Index" : @"Index-To-Pinky"]);
        }
        replay(15, 26, 0, 0);
        CGEventCallback(NULL, kCGEventLeftMouseDown, NULL, NULL);
        CGEventCallback(NULL, kCGEventLeftMouseUp, NULL, NULL);
        replay(0, 26.15, 0, 0);
        expect(@[@"Peer Four Begin", @"Four-Finger Click", @"Peer Four End"]);
        replay(15, 27, 0, 0);
        replay(0, 27.15, 0, 0);
        expect(@[@"Peer Four Begin", @"Peer Four End"]);
        puts("PASS: double taps, down vs up, press, pinch, move/resize, both rolls and physical click");
    }
    return 0;
}
