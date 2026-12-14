## Option 2 — "Instrument"
- Idea: DroidScreen as a piece of studio hardware: charcoal panels, LED status lights, mono readouts, tick-scale controls. Dark only (Mac window forced dark too).
- Tokens: bg `#111214`, panel `#18191B`, panel raised `#222326`, well (recessed) `#0C0D0E` with inner shadow `inset 0 1px 2px rgba(0,0,0,.6), inset 0 -1px 0 rgba(255,255,255,.04)`, hairline `#2C2D31`, text `#E9E9EC` / `#9A9BA2` / `#5F6068`, engraved label `#6B6C74` (uppercase, 10–11px, letter-spacing .12em). LEDs (the ONLY colors): live `#3BE07A`, warn/pairing `#FFB020`, error `#FF4632`, info `#59B7FF` (used only for Wi-Fi transport). LED glow = static `box-shadow: 0 0 8px currentColor` on lit elements only.
- Fonts: UI = **Inter Tight** 400/500/600; numerals/readouts = **Martian Mono** 400/500 (tabular). No serif.
- Scale: 10/12/14/16/20/28/56. Radii: panels 10, wells 8, keys 12, tiny 4. 1px top inner highlight `inset 0 1px 0 rgba(255,255,255,.05)` on panels.
- Controls: segmented controls as a row of recessed keys with an LED pip on the active one; sliders as a tick scale with snap labels (5·10·15·20·25·30 Mbps; 30·60·120 fps); toggles as small rocker with LED.
- Deck keys: 72dp+ recessed wells, engraved monochrome glyph, unlit; the "playing" media key and "Touch" mode key lit (green LED edge). Volume as a vertical segmented LED meter (64% → 13 of 20 segments lit).
- Icons: **Tabler** (MIT), 1.5 stroke.
- Signature: the **latency meter** — 20-segment LED bar mapped 0–100 ms (green ≤40, amber ≤70, red >70) next to "30" in Martian Mono 56px with "ms" engraved; the menu-bar item shows a green LED dot + "30".
