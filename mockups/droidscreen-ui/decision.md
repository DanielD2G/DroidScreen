# Decision — DroidScreen UI directions

## Debate summary
- **Product/UX** ranked A > B > E > C > D; picked A, B, E. Key points: popover = state first, then 3 stats, then actions; Disconnect never default; equal-size Allow/Deny ≥56dp; overlay must be docked, ≤25–30% of screen, quick to dismiss; menu-bar icon should carry live state; dark tablet at night.
- **Art director** ranked B > E > C > A > D; picked B, E and A+D ("native editorial"). Key points: B is the most fitting personality (a developer's instrument), but no skeuo kitsch, keys unlit unless active; E's link should *be the logo*; A needs a typographic signature (display serif) or it's One Switch again; C is the default 2025 dark dashboard; D is a flashlight at night.
- **Front-end/design system** ranked A > C > E > B > D; picked A, C, E. Key points: A maps 1:1 to SwiftUI/M3; B's custom knobs/faders lose native accessibility; per-key hues break tokens; E's link must be one contained component with a state enum; tabular digits, throttled updates, no blur on Android overlays; suggested "native shell, instrument core".

## Chosen (3)
1. **Native Editorial** (A + D's serif + FE's instrument core). Kept because two roles ranked A first and the third agreed once it gets a signature. Risk "anonymous" mitigated with a display serif for heroes, a real logo and a mono telemetry module.
2. **Instrument** (B, restrained). Kept because UX and Art both picked it and it is the most on-character for a latency tool. FE's risk mitigated: controls stay native in structure (segmented, toggles, sliders with tick snaps) only dressed in the material; LEDs are the only colors; Deck keys unlit until pressed/active.
3. **Link Line** (E, contained). The only direction all three picked. Link capped to one strip in the popover and a thin edge in the overlay, hero only on the pairing screen; transport labelled with text + glyph, not dash-vs-solid alone; radar pulses travel *along* the line (from C).

## Dropped
- **C Signal Ember** — too close to Instrument (dark + one accent + big numbers); its radar rings go into Link Line.
- **D Paper Light** — light surfaces on a night-time monitor; its display serif goes into Native Editorial.

## Rules for every option (from the debate)
- Android overlay = compact opaque edge rail/drawer, ≤30% of the screen, no blur, quick hide + edge handle.
- Approval prompt: Mac name prominent, Allow/Deny equal size ≥56dp, Allow not pre-focused. Show a 4-digit match code "7316" on the tablet prompt (and mention it appears on the Mac).
- Menu-bar icon shows live state.
- Tabular/mono digits for all live numbers.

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

# Per-option visual specs

## Option 1 — "Native Editorial"
- Idea: feels like it shipped with macOS; quiet native structure; identity from a display serif + one accent + the telemetry module.
- Appearance: Mac boards in **light** appearance (show it can do light); tablet boards in dark (night-friendly), same accent.
- Tokens (light Mac): bg window `#F5F5F7`, sidebar `#EBEBEE`, grouped section `#FFFFFF`, separators `#E3E3E8`, text `#1D1D1F` / `#6E6E73` / `#A1A1A6`, accent **`#5B4BDB`** (indigo-violet, AA on white), accent tint `#EEEBFF`, live `#28A745`, warn `#C77700`, error `#D70015`. Popover = `rgba(246,246,248,0.86)` + `backdrop-filter: blur(30px) saturate(180%)` (allowed on the Mac popover only) over a soft macOS-like wallpaper gradient.
- Tokens (tablet dark): bg `#0E0E12`, surface `#18181E`, raised `#22222A`, text `#F2F2F5` / `#A0A0AB`, accent `#8B7BFF`, live `#32D74B`.
- Fonts: UI = system stack `-apple-system, BlinkMacSystemFont, "SF Pro Text", "Inter", system-ui` (load **Inter** 400/500/600 from Google Fonts as fallback). Display = **Instrument Serif** 400 (Google Fonts) only ≥28px: device name "POCO Pad", pairing headline, big latency number. Numbers = **IBM Plex Mono** 500 with tabular figures for stats.
- Scale: 11/13/15/17/22/34/64. Radii: popover 12, sections 10, controls 6, tablet cards 20. Shadows: macOS window shadow `0 20px 60px rgba(0,0,0,.25), 0 0 0 .5px rgba(0,0,0,.12)`.
- Settings: true grouped form look (rounded white sections, label left / control right, helpers in secondary 11px), sidebar with 20px squircle icons tinted with accent shades (not rainbow).
- Icons: **Lucide** (ISC), 1.75 stroke.
- Signature: the serif "POCO Pad" + a big serif "30 ms" latency with an 8px live dot and a 60-sample sparkline (the "instrument core") at the top of the popover.

## Option 2 — "Instrument"
- Idea: DroidScreen as a piece of studio hardware: charcoal panels, LED status lights, mono readouts, tick-scale controls. Dark only (Mac window forced dark too).
- Tokens: bg `#111214`, panel `#18191B`, panel raised `#222326`, well (recessed) `#0C0D0E` with inner shadow `inset 0 1px 2px rgba(0,0,0,.6), inset 0 -1px 0 rgba(255,255,255,.04)`, hairline `#2C2D31`, text `#E9E9EC` / `#9A9BA2` / `#5F6068`, engraved label `#6B6C74` (uppercase, 10–11px, letter-spacing .12em). LEDs (the ONLY colors): live `#3BE07A`, warn/pairing `#FFB020`, error `#FF4632`, info `#59B7FF` (used only for Wi-Fi transport). LED glow = static `box-shadow: 0 0 8px currentColor` on lit elements only.
- Fonts: UI = **Inter Tight** 400/500/600; numerals/readouts = **Martian Mono** 400/500 (tabular). No serif.
- Scale: 10/12/14/16/20/28/56. Radii: panels 10, wells 8, keys 12, tiny 4. 1px top inner highlight `inset 0 1px 0 rgba(255,255,255,.05)` on panels.
- Controls: segmented controls as a row of recessed keys with an LED pip on the active one; sliders as a tick scale with snap labels (5·10·15·20·25·30 Mbps; 30·60·120 fps); toggles as small rocker with LED.
- Deck keys: 72dp+ recessed wells, engraved monochrome glyph, unlit; the "playing" media key and "Touch" mode key lit (green LED edge). Volume as a vertical segmented LED meter (64% → 13 of 20 segments lit).
- Icons: **Tabler** (MIT), 1.5 stroke.
- Signature: the **latency meter** — 20-segment LED bar mapped 0–100 ms (green ≤40, amber ≤70, red >70) next to "30" in Martian Mono 56px with "ms" engraved; the menu-bar item shows a green LED dot + "30".

## Option 3 — "Link Line"
- Idea: the connection is the hero and the logo. Two rounded rectangles (laptop + landscape tablet) joined by a stroke. Ink background, one signal-yellow cable color.
- Tokens: ink `#0F1115`, surface `#171A20`, raised `#1F232B`, line `#2A2F39`, text `#F3F1EA` (warm white) / `#A8ABB3` / `#6C707A`, **cable `#F2D13A`** (signal yellow — the brand color, used for the link, primary buttons with ink text, active states), live `#5BD68A`, warn `#F2994A`, error `#EB5757`. Mac boards dark as well (ink), settings window ink.
- Fonts: UI = **Instrument Sans** 400/500/600 (Google Fonts); figures = **IBM Plex Mono** 400/500 tabular.
- Scale: 11/13/15/18/24/40/72. Radii: 14 cards, 10 controls, pills 999. Borders 1px `#2A2F39` instead of shadows; no blur anywhere.
- Logo/glyph: the link mark (SVG drawn inline): laptop outline + tablet outline + yellow connecting stroke; Wi-Fi = stroke with 3 small gaps and a tiny Wi-Fi glyph at midpoint; USB = solid stroke with a USB glyph. Always paired with the text label.
- Popover: a 44px link strip at the top (Mac glyph — yellow line — "POCO Pad" glyph, label "Wi-Fi · 30 ms" on the line), then stats, list, actions.
- Tablet pairing: hero link diagram across the screen, Mac on the left, tablet on the right, the yellow line with three pulse dots travelling along it (CSS animation, waiting screen only), IP in mono under the tablet; the approval card anchors at the middle of the line.
- Tablet overlay: a thin 4px yellow edge line on the side facing the Mac; the Deck rail slides from that edge with the line acting as its handle.
- Icons: **Phosphor** regular (MIT), 1.5 stroke look.
- Signature: the link mark everywhere (menu-bar icon, popover strip, pairing hero, overlay edge).
