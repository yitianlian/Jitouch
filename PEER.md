# Universal Control for two Macs

This experimental build handles three trackpad taps across one pair of Macs.
Use the sender on the Mac with the physical trackpad. Both Macs need their
existing Jitouch settings. Enable Universal Control first. The focus signal
is undocumented and was checked on macOS 27.2.1. Use only one Universal
Control destination at a time. The signal identifies focus, not the other Mac.

| Gesture | Allowed receiver bindings | Required focus on receiver |
| --- | --- | --- |
| One-Fix Left-Tap or Right-Tap | Previous Tab or Next Tab | Pointer and keyboard |
| Three-Finger Tap | Middle Click | Pointer |

After crossing, click once in the destination window to move keyboard focus
before switching tabs. Lift your fingers before starting a new gesture.
The receiver looks up its own bindings. Disabled or unsupported actions,
including arbitrary shortcuts, window control and launching apps, are ignored.
If the peer is missing, remote taps are dropped. They never fall back to a
local action. The sender pauses local trackpad commands during split focus.

## Make a private pair

Run `scripts/build-peer.sh` with Xcode on a Mac with the same CPU architecture
as the other Mac. It prints a new directory under `build/` with two folders.
The script does not install anything. Each app is ad-hoc signed and has a
separate identity from upstream Jitouch.

1. Keep Sender on the trackpad Mac. Privately copy the whole Receiver folder
   to the second Mac. Keep each app next to its matching `Jitouch.pair` file.
   It must belong to the logged-in user and have mode 600. Do not share it.
   Each build makes a new pair, so replace both sides together.
2. When ready to test, quit the original Jitouch from its menu on both Macs.
   Open Jitouch Receiver first, then Jitouch Sender. macOS may ask to allow
   Local Network and Accessibility. The apps do not grant these permissions.
3. To stop, quit both test apps from the menu bar. Reopen the original Jitouch
   from its preference pane. These builds neither install a login item nor
   change the original on/off setting. Relaunch manually after logout.

## Transport and checks

Bonjour discovers the paired service. Network.framework uses TLS with a
random 32-byte shared key. A separate public 8-byte identifier names the
service. Each application frame is a tap ID and a timestamp. Clocks must
agree within 750 ms. No raw coordinates, typed keys, commands, or application
names are sent. The link requires neither SSH nor a virtual device driver.

Run `scripts/test-peer.sh` for contact replay, routing checks and authenticated
loopback tests. For a two-Mac dry run, use the built `build/peer-tests` on both
Macs with a matching private pair file. On the receiver run
`./peer-tests --peer-receive /path/to/Jitouch.pair`, then on the sender run
`./peer-tests --peer-send /path/to/Jitouch.pair`. Append `--check-focus` to
both commands to test with actual Universal Control focus and global receiver
bindings. Move the pointer to the receiver and click a safe area within one
minute. The test sends three synthetic tap IDs and performs no UI actions.
