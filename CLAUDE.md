# CLAUDE.md

Generic workflow rules (git, "pr", versioning, changelog, testing) come from the global `~/.claude/CLAUDE.md`. This file keeps only what is specific to this project.


## Stack

- Swift 5.9 Swift Package, SwiftUI + AppKit, macOS 13+. No external dependencies. Built into an app bundle by `build.sh`.

## Commands

- Checks before a PR: `swift build -c release` and `swift test`
- With only the Command Line Tools (no Xcode), `swift test` needs the CLT test framework paths:
  `F=/Library/Developer/CommandLineTools/Library/Developer/Frameworks; swift test -Xswiftc -F$F -Xswiftc -Xfrontend -Xswiftc -disable-cross-import-overlays -Xlinker -F$F -Xlinker -rpath -Xlinker $F`
- CI runs on pull requests only, not on `main`. Label a PR `ci-blocked` before pushing to skip it; run the checks locally.
- Tests cover settings rules, window sizing and offscreen rendering of the widgets; mouse actions and remote connections are checked by hand.

## Release

Used by the global `pr` skill.

- Version files: build.sh (CFBundleShortVersionString in the Info.plist heredoc)
- Changelog: `CHANGELOG.md` (hand-written, `## [Unreleased]` on top)
- Checks: `swift build -c release`, `swift test`
- Deploy: none: local macOS app, installed with ./build.sh
