# Dotless

**Quit Finder. Hide the Dock's dots. Hide the Dock.** A tiny free menu bar app for macOS.

<p align="center"><img src="docs/panel-light.png" width="340" alt="Dotless panel"> <img src="docs/panel-dark.png" width="340" alt="Dotless panel, dark"></p>

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/mes28io/dotless/main/install.sh | sh
```

It installs to `~/Applications/Dotless.app` and opens it. Look for the dotted circle in your menu bar.

macOS 13 or later, Apple Silicon and Intel.

## What it does

| Switch | What changes |
|---|---|
| **Hide the dots** | No running dots under any app, Finder's included. Finder stays open, so it opens instantly. (macOS can only hide every app's dot, not just one.) |
| **Quit Finder** | Finder actually quits: its dot and your desktop icons go. Click Finder in the Dock and it opens on your screen; close its window and it quits again. Opening takes about a second, since Finder starts from scratch. |
| **Hide the Dock** | The Dock stays hidden until you switch it off. Open apps with Spotlight (⌘Space). |
| **Open at login** | On by default, so Dotless keeps working after a restart. |
| **Run in background** | Hides the menu bar icon; Dotless keeps working. Open Dotless again (Spotlight → "Dotless") to bring the icon back. |

Turning a switch off puts back exactly the setting you had before. `Dotless restore` (below) resets everything at once.

Under the hood it only uses standard macOS settings (`com.apple.dock` `show-process-indicators`, `autohide`, `autohide-delay`; `com.apple.finder` `QuitMenuItem`), and it remembers your originals so Restore is exact.

## From the terminal

```sh
D=~/Applications/Dotless.app/Contents/MacOS/Dotless
$D quit-finder    # or open-finder
$D hide-dots      # or show-dots
$D hide-dock      # or show-dock
$D restore        # put every setting back
$D hide-icon      # run in background; show-icon brings it back
$D status
```

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/mes28io/dotless/main/uninstall.sh | sh
```

Restores your settings and removes the login item first, then removes the app.

## Build from source

```sh
git clone https://github.com/mes28io/dotless && cd dotless && ./build.sh
open build/Dotless.app
```

One Swift file, no dependencies. MIT licensed.

---

More free stuff: [github.com/mes28io/skills](https://github.com/mes28io/skills) — daily skill drops for Claude Code.
