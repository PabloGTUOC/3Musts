# 3Musts design direction (iPhone, Watch and later web)

Mood: **calm, warm, tactile, a little playful.** A daily ritual, not a gym spreadsheet. It should feel like a well-made Apple Design Award habit app, never like a default `List` in grey `insetGrouped` style. **Do not ship plain system Lists or Forms on any primary screen.**

## Tokens (`ThreeMustsCore/Design/Theme.swift`, the single source)
- **Colour, each must has an identity** (adaptive light/dark, WCAG AA for text on surfaces):
  - Stretch: clay `#E0714F` (dark `#F08A6A`)
  - Meditate: dusk indigo `#5B5BD6` (dark `#8B8BFF`)
  - Move: fresh green `#2FA36B` (dark `#45C98A`). Each block gets a tint of Move's hue: legs `#2FA36B`, core `#1E8C8C`, upper `#6BAA2E`.
  - Background: warm paper `#F7F4EF` / ink `#0E0F12`. Surface: `#FFFFFF` / `#1A1C21`. Secondary text: `#6B6760` / `#A09B93`.
  - Streak: amber flame `#F5A524`.
- **Type:** SF Pro **Rounded** for headings and every number (`.fontDesign(.rounded)`, `.monospacedDigit()`). Sizes: hero numbers 56–72 bold, titles 28 bold, card titles 20 semibold, body 17. Supports Dynamic Type (use the text styles with the rounded design).
- **Shape:** cards with continuous corner radius 28. Buttons are capsules or radius 18. Spacing scale 4/8/12/16/24/32.
- **Depth:** light mode = a very soft shadow (y 8, blur 24, 6 % black). Dark mode = no shadow and a 1 px `white.opacity(0.06)` stroke.
- **Motion:** spring (`.snappy`/`.bouncy`) on ring progress; `.contentTransition(.numericText())` on counters; `.sensoryFeedback(.increase)` on every rep add and `.success` when a must completes. Respect Reduce Motion.
- **Iconography:** SF Symbols, hierarchical rendering. Stretch `figure.flexibility`, Meditate `brain.head.profile` or `leaf`, Move `figure.strengthtraining.functional`, streak `flame.fill`.

## Screens

### Sign in
Full-bleed paper background. The logo = three overlapping circles in the 3 must colours, with a "3Musts" wordmark in rounded bold. Tagline "Stretch. Meditate. Move. Every day." Two rounded fields on a surface card and a full-width capsule "Sign in" button in ink. Errors appear inline in clay. While signing in and downloading, show a progress view with "Getting today ready…" and the 3 circles pulsing.

### Today (root)
1. **Header:** the date ("Wednesday, 23 Dec") in secondary text, and the title "Today" in rounded bold. Top right: a streak chip (amber `flame.fill` + number, capsule). Tapping it is a no-op in M2a.
2. **Day hero:** a large triple **concentric ring** (stretch outer, meditate middle, move inner, each in its colour) with "2 of 3" in the centre, plus a one-line message ("Two down, one to go", "All three done — see you tomorrow ✓", "Fresh day. Start anywhere."). When all three are done → a confetti-free subtle glow and a success haptic.
3. **Move card (the primary one, largest):** a title row "Move", with "187 / 300" on the right. Three **block tiles** side by side, one each for legs, core and upper. Each tile has a ring in the block's tint, the exercise thumbnail in a circle inside the ring, the exercise name (2 lines max) and "64/100" under it, plus a small "L+R" badge on unilateral exercises. The selected tile is raised and outlined. Below the tiles is a **quick-add row**: big capsule buttons **+5 +10 +20 +25** (min 52 pt tall, block tint background at 15 %, tint text), then a "…" custom button and an undo `arrow.uturn.backward` icon button. One tap adds to the selected block. Default selection = the first block still under 100. Over-target reps show as "115/100" with the ring full and a small "+15" overflow label.
4. **Stretch card and Meditate card:** side by side (2 columns) or stacked on small widths. Each is a tall card washed with a gradient of its colour (top 18 % → bottom 6 %), with the icon, the title, a subtitle ("Set A · 10 min", "5 min · Breath counting") and a capsule "Start" button in the solid colour. Done state: the whole card fills with the solid colour, white text, a `checkmark.seal.fill` icon, and the subtitle "Done · 10:00".
5. A banner for rejected sync events (clay, dismissible). A tiny sync status dot in the header ("offline · 3 to sync").
- About is reached from a toolbar `info.circle` button. A tab bar is not needed in M2a.

### Stretch player (full-screen cover, always dark)
Top: a close button, a progress row of 9 step dots (with a half-fill for per-side steps) and the set label. Centre: the exercise illustration in a big rounded card (or a large SF Symbol plus the focus label when there is no image, i.e. custom steps). Under it: the exercise name (title), a side pill "Left side"/"Right side", and the cue "ribs down, long exhale" in clay italics when present. A **big countdown ring** (clay) with the seconds in 72 pt rounded. "Next: Cat-cow" in secondary text. During transitions the ring turns grey with "Get ready · 5". Bottom: a large circular pause/play button (72 pt) and a skip button. Haptics at each step and side change. Finish → a summary sheet "9:42 active · Stretch done ✓" and a "Back to Today" button.

### Meditation (full-screen cover, always dark, indigo night gradient)
- **Setup sheet:** 3 practice cards (icon, name, one-line description), opener segmented control (Box / 4-7-8), duration shown and not editable (the day's target), and "Begin".
- **Session:** a central **breathing circle** that slowly scales (in = grow, hold = still, out = shrink) with a soft glow, the phase label "Breathe in · 4" under it, and the segment label at the top ("Settle", "Opening breaths 2/4", "Body scan · Hips", "Close"). Thin overall progress bar at the very top. The dizziness note sits in small text during the opener. Minimal controls: pause and end (end asks for confirmation if before target). Bell + haptic at segment changes. Finish → "5:00 · Meditate done ✓".

### About
A styled card, not a List: logo, version, the RepDB link (must be a visible tappable link), the free-exercise-db credit, and the safety text.

## Quality bar (the architect will review screenshots against this)
- No default grey grouped lists on Today, the players or Sign in.
- Light **and** dark screenshots both look intentional.
- Numbers never jump layout (monospaced digits).
- Every tappable target ≥ 44 pt. Quick-add buttons ≥ 52 pt.
