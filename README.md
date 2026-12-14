# Ring Meter

A small always-on-top CPU and RAM monitor for macOS, built with Swift and SwiftUI.
Two round gauges made of glossy segments float above your windows, update every second
and stay out of your way.

<table>
  <tr>
    <th align="center">Solid</th>
    <th align="center">Glass</th>
  </tr>
  <tr>
    <td align="center"><img src="docs/ringmeter-solid.png" width="260" alt="Solid dark panel"></td>
    <td align="center"><img src="docs/ringmeter-glass.png" width="260" alt="Glass panel"></td>
  </tr>
</table>

Minimized, a widget is two vertical bars; pointing at them slides the percentages out on both sides.

<img src="docs/ringmeter-minimized.png" width="390" alt="Minimized widget: two vertical bars, and the same hovered with percentages at the sides">

## Features

- **Always on top.** Floats above other windows, on every Space and over full-screen apps.
  It never takes focus from the app you are working in.
- **Drag anywhere** to move it. It remembers its position and size between launches.
- **Resizable** from 30% to 200% in the right-click menu (a checkmark shows the current size),
  or drag an edge for anything in between. Proportions stay locked, and the CPU / RAM labels
  grow when the widget is small so they stay readable.
- **Top apps.** A small arrow on the bottom edge opens two panels below the widget: the three apps using
  the most CPU, and under it the three using the most memory. The arrow turns amber or red when CPU or RAM runs high.
  CPU is shown like Activity Monitor (100% = one full core), and helper processes are added
  to their app. Nothing is measured while the panels are closed.
- **Load colors.** The lit segments are blue, turn amber from 70% load and red from 90%.
- **Glass background** (optional). A blurred, semi-transparent panel that shows what is behind it.
  It follows your light or dark appearance setting.
- **Close and minimize.** Point at a widget for a red cross (close it, or quit if it is the only
  one) and **−**, which minimizes it to two vertical CPU and RAM bars with the same load colors.
  Point at the bars and the percentages slide out on both sides (for a remote machine, its host
  name below), with buttons to expand or close. Each widget remembers its
  position and whether it is minimized. The bars are at the widget's size until you give them
  their own in the same **Size** menu.
- **No Dock icon, no menu bar item.** Right-click the widget to change the size, switch the glass
  background on or off, or quit.

## Remote machine

Right-click and use **Show** to tick **This Mac**, one remote machine, or both. With both ticked
you get two widgets: this Mac's and a copy for the remote machine, placed below it the first
time. Each is its own window, so you can move and resize them separately. At least one stays
ticked. The remote list is the `Host` aliases in your `~/.ssh/config` (patterns
such as `Host *` are skipped, and `Include` lines are not followed). The choice is remembered.
The top-apps arrow belongs to this Mac's full widget and opens its two panels right under it.

The system `ssh` does the login with your own config and agent, in batch mode, so it never asks
for a password. If the key needs a passphrase, load it into the agent first (`ssh-add`). The app
reads no keys and stores no secrets.

Every 3 seconds it runs this one fixed command on the machine, over a connection that `ssh`
keeps open (`ControlMaster`), so there is no new login each time:

```sh
head -n 1 /proc/stat; grep -E '^(MemTotal|MemAvailable):' /proc/meminfo
```

CPU is the busy share between two readings; RAM is `1 - MemAvailable / MemTotal`. Output and host
names are never logged. When there is no fresh reading the rings show a status instead of old
numbers: *No host*, *Connecting*, *Offline*, *Auth failed* or *Timed out*. While readings
fail, the app waits longer after each attempt, up to a minute; untick and re-tick the host to
retry at once. Only Linux machines work for now.

## Requirements

- macOS 13 (Ventura) or later
- Xcode or the Xcode Command Line Tools (`xcode-select --install`) to build it

## Build and install

```sh
git clone https://github.com/meysammahfouzi/ring-meter-mac.git
cd ring-meter-mac
bash build.sh
```

`build.sh` compiles a release build, wraps it into `RingMeter.app` with its icon, signs it
ad hoc, installs it into `/Applications` (or `~/Applications` if that is not writable) and
launches it. After that you can start it from Spotlight by typing "RingMeter".

For a quick test without installing, run `swift run -c release`.

Run the tests with `swift test`. With only the Command Line Tools (no Xcode), it needs the
framework paths given in [CLAUDE.md](CLAUDE.md).

The app is signed only on your own machine, so the first time you open a copy that was
downloaded or moved, macOS may warn about an unidentified developer. Right-click the app and
choose **Open** once to allow it.

## How the numbers are measured

- **CPU:** the busy share (user, system and nice time) across all cores, measured between two
  one-second samples with `host_statistics`.
- **RAM:** app memory plus wired plus compressed memory as a share of installed memory, which
  matches "Memory Used" in Activity Monitor (`host_statistics64`).

## Project layout

```
Sources/RingMeter/
  App.swift            entry point (accessory app, no Dock icon)
  AppDelegate.swift    one floating panel per widget, sizing, hover, glass blur layer
  MeterView.swift      the gauges, size menu and glass styling
  MiniView.swift       the minimized form: two vertical bars
  HoverControls.swift  the close, minimize and expand buttons
  Reveal.swift         the pop-in animation on hover
  SystemSampler.swift  CPU, memory and swap sampling
  ProcessMonitor.swift  top CPU and memory apps for the drop-down panel
  RemoteSampler.swift  runs ssh on a timer, parses /proc/stat and /proc/meminfo
  SSHConfig.swift      reads Host aliases from ~/.ssh/config
  Settings.swift       remembered settings (glass, shown and minimized widgets, remote host)
Resources/icon_1024.png  app icon source, turned into an .icns by build.sh
Tests/RingMeterTests/    unit and offscreen rendering tests
docs/ANIMATIONS.md       everything that moves or fades
build.sh                 build, bundle, install and launch
```

## License

[MIT](LICENSE)
