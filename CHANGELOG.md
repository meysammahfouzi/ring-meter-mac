# Changelog

Hand-written, grouped under **Feature** / **Bug fix** / **Improvement**. Newest first.

## [Unreleased]

## 1.3.0 - 2026-12-14

### Feature

- Pointing at a widget shows a red cross that closes it (or quits, if it is the only one) and a **−** that minimizes it to two vertical CPU and RAM bars. Pointing at the bars slides the percentages out on both sides and the remote machine's name below, with buttons to expand or close. Each widget remembers whether it is minimized, and the bars are at the widget's size until resized themselves (#10).

### Improvement

- This Mac and the remote machine are now separate windows, each moved and resized on its own (#10).

## 1.2.2 - 2026-12-10

### Bug fix

- A remote machine that can't be reached is no longer retried every few seconds. The wait doubles after each failed attempt (3, 6, 12 s and so on, up to 60 s) and goes back to 3 s as soon as a reading succeeds or you pick another host (#8).

## 1.2.1 - 2026-12-08

### Bug fix

- Closing the top-apps panels with both machines shown no longer leaves them on screen and hides the remote widget; the window now resizes without animation, after the change has settled, and the panels appear and disappear without a fade (#6).

## 1.2.0 - 2026-12-07

### Improvement

- **Show** now has ticks: show this Mac, a remote machine, or both at once as two stacked widgets (#4).

## 1.1.0 - 2026-12-07

### Feature

- Show the CPU and RAM of a remote Linux machine over SSH (#1). Pick it in the right-click menu under **Show** (the `Host` aliases of `~/.ssh/config`). It uses the system `ssh` with your own keys and agent over one shared connection, and shows a status (connecting, offline, auth failed, timed out) instead of stale numbers.

