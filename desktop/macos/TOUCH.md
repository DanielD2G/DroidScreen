# Native touchscreen on macOS

Build with the macOS 27 SDK and run on macOS 27 or newer for finger input.
Android sends normalized contacts. The signed XPC service creates a virtual
HID touchscreen for the stream and owns its lifetime. WindowServer handles
gestures. The pen and physical mouse use separate Accessibility-based paths.

## Development signing

1. Register an explicit App ID for `com.droidscreen.desktop.touch` with
   **HID Virtual Device (development)** in Apple Developer.
2. Register the Mac using its Provisioning UDID. Create a **macOS App
   Development** provisioning profile for that App ID, Mac and the Apple
   Development certificate selected by `DROIDSCREEN_CODESIGN_IDENTITY`.
3. Save the downloaded profile outside the checkout at
   `~/.config/droidscreen/touch.provisionprofile` or set
   `DROIDSCREEN_TOUCH_PROFILE` to its path. Run `bash scripts/build_macos.sh`.
   The script signs the service with the HID entitlement before signing the app.
4. Verify the installed bundle with
   `codesign --verify --deep --strict /Applications/DroidScreen.app`.
   While connected, check `hidutil list | grep 'DroidScreen Touch'` and
   look for `Native multitouch ready` in the DroidScreen log.

A development profile is scoped to registered Macs. Keep it out of release
artifacts. Distribution needs a profile authorizing the virtual HID entitlement
for that signing identity. Without native touch, video continues and finger
events are disabled.

## Display mapping and tests

The HID property `displayUUID` is undocumented. Recheck display binding on
each new macOS release. The host waits for the target screen to advertise
multitouch. WindowServer treats a scaled virtual display as a subrectangle
of its maximum framebuffer. The host scales each axis by the active backing
pixel count divided by the maximum pixel count, independently of video size.
Test the four corners, center and scrolling after a display mode change.

Run the contact lifecycle test from the repository root.

```sh
clang++ -std=c++17 -fsanitize=address,undefined -Iprotocol/include \
  desktop/macos/tests/contacts_test.cpp -o /tmp/dsContacts && /tmp/dsContacts
```

## Contact calibration

Android advertises physical DPI in hundredths via Bonjour (`dpi100`). USB
reads the internal panel's DPI using ADB. Use physical panel pixels and DPI
to set the virtual monitor size. Android's logical UI density can differ.
The HID contact width and height are the projected ellipse diameters, limited
to 5–12 mm as a tuning choice. They are independent of the Retina mode.

Finger down goes straight to the host. The tablet holds the initial position
within Android's scaled touch slop. A second pointer or crossing the radius
unlocks movement until the next gesture. Preserve an excursion in batched
input and send a move before lift when only the lift crossed the threshold.
macOS and the target app own long press, double tap and drag recognition.

Run `cd android && ./gradlew testDebugUnitTest` for the movement gate. On a
connected tablet, test a button inside a scroll view. A tap with small
movement should activate once. A swipe starting on the same button should
scroll without activation. Check title bar dragging separately.
