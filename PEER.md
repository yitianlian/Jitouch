# Universal Control for two Macs

This build forwards the following trackpad gestures between one pair of Macs.
Use the sender on the Mac with the physical trackpad. Both Macs need their
existing Jitouch settings. Enable Universal Control first. The focus signal
is undocumented and was checked on macOS 27.2.1. Use only one Universal
Control destination at a time. The signal identifies focus, not the other Mac.

| Trackpad gesture | Receiver action |
| --- | --- |
| One finger held, tap on the left or right | Previous or next tab |
| Three-finger tap | Middle click |
| One finger held, slide another down or up | Move or resize the window |
| One finger held, slide two fingers down | Close window or tab |
| One finger pressed, slide two fingers down | Quit the focused application, except Finder |
| Two fingers held, double-tap with index or ring finger | Refresh or launch Finder |
| Two fingers held, double-tap with middle finger | New tab in Google Chrome or Microsoft Edge Dev (⌘T) |
| Three-finger pinch in | Full screen |
| Four-finger physical click | Copy a selection of the screen to the clipboard (⌃⇧⌘4) |
| Roll from pinky to index or index to pinky | Zoom or minimize |

Click the destination window to give it keyboard focus. Lift your fingers
before starting a new gesture. Only middle click can work with pointer
focus alone. Close, quit and browser new-tab also require the window under
the pointer to be focused. The receiver checks its enabled mappings.
Only the two specific shortcuts above can be forwarded. No scripts or URLs
can be selected by the sender. This extension covers trackpad input only.

In move/resize mode, move the pointer normally. A short tap, a click,
a new two-finger stroke, loss of focus or connection, or a ten-second
timeout ends the operation. A four-finger click needs a physical button
event within 600 ms of placing all four fingers on the trackpad. A tap
alone will not trigger the screenshot shortcut.

If the peer is missing, remote gestures are dropped. They never fall back to
a local action. The sender pauses local trackpad commands during split focus.

## Make a private pair

Run `scripts/build-peer.sh` with Xcode on a Mac with the same CPU architecture
as the other Mac. It prints a new directory under `build/` with two folders.
The script does not install anything. Each app is ad-hoc signed and has a
separate identity from upstream Jitouch.

1. Keep Sender on the trackpad Mac. Privately copy the whole Receiver folder
   to the second Mac. Keep each app next to its matching `Jitouch.pair` file.
   It must belong to the logged-in user and have mode 600. Do not share it.
   Each build makes a new pair. For an upgrade keep the original matching
   pair files or replace both together. Ad-hoc builds may need renewed
   Accessibility approval after a binary change.
2. Put each folder in its final location before granting permissions.
   On each Mac, check the exact app you plan to run while the original
   Jitouch is still active. For example, from the Sender folder run

   ```sh
   log=$(mktemp)
   open -n -W --stderr "$log" "./Jitouch Sender.app" --args --check-accessibility
   cat "$log"
   ```

   Use the Receiver app name on the other Mac. In System Settings, open
   Privacy & Security → Accessibility and enable that specific build.
   The check waits up to five minutes. It verifies Accessibility, event
   posting permission and creation of an event tap without scheduling it.
   It does not read touch input, post events, or connect to another Mac.
   Wait for `Jitouch preflight: ready` before stopping a working copy.
3. Quit the original Jitouch from its menu on both Macs. Open Jitouch
   Receiver first, then Jitouch Sender. macOS may ask for Local Network
   access. The running apps keep retrying event tap creation if permission
   is granted later.
4. To stop, quit both test apps from the menu bar. Reopen the original Jitouch
   from its preference pane. These builds neither install a login item nor
   change the original on/off setting. Relaunch manually after logout.

## Transport and checks

Bonjour discovers the paired service. Network.framework uses TLS with a
random 32-byte shared key. A separate public 8-byte identifier names the
service. Each application frame contains a gesture or mode ID and a timestamp. Clocks must
agree within 750 ms. No raw coordinates, typed keys, commands, or application
names are sent. The link requires neither SSH nor a virtual device driver.

Run `scripts/test-peer.sh` for contact replay, routing checks and authenticated
loopback tests. For a two-Mac dry run, use the built `build/peer-tests` on both
Macs with a matching private pair file. On the receiver run
`./peer-tests --peer-receive /path/to/Jitouch.pair`, then on the sender run
`./peer-tests --peer-send /path/to/Jitouch.pair`. Append `--check-focus` to
both commands to test with actual Universal Control focus and receiver
bindings. Move the pointer to the receiver and click a safe area within one
minute. The test sends all protocol IDs and performs no UI actions. It does
not verify actual window behavior. Run `build/peer-tests --bindings` on each
Mac to check the local profile against the supported mappings. Use fresh
test keys that are separate from any running apps when testing the transport.
