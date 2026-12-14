# DroidScreen UI — visual research

Brief: one visual identity across (a) the macOS app, to be rebuilt in SwiftUI — menu bar popover + settings window — and (b) the Android tablet app (landscape 2560x1600) — waiting/pairing screen + in-stream overlay (Deck, quick controls, stats). Product: turns an Android tablet into a low-latency second screen for a Mac over USB or Wi-Fi. Current identity: near-black `#000008`, violet accent `#8B5CF6`, "glass" panels, generic "D" icon.

Sources: Dribbble searches `macos-menu-bar-app`, `macos-settings`, `connect-device-pairing`, `control-panel-ui`, `stream-deck`, `tablet-dashboard-dark`, `android-tablet-app`, `remote-desktop-app` (~70 shots scanned, 20 examined).

## References

1. **macOS battery app** — Jesus Fidalgo — https://dribbble.com/shots/24095931-macOS-battery-app
   Dark translucent popover over a blue wallpaper, left mini-nav with uppercase micro labels (STATUS / HEALTH / POWER ADAPTER), 2x2 tile grid each with a tiny ring gauge + big value ("75%", "1h 8m"). Palette: popover `#2B2D35` @ ~85% alpha, text `#E8E9EE`, accents orange `#F5A623` / green `#3DDC84`. Good: dense telemetry legible at a glance; ring gauges per metric. Risk: tiles get tiny in a real 320pt popover.
2. **Totals App** — https://dribbble.com/shots/25381853-Totals-App
   Native NSMenu with nested submenus on a saturated violet `#5B2BE0` brand field; a price pill in the menu bar. Good: shows that the menu-bar *icon* itself can carry live data. Risk: pure NSMenu is limited for rich status.
3. **Clocker redesign** — https://dribbble.com/shots/5586389-Clocker-redesign
   Light and dark twins of the same popover; calendar grid + big tabular time ("12:54", "9:32") in a thin grotesque. Palette light `#F7F7F8`/text `#1D1D1F`; dark `#1E1E20`. Good: identical layout in both appearances; big tabular numerals as the hero. Distinctive: time numbers at ~40pt light weight.
4. **One Switch (Dark/Light)** — https://dribbble.com/shots/6255811-One-Switch-Dark-Light
   Popover that is just a list of rows with iOS-style toggles, icon in a 20pt rounded square per row, footer CTA buttons. Blue `#0A84FF` toggles. Good: zero learning curve, very "native". Risk: anonymous if nothing else carries identity.
5. **Alarm, Stopwatch and Timer for macOS** — https://dribbble.com/shots/17637730
   Small native windows over Monterey wallpapers, segmented controls, green start pill `#30D158`. Good: compact native windows with one strong primary action.
6. **Jira Time Tracker variants** — https://dribbble.com/shots/23702894
   Light Big Sur window, a centered "connect" state with a 3D-ish app glyph and floating objects; second state is a dense list. Good: a dedicated empty/connect state that is friendly instead of a blank list.
7. **Native — macOS Settings Screens** — https://dribbble.com/shots/23970985
   Many settings panes rendered as true System Settings: grouped inset forms, sidebar, Sonoma wallpapers. Palette system greys `#ECECEC` / `#FFFFFF`, accent `#007AFF`. Good: proves "native grouped Form" is the cleanest settings pattern and maps 1:1 to SwiftUI `Form { Section {} }.formStyle(.grouped)`.
8. **MacOS Settings Sidebar** — https://dribbble.com/shots/27165442
   White window on a deep red/black wallpaper, sidebar items with colored 20pt squircle icons (blue), detail pane with a stat ("124 WPM") and a violet bar chart. Good: sidebar + one data viz in a settings pane. Distinctive: colored squircle icons.
9. **Settings MacOS (glass)** — https://dribbble.com/shots/18782016
   Settings card floating on a loud pink→orange→blue gradient with a frosted panel, avatar, two-column grouped options. Risk: decoration over function; contrast suffers.
10. **Device Pairing Onboarding** — https://dribbble.com/shots/27303819
   Light iOS sheet: product photo, "Connect your speaker", one instruction line, a "Reopen pairing" row with a small timer chip. Palette white / `#111` / blue dot. Good: pairing explained in one sentence + one action + visible countdown.
