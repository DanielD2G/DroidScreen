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
