// Standalone test process. No Accessibility access, event injection or user defaults.
#import "../jitouch/Jitouch/JTPeer.m"
#include <assert.h>

static void checkPolicy(void) {
    for (int i = 0; i < (int)gestureIDs().count; i++) {
        for (int state = -1; state <= 4; state++) {
            assert(matchesFocus(i, state, YES) == (state == 3 || (i == 2 && state == 2)));
            assert(matchesFocus(i, state, NO) == (state == 0 || (i == 2 && state == 1)));
        }
        assert([decode(frame(i, 10000), 10000, NULL) isEqual:gestureIDs()[i]]);
    }
    NSDictionary *tab = @{@"Enable": @YES, @"IsAction": @YES, @"Command": @"Next Tab"};
    NSDictionary *middle = @{@"Enable": @YES, @"IsAction": @YES, @"Command": @"Middle Click"};
    assert(allowed(gestureIDs()[1], tab, JTFocusLocal));
    assert(allowed(gestureIDs()[2], middle, JTFocusKeyboardAway));
    assert(!allowed(gestureIDs()[2], tab, JTFocusLocal));
    assert(!allowed(gestureIDs()[1], tab, JTFocusPointerAway));
    assert(!allowed(gestureIDs()[1], @{@"Enable": @YES, @"IsAction": @YES, @"Command": @"Quit"}, JTFocusLocal));
    assert(!allowed(@"Quit", tab, JTFocusLocal));
    NSDictionary *shot = @{@"Enable": @YES, @"IsAction": @NO, @"KeyCode": @21, @"ModifierFlags": @1442059};
    NSDictionary *newTab = @{@"Enable": @YES, @"IsAction": @NO, @"KeyCode": @17, @"ModifierFlags": @1048840};
    assert(allowed(@"Four-Finger Click", shot, JTFocusLocal));
    assert(!allowed(@"Four-Finger Click", newTab, JTFocusLocal));
    assert(allowed(@"Two-Fix Middle-Double-Tap", newTab, JTFocusLocal));
    assert(!allowed(@"Two-Fix Middle-Double-Tap", shot, JTFocusLocal));
    assert(!allowed(@"One-Fix Two-Slide-Down", newTab, JTFocusLocal));
    assert(!allowed(@"One-Fix-Press Two-Slide-Down", @{@"Enable": @NO, @"IsAction": @YES, @"Command": @"Quit"}, JTFocusLocal));
    assert(!matchesFocus(NSNotFound, JTFocusBothAway, YES));
    assert(!decode(frame(255, 10000), 10000, NULL));
    assert(!decode(frame(0, 10000), 10751, NULL));
    assert(!decode(frame(0, 10000), 9249, NULL));
    assert(!decode(bytes("bad", 3), 10000, NULL));
}

static void sendSequence(void) {
    for (int i = 0; i < (int)gestureIDs().count; ++i)
        nw_connection_send(outgoing, frame(i, milliseconds()), NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT,
                           true, ^(nw_error_t error) { if (error) exit(3); });
}

static void runLoopback(BOOL mismatch) {
    NSMutableData *pair = [NSMutableData dataWithLength:40];
    arc4random_buf(pair.mutableBytes, pair.length);
    nw_parameters_t params = parameters([pair copy]);
    nw_parameters_set_local_endpoint(params, nw_endpoint_create_host("127.0.0.1", "0"));
    __block int count = 0;
    receiveGesture = ^(NSString *gesture, int64_t timestamp) {
        assert(!mismatch);
        assert([gesture isEqual:gestureIDs()[count++]]);
        if (count == gestureIDs().count) { puts("PASS: all authenticated gesture IDs"); exit(0); }
    };
    listenForPeer(params, NULL);
    if (mismatch) ((uint8_t *)pair.mutableBytes)[39] ^= 1;
    dispatch_source_t poll = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(poll, DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC, 0);
    __block BOOL started = NO;
    dispatch_source_set_event_handler(poll, ^{
        uint16_t port = nw_listener_get_port(listener);
        if (port && !started) {
            started = YES;
            char text[6];
            snprintf(text, sizeof text, "%u", port);
            connectToPeer(parameters(pair), nw_endpoint_create_host("127.0.0.1", text));
        } else if (ready) {
            assert(!mismatch);
            dispatch_source_cancel(poll);
            sendSequence();
        } else if (started && !outgoing && mismatch) {
            puts("PASS: unmatched pairing key rejected");
            exit(0);
        }
    });
    dispatch_resume(poll);
}

