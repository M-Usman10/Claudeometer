# Claudeometer

**Your Claude Code 5‑hour session usage, live in the macOS menu bar.**

A minimal fork of [patwalls/headroom](https://github.com/patwalls/headroom), trimmed to one
job: an ambient gauge of your current session window. The menu bar shows `CC <session %>`,
colored calm → amber → red as you approach the limit. Open it for two meters and Quit —
nothing else.

## Install

One command — builds from source, ad‑hoc signed, no Xcode or Apple Developer account needed:

```sh
curl -fsSL https://raw.githubusercontent.com/M-Usman10/Claudeometer/main/install.sh | bash
```

Or from a clone:

```sh
git clone https://github.com/M-Usman10/Claudeometer.git && cd Claudeometer && ./install.sh
```

The installer builds `Headroom.app`, backs up any existing copy to `~/Desktop`, installs to
`/Applications`, clears quarantine, enables launch‑at‑login, and starts it.

**Requirements:** macOS 13+ and the Command Line Tools (`xcode-select --install`).

## What you get

- **Menu bar:** the live 5‑hour session % only (e.g. `CC 12%`) — calm below 70%, amber at 70%, red at 90%.
- **Dropdown:** the **Session (5h)** and **Week (7d)** meters with reset countdowns, then **Quit**.
- **Auto‑refresh:** every 15 s and whenever you open the dropdown.
- **Launch at login:** enabled automatically (no toggle to set).
- **Notifications:** macOS alerts at 70% / 90%, configurable via `~/.claude/headroom-prefs.json`.

Removed vs. upstream: the context meter, session cost, the model / “Updated” status line, and
every action item (Refresh Now, Copy Stats, Show All Stats, Repair Live Data, Open Claude Code,
Share, Update, and the Launch‑at‑Login toggle). This build has **no auto‑update**.

## How it works

Claude Code already knows your usage and renders the official 5h/7d numbers in its status line.
A tiny status‑line hook saves that data to `~/.claude/headroom-usage.json`, and the menu bar
reads it. No API, no network calls, no access to your token or Keychain. The whole data surface
is two files: [`Hook.swift`](app/Sources/Headroom/Hook.swift) (writes) and
[`Usage.swift`](app/Sources/Headroom/Usage.swift) (reads).

## Build manually

```sh
cd app
swiftc -O Sources/Headroom/*.swift -o /tmp/Headroom    # run the binary directly, or
./install.sh                                            # build + bundle + install
```

(`swift build` may fail on Command‑Line‑Tools‑only setups where SwiftPM's manifest step is
broken; the direct `swiftc` compile above and `install.sh` sidestep that.)

## Credit & license

Forked from [patwalls/headroom](https://github.com/patwalls/headroom) (MIT). All original
copyright is retained — see [LICENSE](LICENSE). Bundle id `sh.walls.headroom` is unchanged.
