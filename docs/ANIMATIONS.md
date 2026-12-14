# Animations

Everything in Ring Meter that moves or fades. Change this file when you change one of them.

## Pop-in on hover

In `Sources/RingMeter/Reveal.swift`, applied with `.reveal(shown, order:, from:)`.

| | Appearing | Leaving |
| --- | --- | --- |
| Curve | spring, `response: 0.35`, `dampingFraction: 0.62` | ease-in, 0.15 s |
| Size | 40% → 100% | back to 40% |
| Opacity | 0 → 1 | 1 → 0 |
| Position | slides in from 8 pt below | back down |
| Stagger | 45 ms × `order` | none |

| What | `order` |
| --- | --- |
| Corner buttons of a full widget | cross 0, minimize 1 |
| Expand and close on a minimized widget | expand 0, close 1 |
| Percentages (or status) on a minimized widget | 0 |

Percentages and buttons lie over the bars. The host's name under a minimized remote widget appears without animation.

**Reduce Motion** (macOS setting): no growing or sliding, only the fade.

## Window fades and resizes

In `Sources/RingMeter/AppDelegate.swift`.

| When | Animation |
| --- | --- |
| A widget is opened or closed | fade, 0.18 s (`fadeDuration`) |
| A widget changes between full and minimized | the new form fades in, 0.25 s (`setCompact`) |
| The top-apps panels open or close | none (`setTray`) |
| A size is picked from the **Size** menu | the system's window resize (`setScale`) |

## Inside the widgets

| What | Animation | Where |
| --- | --- | --- |
| A pill of a ring or a bar turns on or off | ease-out, 0.25 s | `RingGauge`, `CompactView` |
