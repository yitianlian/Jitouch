// Universal Control supplies focus. Only allowlisted gesture IDs travel
// between the paired Macs, on an authenticated Network.framework connection.
#import "JTPeer.h"
#import <Network/Network.h>
#import <Security/Security.h>
#import <notify.h>
#import <unistd.h>
#import <stdatomic.h>

static const char *service = "_jitouch-tap._tcp";
static int focusToken = -1;
static BOOL sender;
static nw_connection_t outgoing;
static nw_listener_t listener;
static atomic_bool ready;
static atomic_bool inbound;
BOOL JTPeerConnected(void) { return sender ? ready : inbound; }
static void (^receiveGesture)(NSString *, int64_t);

static NSArray<NSString *> *gestureIDs(void) {
    // Append only. The first three IDs are shared with the initial builds.
    static NSArray *ids;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ids = @[@"One-Fix Left-Tap", @"One-Fix Right-Tap", @"Three-Finger Tap",
                @"One-Fix Two-Slide-Down", @"One-Fix-Press Two-Slide-Down",
                @"Two-Fix Index-Double-Tap", @"Two-Fix Middle-Double-Tap",
                @"Two-Fix Ring-Double-Tap", @"Three-Finger Pinch-In",
                @"Four-Finger Click", @"Pinky-To-Index", @"Index-To-Pinky",
                @"Peer Move", @"Peer Resize", @"Peer End",
                @"Peer Four Begin", @"Peer Four End"];
    });
    return ids;
}

BOOL JTIsSender(void) { return sender; }

JTFocus JTCurrentFocus(void) {
    // Undocumented per-login notification. Bits 0 and 1 denote keyboard and
    // pointer focus respectively. Do not infer a target from cursor position.
    uint64_t state;
    if (focusToken < 0 || notify_get_state(focusToken, &state) != NOTIFY_STATUS_OK || state > 3)
        return JTFocusUnknown;
    return (JTFocus)state;
}

static BOOL matchesFocus(NSInteger tap, JTFocus focus, BOOL sending) {
    if (tap < 0 || tap >= (NSInteger)gestureIDs().count) return NO;
    if (sending) return focus == JTFocusBothAway || (tap == 2 && focus == JTFocusPointerAway);
    return focus == JTFocusLocal || (tap == 2 && focus == JTFocusKeyboardAway);
}

static int64_t milliseconds(void) {
    return (int64_t)(NSDate.date.timeIntervalSince1970 * 1000);
}

static BOOL fresh(uint64_t stamp, int64_t now) {
    return stamp >= (uint64_t)(now - 750) && stamp <= (uint64_t)(now + 750);
}

BOOL JTPeerFresh(int64_t timestamp) {
    return JTPeerConnected() && fresh(timestamp, milliseconds());
}

static BOOL allowed(NSString *gesture, NSDictionary *binding, JTFocus focus) {
    NSInteger tap = [gestureIDs() indexOfObject:gesture];
    if (!matchesFocus(tap, focus, NO) || ![binding[@"Enable"] boolValue]) return NO;
    NSString *action = binding[@"Command"];
    if (![binding[@"IsAction"] boolValue]) {
        // Only these exact local shortcuts. Discard device-specific low flag bits.
        if (!binding[@"KeyCode"] || !binding[@"ModifierFlags"]) return NO;
        NSUInteger modifiers = [binding[@"ModifierFlags"] unsignedIntegerValue] & 0xffff0000;
        NSUInteger code = [binding[@"KeyCode"] unsignedIntegerValue];
        if ([gesture isEqual:@"Four-Finger Click"]) return code == 21 && modifiers == 0x160000;
        return [gesture isEqual:@"Two-Fix Middle-Double-Tap"] && code == 17 && modifiers == 0x100000;
    }
    if (tap == 0 || tap == 1) return [action isEqual:@"Previous Tab"] || [action isEqual:@"Next Tab"];
    static NSDictionary *commands;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        commands = @{@"Three-Finger Tap": @"Middle Click",
                     @"One-Fix Two-Slide-Down": @"Close / Close Tab",
                     @"One-Fix-Press Two-Slide-Down": @"Quit",
                     @"Two-Fix Index-Double-Tap": @"Refresh",
                     @"Two-Fix Ring-Double-Tap": @"Launch Finder",
                     @"Three-Finger Pinch-In": @"Full Screen",
                     @"Pinky-To-Index": @"Zoom", @"Index-To-Pinky": @"Minimize",
                     @"Peer Move": @"Move / Resize", @"Peer Resize": @"Move / Resize"};
    });
    return [commands[gesture] isEqual:action];
}

