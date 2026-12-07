# Changelog

Hand-written, grouped under **Feature** / **Bug fix** / **Improvement**. Newest first.

## [Unreleased]

## 1.2.0 - 2026-12-07

### Improvement

- **Show** now has ticks: show this Mac, a remote machine, or both at once as two stacked widgets (#4).

## 1.1.0 - 2026-12-07

### Feature

- Show the CPU and RAM of a remote Linux machine over SSH (#1). Pick it in the right-click menu under **Show** (the `Host` aliases of `~/.ssh/config`). It uses the system `ssh` with your own keys and agent over one shared connection, and shows a status (connecting, offline, auth failed, timed out) instead of stale numbers.

