# M3 polish — app icon, legend, device-test readiness

Small, focused. `docs/specs/M2-design.md` is binding.

1. **App icon** (iPhone + Watch + widgets use the app's icon): generate it **programmatically** with a Swift script (`apps/ios/scripts/make-icon.swift`, CoreGraphics, committed) so it is reproducible. Design: the three overlapping circles logo (clay `#E0714F`, indigo `#5B5BD6`, green `#2FA36B`, multiply-like overlap so the intersections read as darker blends) centred on warm paper `#F7F4EF`, no text. Also produce dark and tinted variants (iOS 18 single-size 1024 `AppIcon` with `appearances` luminosity dark/tinted in `Contents.json`). Watch: 1024 single-size, circles on black. Verify the icon shows on the simulator Home Screen (screenshot to `/tmp/3musts-shots/polish/`).
2. **Ring legends** (Watch rings, small widget, wherever "S M R" appears): use clear labels. "Stretch · Meditate · Move" where space allows, otherwise the SF Symbols of each must in its colour. Never the ambiguous "R".
3. **Device testing readiness** (the owner tests on a real iPhone 17 in the morning): check that the README Development section gives a copy-paste path: (a) start the dev stack bound to the LAN (`API_DEV_HOST=0.0.0.0`), (b) find the Mac's LAN IP (`ipconfig getifaddr en0`), (c) in the app, tap the version 5× in Profile → About and set the server, (d) Xcode: select the iPhone, Run. Make sure the Debug ATS settings allow plain HTTP to a LAN IP (`NSAllowsLocalNetworking` covers `.local` and IP literals? If not, add `NSAllowsArbitraryLoads` **Debug only**). Do **not** change Release.
4. Remove the stray `ThreeMustsUITests-Runner`-style app from the Home Screen screenshots only if trivial; otherwise ignore.

Verify: iOS and watchOS builds, `swift test` green. Screenshots: the Home Screen with the icon, the Watch rings with the new legend, and the small widget. No git commits. Final line containing only: POLISH_DONE