BOOL JTCanReceiveGesture(NSString *gesture, NSDictionary *binding, int64_t timestamp) {
    return !sender && JTPeerFresh(timestamp) && allowed(gesture, binding, JTCurrentFocus());
}

static dispatch_data_t bytes(const void *p, size_t n) {
    return dispatch_data_create(p, n, NULL, DISPATCH_DATA_DESTRUCTOR_DEFAULT);
}

static nw_parameters_t parameters(NSData *pair) {
    nw_parameters_t p = nw_parameters_create_secure_tcp(^(nw_protocol_options_t tls) {
        sec_protocol_options_t options = nw_tls_copy_sec_protocol_options(tls);
        // The first eight random bytes are a public Bonjour identifier.
        sec_protocol_options_add_pre_shared_key(options,
            bytes((const uint8_t *)pair.bytes + 8, 32), bytes(pair.bytes, 8));
        sec_protocol_options_set_min_tls_protocol_version(options, tls_protocol_version_TLSv12);
        sec_protocol_options_set_max_tls_protocol_version(options, tls_protocol_version_TLSv12);
        sec_protocol_options_append_tls_ciphersuite(options, (tls_ciphersuite_t)TLS_PSK_WITH_AES_128_GCM_SHA256);
    }, ^(nw_protocol_options_t tcp) {
        nw_tcp_options_set_no_delay(tcp, true);
        nw_tcp_options_set_enable_keepalive(tcp, true);
        nw_tcp_options_set_keepalive_idle_time(tcp, 15);
    });
    nw_parameters_set_include_peer_to_peer(p, true);
    return p;
}

// One byte of gesture ID and eight bytes of big-endian Unix milliseconds.
// Drop delayed input after sleep or a stalled connection instead of replaying it.
enum { frameSize = 9 };

static dispatch_data_t frame(uint8_t tap, int64_t time) {
    uint8_t data[frameSize] = {tap};
    uint64_t stamp = CFSwapInt64HostToBig(time);
    memcpy(data + 1, &stamp, sizeof stamp);
    return bytes(data, sizeof data);
}

static NSString *decode(dispatch_data_t data, int64_t now, int64_t *timestamp) {
    if (!data || dispatch_data_get_size(data) != frameSize) return nil;
    const void *p;
    __attribute__((objc_precise_lifetime)) dispatch_data_t mapped = dispatch_data_create_map(data, &p, NULL);
    uint8_t tap = *(const uint8_t *)p;
    uint64_t stamp;
    memcpy(&stamp, (const uint8_t *)p + 1, sizeof stamp);
    stamp = CFSwapInt64BigToHost(stamp);
    if (tap >= gestureIDs().count || !fresh(stamp, now)) return nil;
    if (timestamp) *timestamp = (int64_t)stamp;
    return gestureIDs()[tap];
}

static void readGesture(nw_connection_t connection) {
    nw_connection_receive(connection, frameSize, frameSize,
        ^(dispatch_data_t data, nw_content_context_t context, bool complete, nw_error_t error) {
            int64_t timestamp;
            NSString *gesture = decode(data, milliseconds(), &timestamp);
            if (gesture && !error) receiveGesture(gesture, timestamp);
            if (complete || error || !data) nw_connection_cancel(connection);
            else readGesture(connection);
        });
}