11. **IoT Device Connection Flow (dark)** — https://dribbble.com/shots/27097268
   Deep oxblood `#2A0B0B`→black, concentric radar rings while searching, then a found-device card, red primary `#E5332A` buttons. Good: the "searching" state has motion and drama (radar rings); one hot accent on near-black.
12. **Mac OS Concept — Wireless Device Connect** — https://dribbble.com/shots/12090514
   Real photo of an iMac and a hand; a small toast "Connected" slides in on the display. Good: the connection moment as a small, confident system toast.
13. **SmartCast — Screen Mirroring App UI** — https://dribbble.com/shots/26137404
   Dark navy `#0F1B2D` cards, electric green `#3BE477` "Connected" pill, big device names, mirrored-screen thumbnails. Good: state color-coding (green = live) that reads across a room.
14. **Smart Remote** — https://dribbble.com/shots/27009323
   Navy-blue gradient phone with a circular D-pad and pill buttons. Good: big touch targets for a remote; tactile circular control.
15. **Recessed Circular Light Buttons** — https://dribbble.com/shots/27743070
   Charcoal `#2A2B2E` surface with recessed wells; buttons light up from inside (red `#FF3B2F`, lime `#C6F432`, green `#2BD94A`) with soft glow. Distinctive: LED-lit physical buttons — perfect metaphor for Deck keys and status lights.
16. **Slider & Fader Control Panel kit** — https://dribbble.com/shots/27731231
   Monochrome dark hardware faders, tick marks, knurled knobs, tiny mono labels. Good: precise, instrument-like value controls (bitrate, fps) with tick scales.
17. **Luxury Dark Mode IoT Control Panel** — https://dribbble.com/shots/27738748
   Photo hero of a living room, right column of device rows with teal toggles `#2EC4B6`, a radial temperature gauge, small bar chart; surfaces `#121417`/`#1B1E22`. Good: calm dark luxury, teal single accent, generous spacing.
18. **Boatswain: Stream Deck Configurator** — https://dribbble.com/shots/19365039
   3D render of a Stream Deck with glowing colored keys on black. Good: the Deck as physical colored keys, each with its own hue.
19. **Personal Task — Tablet Dashboard (dark)** — https://dribbble.com/shots/27637209
   Linear-like dark tablet UI: narrow sidebar, dense list rows, tiny colored status dots, `#0E0F12` bg, gradient warm header strip. Good: tablet density done right with a sidebar.
20. **Nuvia — Patient Overview (Tablet)** — https://dribbble.com/shots/27820518
   Dark tablet with bento cards, a big "72" stat, line chart, avatar; card radius ~16, `#15171C`. Good: bento layout for a landscape tablet with one huge number.

## Candidate directions

**A. System Native ("Ships with macOS")** — refs 4, 7, 8, 3, 10. Pure Apple idiom: vibrancy popover, grouped inset Form settings with sidebar + colored squircle icons, SF-style system type, follows light/dark automatically. Android mirrors it with Material 3 tonal surfaces in the same accent. Maps 1:1 to SwiftUI. Identity comes from one brand color + a real logo, not from chrome.

**B. Instrument Console ("Hardware rack")** — refs 15, 16, 18, 1, 14. Dark charcoal hardware: LED status lights (green = live, amber = pairing), mono numerals for latency/fps/bitrate, tick-scale sliders for bitrate and fps, Deck keys as recessed backlit buttons each with its own hue. Signature: the live-latency readout as an instrument with an LED bar.

**C. Signal Ember ("One hot accent on black")** — refs 11, 13, 17, 20. Warm near-black with a single saturated accent; the pairing/searching state is concentric radar rings; status pills color-coded; bento cards on the tablet with one giant number (latency). Calm but dramatic.

**D. Paper Light ("Editorial calm")** — refs 3, 10, 6, 12. Light warm-paper surfaces, editorial serif for the big numbers and device names, hairline rules instead of cards, a friendly illustrated connect state. Stands out among dark "tech" apps; risk on a tablet used as a monitor at night.

**E. Link Line ("The connection is the hero")** — refs 12, 13, 20, 2. Every screen is organised around a visual Mac ↔ tablet link: a line/beam whose color and thickness encode transport (USB solid, Wi-Fi dashed) and quality (latency). Menu-bar icon shows live state. Distinctive and on-message; risk of becoming a gimmick if the link takes too much space.
