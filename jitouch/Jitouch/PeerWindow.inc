// Included from Gesture.m. Only mode changes go over the wire. Universal Control
// already moves the pointer on the receiver, including between touch strokes.
static const double peerWindowDuration = 10;

static struct {
    int previous, fixedID, slidingID;
    MTPoint fixed, sliding;
    double start, tapStart;
    BOOL armed, active;
} peerSlide;

static void resetPeerWindowContacts(void) {
    memset(&peerSlide, 0, sizeof peerSlide);
}

// Runs on the same contact callback as the local One-Fix One-Slide recognizer.
// Track IDs rather than array indices since hover filtering can reorder contacts.
static BOOL peerWindowContacts(const Finger *data, int count, double timestamp) {
    int previous = peerSlide.previous;
    peerSlide.previous = count;
    if (peerSlide.active) {
        BOOL end = trackpadClicked || count > 2 || (count == 2 && previous <= 1) || !JTPeerConnected() ||
                   timestamp - peerSlide.start > peerWindowDuration;
        if (count == 1 && previous == 0) {
            peerSlide.tapStart = timestamp;
            peerSlide.fixed = data[0].normalized.pos;
        }
        if (count == 1 && lenSqr(data[0].px, data[0].py, peerSlide.fixed.x, peerSlide.fixed.y) >= .001)
            peerSlide.tapStart = 0;
        if (count == 0 && peerSlide.tapStart > 0 && timestamp - peerSlide.tapStart <= clickSpeed)
            end = YES;
        if (end) {
            JTSendGesture(@"Peer End");
            resetPeerWindowContacts();
        }
        return YES;
    }
    if (count != 2 || CGEventSourceButtonState(kCGEventSourceStateHIDSystemState, kCGMouseButtonLeft)) {
        peerSlide.armed = NO;
        return NO;
    }
    if (previous == 1 && lenSqrF(data, 0, 1) <= .2) {
        int i = data[1].px + data[1].py < data[0].px + data[0].py;
        peerSlide.fixedID = data[i].identifier;
        peerSlide.slidingID = data[!i].identifier;
        peerSlide.fixed = data[i].normalized.pos;
        peerSlide.sliding = data[!i].normalized.pos;
        peerSlide.start = timestamp;
        peerSlide.armed = YES;
        return NO;
    }
    if (!peerSlide.armed) return NO;
    int i = data[1].identifier == peerSlide.fixedID;
    const Finger *moving = &data[!i];
    if (data[i].identifier != peerSlide.fixedID || moving->identifier != peerSlide.slidingID ||
        timestamp - peerSlide.start > 2 * clickSpeed ||
        lenSqr(data[i].px, data[i].py, peerSlide.fixed.x, peerSlide.fixed.y) > .0001) {
        peerSlide.armed = NO;
        return NO;
    }
    double dx = moving->px - peerSlide.sliding.x, dy = moving->py - peerSlide.sliding.y;
    double ax = moving->px - peerSlide.fixed.x, ay = moving->py - peerSlide.fixed.y;
    if (moving->px <= data[i].px || dx * dx + dy * dy < .012) return NO;
    peerSlide.armed = NO;
    if (fabs(dx * ax + dy * ay) > .8 * hypot(dx, dy) * hypot(ax, ay) || !JTPeerConnected())
        return NO;
    peerSlide.start = timestamp;
    peerSlide.active = YES;
    trackpadClicked = 0;
    JTSendGesture(dy < 0 ? @"Peer Move" : @"Peer Resize");
    return YES;
}

// Receiver state belongs to the main queue. A generation binds pending timer
// callbacks to one specific window, even when two starts arrive back-to-back.
static struct {
    unsigned generation;
    CFTypeRef window;
    BOOL resize;
    double deadline;
    CGFloat x, y, lastX, lastY, baseX, baseY;
} peerDrag;

static BOOL peerWindowActive(void) { return peerDrag.window != NULL; }

static void stopPeerWindow(void) {
    if (!peerWindowActive()) return;
    ++peerDrag.generation;
    CFRelease(peerDrag.window);
    peerDrag.window = NULL;
    [cursorWindow orderOut:nil];
    [cursorWindow setIgnoresMouseEvents:NO];
}

static BOOL peerDragAllowed(void) {
    return enAll && enTPAll && !moveResizeFlag && JTPeerConnected() &&
        JTCurrentFocus() == JTFocusLocal && NSDate.date.timeIntervalSince1970 < peerDrag.deadline &&
        !CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonLeft) &&
        !CGEventSourceButtonState(kCGEventSourceStateCombinedSessionState, kCGMouseButtonRight);
}

static void peerWindowTick(unsigned generation) {
    if (generation != peerDrag.generation || !peerWindowActive()) return;
    if (!peerDragAllowed()) { stopPeerWindow(); return; }
    CGFloat x, y;
    getMousePosition(&x, &y);
    if (x != peerDrag.lastX || y != peerDrag.lastY) {
        CGFloat a = peerDrag.baseX + x - peerDrag.x, b = peerDrag.baseY + y - peerDrag.y;
        if (peerDrag.resize) {
            if (!setWindowSize(peerDrag.window, MAX(1, a), MAX(1, b))) { stopPeerWindow(); return; }
        } else {
            setWindowPos(peerDrag.window, a, b);
        }
        peerDrag.lastX = x;
        peerDrag.lastY = y;
        setCursorWindowAtMouse();
    }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 16 * NSEC_PER_MSEC), dispatch_get_main_queue(), ^{
        peerWindowTick(generation);
    });
}

static void peerWindowAction(NSString *gesture) {
    stopPeerWindow();
    BOOL resize = [gesture isEqualToString:@"Peer Resize"];
    if (!resize && ![gesture isEqualToString:@"Peer Move"]) return;
    peerDrag.deadline = NSDate.date.timeIntervalSince1970 + peerWindowDuration;
    if (!peerDragAllowed() || isMouseOnEmptySpace()) return;
    getMousePosition(&peerDrag.x, &peerDrag.y);
    peerDrag.window = activateWindowAtPosition(peerDrag.x, peerDrag.y);
    if (!peerWindowActive()) return;
    // The upstream lookup can fall back to an arbitrary AX element.
    CFTypeRef role = NULL;
    BOOL isWindow = AXUIElementCopyAttributeValue(peerDrag.window, kAXRoleAttribute, &role) == kAXErrorSuccess &&
                    role && CFEqual(role, kAXWindowRole);
    CFSafeRelease(role);
    if (!isWindow) { stopPeerWindow(); return; }
    peerDrag.resize = resize;
    peerDrag.lastX = peerDrag.x;
    peerDrag.lastY = peerDrag.y;
    peerDrag.baseX = peerDrag.baseY = NAN;
    if (resize) getWindowSize(peerDrag.window, &peerDrag.baseX, &peerDrag.baseY);
    else getWindowPos(peerDrag.window, &peerDrag.baseX, &peerDrag.baseY);
    if (!isfinite(peerDrag.baseX) || !isfinite(peerDrag.baseY) || !peerDragAllowed()) {
        stopPeerWindow();
        return;
    }
    cursorImageType = resize ? 1 : 0;
    [cursorWindow setIgnoresMouseEvents:YES];
    [[cursorWindow contentView] setNeedsDisplay:YES];
    setCursorWindowAtMouse();
    [cursorWindow setLevel:NSScreenSaverWindowLevel];
    [cursorWindow orderFront:nil];
    peerWindowTick(peerDrag.generation);
}