int main(int argc, const char **argv) {
    @autoreleasepool {
        checkPolicy();
        BOOL live = argc == 4 && !strcmp(argv[3], "--check-focus");
        if (argc == 2 && !strcmp(argv[1], "--bindings")) {
            NSString *path = [@"~/Library/Preferences/com.jitouch.Jitouch.plist" stringByExpandingTildeInPath];
            NSDictionary *settings = [NSDictionary dictionaryWithContentsOfFile:path];
            int total = 0;
            for (NSDictionary *app in settings[@"TrackpadCommands"]) {
                for (NSDictionary *binding in app[@"Gestures"]) {
                    NSString *gesture = binding[@"Gesture"];
                    if ([gesture isEqual:@"One-Fix One-Slide"]) {
                        assert(allowed(@"Peer Move", binding, JTFocusLocal));
                        assert(allowed(@"Peer Resize", binding, JTFocusLocal));
                    } else assert(allowed(gesture, binding, JTFocusLocal));
                    total++;
                }
            }
            printf("Validated %d local trackpad bindings\n", total);
            return total > 0 ? 0 : 1;
        }
        if (argc == 3 || live) {
            // Two-machine smoke test with the real Bonjour service and TLS.
            // Only the network path is exercised. This executable cannot post input.
            __block int received = 0;
            NSString *prefs = [@"~/Library/Preferences/com.jitouch.Jitouch.plist" stringByExpandingTildeInPath];
            NSDictionary *settings = live ? [NSDictionary dictionaryWithContentsOfFile:prefs] : nil;
            NSString *role = strcmp(argv[1], "--peer-send") == 0 ? @"send" : @"receive";
            if (!JTStartPeer(role, @(argv[2]), ^(NSString *gesture, int64_t timestamp) {
                assert([gesture isEqual:gestureIDs()[received++]]);
                if (live && ![gesture hasPrefix:@"Peer "]) {
                    BOOL matched = NO;
                    for (NSDictionary *app in settings[@"TrackpadCommands"]) {

                        for (NSDictionary *binding in app[@"Gestures"]) {
                            if ([gesture isEqual:binding[@"Gesture"]] && JTCanReceiveGesture(gesture, binding, timestamp)) {
                                matched = YES;
                                NSLog(@"Dry run: %@ -> %@, age %lld ms", gesture, binding[@"Command"], milliseconds() - timestamp);
                            }
                        }
                    }
                    if (!matched) { NSLog(@"Not matched: %@", gesture); exit(4); }
                }
                if (received == gestureIDs().count) { puts("PASS: received all gesture IDs over Bonjour"); exit(0); }
            })) return 1;
            if (JTIsSender()) {
                dispatch_source_t poll = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
                dispatch_source_set_timer(poll, DISPATCH_TIME_NOW, 10 * NSEC_PER_MSEC, 0);
                dispatch_source_set_event_handler(poll, ^{
                    if (!ready || (live && JTCurrentFocus() != JTFocusBothAway)) return;
                    dispatch_source_cancel(poll);
                    if (live) {
                        for (NSString *tap in gestureIDs()) JTSendGesture(tap);
                    } else sendSequence();
                    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                        exit(0);
                    });
                });
                dispatch_resume(poll);
            }
        } else {
            runLoopback(argc > 1 && strcmp(argv[1], "--mismatch") == 0);
        }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (live ? 60 : (argc == 3 ? 20 : 5)) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            fprintf(stderr, "peer test timeout\n");
            exit(2);
        });
    }
    dispatch_main();
}
