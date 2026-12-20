// Replay contact frames through the real recognizers, replacing only peer I/O.
// Do not start an app, request Accessibility, or register an input listener.
#import "../jitouch/Jitouch/Gesture.m"
#include <assert.h>

static JTFocus focus;
static NSMutableArray *sent;
BOOL JTIsSender(void) { return YES; }
JTFocus JTCurrentFocus(void) { return focus; }
BOOL JTStartPeer(NSString *role, NSString *path, void (^handler)(NSString *, int64_t)) { abort(); }
BOOL JTCanReceiveTap(NSString *gesture, NSDictionary *binding, int64_t stamp) { abort(); }
void JTSendTap(NSString *gesture) { [sent addObject:gesture]; }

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
    }
    return 0;
}
