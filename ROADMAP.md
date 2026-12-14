# Roadmap

What is left to reach the next milestone, by phase. Check items off as they land and add newly discovered ones.

## Phase 1

- [x] Remote machine: CPU and RAM over SSH (#1)
- [ ] Remote: macOS and BSD machines
- [ ] Remote: several hosts at once
- [ ] Remote: follow `Include` lines in `~/.ssh/config`
- [x] Close and minimize buttons; vertical bars when minimized (#10)
- [ ] Unit tests for the remote parsing and retry delay
- [ ] Remote: retry at once after wake or a network change, instead of waiting out the backoff (up to 60 s)
