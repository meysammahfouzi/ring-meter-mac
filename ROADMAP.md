# Roadmap

What is left to reach the next milestone, by phase. Check items off as they land and add newly discovered ones.

## Phase 1

- [x] Remote machine: CPU and RAM over SSH (#1)
- [ ] Remote: macOS and BSD machines
- [ ] Remote: several hosts at once
- [ ] Remote: follow `Include` lines in `~/.ssh/config`
- [ ] Unit tests for the remote parsing and retry delay (needs full Xcode: neither XCTest nor Swift Testing loads with only the Command Line Tools)
- [ ] Remote: retry at once after wake or a network change, instead of waiting out the backoff (up to 60 s)