static void listenForPeer(nw_parameters_t params, const char *name) {
    listener = nw_listener_create(params);
    nw_listener_set_queue(listener, dispatch_get_main_queue());
    if (name) nw_listener_set_advertise_descriptor(listener,
        nw_advertise_descriptor_create_bonjour_service(name, service, "local."));
    nw_listener_set_state_changed_handler(listener, ^(nw_listener_state_t state, nw_error_t error) {
        if (state == nw_listener_state_failed) NSLog(@"Jitouch peer listener failed: %@", error);
    });
    nw_listener_set_new_connection_handler(listener, ^(nw_connection_t connection) {
        // Limit concurrent handshakes. A stalled peer must not keep a slot forever.
        static unsigned active;
        if (active >= 4) {
            nw_connection_cancel(connection);
            return;
        }
        ++active;
        __block nw_connection_t current = connection;
        __block BOOL established = NO;
        nw_connection_set_state_changed_handler(connection, ^(nw_connection_state_t state, nw_error_t error) {
            if (state == nw_connection_state_ready) {
                // Only one authenticated sender owns a receiver at a time.
                if (inbound) {
                    if (current) nw_connection_cancel(current);
                    return;
                }
                established = YES;
                inbound = true;
                readGesture(current);
            }
            if (state == nw_connection_state_failed) {
                if (current) nw_connection_cancel(current);
            }
            if (state == nw_connection_state_cancelled) {
                if (established) {
                    inbound = false;
                    receiveGesture(@"Peer End", milliseconds());
                }
                current = nil;
                --active;
            }
        });
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 8 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (current && !established) nw_connection_cancel(current);
        });
        nw_connection_set_queue(connection, dispatch_get_main_queue());
        nw_connection_start(connection);
    });
    nw_listener_start(listener);
}

static void connectToPeer(nw_parameters_t params, nw_endpoint_t endpoint) {
    outgoing = nw_connection_create(endpoint, params);
    nw_connection_set_queue(outgoing, dispatch_get_main_queue());
    nw_connection_set_state_changed_handler(outgoing, ^(nw_connection_state_t state, nw_error_t error) {
        ready = state == nw_connection_state_ready;
        if (ready) NSLog(@"Jitouch gesture peer connected");
        if (state == nw_connection_state_failed) nw_connection_cancel(outgoing);
        if (state == nw_connection_state_cancelled) {
            outgoing = nil;
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
                connectToPeer(params, endpoint);
            });
        }
    });
    nw_connection_start(outgoing);
    // The receiver never sends payloads. Catch an orderly close as well as failures.
    nw_connection_t connection = outgoing;
    nw_connection_receive(connection, 1, 1, ^(dispatch_data_t data, nw_content_context_t context,
                                           bool complete, nw_error_t error) {
        nw_connection_cancel(connection);
    });
}

void JTSendGesture(NSString *gesture) {
    NSInteger tap = [gestureIDs() indexOfObject:gesture];
    if (!sender || !ready || !matchesFocus(tap, JTCurrentFocus(), YES)) return;
    int64_t time = milliseconds();
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!ready || !matchesFocus(tap, JTCurrentFocus(), YES) || milliseconds() - time > 250) return;
        nw_connection_t connection = outgoing;
        nw_connection_send(connection, frame((uint8_t)tap, time), NW_CONNECTION_DEFAULT_MESSAGE_CONTEXT,
                           true, ^(nw_error_t error) { if (error) nw_connection_cancel(connection); });
    });
}

BOOL JTStartPeer(NSString *role, NSString *path, void (^handler)(NSString *, int64_t)) {
    if (!role) return YES;
    if (![role isEqual:@"send"] && ![role isEqual:@"receive"]) return NO;
    NSDictionary *attributes = [NSFileManager.defaultManager attributesOfItemAtPath:path error:nil];
    if (![attributes.fileType isEqual:NSFileTypeRegular] || attributes.fileSize != 40 ||
        [attributes.fileOwnerAccountID unsignedIntValue] != getuid() || (attributes.filePosixPermissions & 077)) return NO;
    NSData *pair = [NSData dataWithContentsOfFile:path];
    if (pair.length != 40) return NO;
    NSString *key = [NSString stringWithFormat:@"user.uid.%u.com.apple.universalcontrol.inputstate", getuid()];
    if (notify_register_check(key.UTF8String, &focusToken) != NOTIFY_STATUS_OK) return NO;
    uint64_t identifier;
    memcpy(&identifier, pair.bytes, sizeof identifier);
    NSString *name = [NSString stringWithFormat:@"Jitouch-%016llx", CFSwapInt64BigToHost(identifier)];
    sender = [role isEqual:@"send"];
    if (sender) {
        connectToPeer(parameters(pair), nw_endpoint_create_bonjour_service(name.UTF8String, service, "local."));
    } else {
        receiveGesture = [handler copy];
        listenForPeer(parameters(pair), name.UTF8String);
    }
    return YES;
}
