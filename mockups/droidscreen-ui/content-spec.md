# Shared content spec (every option shows exactly this)

Language: English UI copy (the apps are in English today). One HTML page per option with four labelled "boards" laid out on a neutral canvas:

## Board 1 — macOS menu bar popover (≈340pt wide), state: streaming over Wi-Fi
- Menu bar strip above it with the DroidScreen menu-bar icon in its "live" state.
- Header: app mark + "DroidScreen"; status "Streaming to POCO Pad".
- Connection line: "Wi-Fi · 192.168.0.140 · 5 GHz" (transport shown as Wi-Fi, alternative USB available).
- Live stats (3): Latency **30 ms** (p95 33 ms), Frame rate **57 fps** (target 60), Bitrate **2.5 Mbps** (cap 30). Plus a tiny 60-second latency sparkline (values between 28 and 36 ms, one spike to 41).
- Display line: "2560 × 1600 · Retina · HEVC".
- "Tablets" list:
  - POCO Pad — Wi-Fi · connected (current)
  - Galaxy Tab S9 — Wi-Fi · not paired → action "Pair"
- Actions: "Disconnect" (destructive, not default), "Settings…", "Quit DroidScreen".

## Board 2 — macOS settings window (≈720×520), sidebar + pane, pane shown: Display
- Sidebar: General, Display (selected), Devices, Deck, About.
- Display pane fields:
  - Resolution: 2560 × 1600 (Native) | 1920 × 1200 | 1600 × 1000 | 1280 × 800 — selected 2560 × 1600
  - Retina (HiDPI): on — helper "Sharper text, same workspace size"
  - Frame rate: 30 / 60 / 120 fps — selected 60 — helper "60 fps recommended over Wi-Fi"
  - Still-screen refresh: 1 / 10 / 15 / 30 fps — selected 10 — helper "Keeps the tablet responsive while saving battery"
  - Bitrate cap: slider 5–30 Mbps, value 30 Mbps — helper "Adapts down automatically on busy networks"
- Footer note: "Changes apply on next connection" + button "Reconnect now".

## Board 3 — Android tablet, waiting/pairing (landscape 16:10, shown at ~1280×800)
- Big device identity: "POCO Pad", "Ready on Wi-Fi as 192.168.0.140", "or connect a USB cable".
- 3 short steps: 1 Open DroidScreen on your Mac · 2 Choose "POCO Pad" in the menu bar · 3 Allow the connection here.
- Approval prompt (modal) on top: title "Allow “Daniel’s MacBook Pro”?", body "It will use this tablet as a display and receive your touch and pen input.", buttons "Deny" and "Allow" (equal size, ≥56dp), small text "You won't be asked again for this Mac."
- Footer: app version "DroidScreen 0.0.8".

## Board 4 — Android tablet, in-stream overlay (landscape 16:10, ~1280×800)
- Background: a believable Mac desktop being streamed (a code editor window + a terminal, drawn simply in CSS) — the overlay sits on top of it.
- Deck panel docked to one edge (≤30% of screen):
  - App shortcuts (6): Safari, Music, Notes, Terminal, Figma, Slack (draw simple monochrome glyph tiles, no brand logos needed).
  - Media: "Midnight City — M83", progress 2:41 / 4:03, prev / play-pause / next.
  - Volume: 64%, mute toggle.
- Quick controls: Finger mode (Touch | Mouse | Off — Touch selected), Stylus (Native | Mouse — Native), Lock, Hide.
- Stats chip: "30 ms · 57 fps · Wi-Fi".
- Edge handle to bring the Deck back after hiding.
