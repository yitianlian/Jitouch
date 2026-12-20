#import <Foundation/Foundation.h>

// A launch without a peer role never registers a service or opens a connection.
typedef NS_ENUM(NSInteger, JTFocus) {
    JTFocusUnknown = -1,
    JTFocusLocal = 0,
    JTFocusKeyboardAway = 1,
    JTFocusPointerAway = 2,
    JTFocusBothAway = 3
};

BOOL JTStartPeer(NSString *role, NSString *path, void (^receiveGesture)(NSString *gesture, int64_t timestamp));
BOOL JTIsSender(void);
BOOL JTPeerConnected(void);
BOOL JTPeerFresh(int64_t timestamp);
JTFocus JTCurrentFocus(void);
void JTSendGesture(NSString *gesture);
BOOL JTCanReceiveGesture(NSString *gesture, NSDictionary *binding, int64_t timestamp);
