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
| **Quit Finder** | Finder quits, so its Dock dot is gone. Open it from the Dock when you need it; close its window and it quits again. Desktop icons hide while it's closed. |
| **Hide running dots** | No indicator dots under any app in the Dock. |
| **Hide the Dock** | The Dock stays hidden until you switch it off. Open apps with Spotlight (⌘Space). |
| **Restore defaults** | Puts back exactly the settings you had before Dotless touched them. |

Under the hood it only uses standard macOS settings (`com.apple.dock` `show-process-indicators`, `autohide`, `autohide-delay`; `com.apple.finder` `QuitMenuItem`), and it remembers your originals so Restore is exact.

## From the terminal

```sh
D=~/Applications/Dotless.app/Contents/MacOS/Dotless
$D quit-finder    # or open-finder
$D hide-dots      # or show-dots
$D hide-dock      # or show-dock
$D restore
$D status
```

## Uninstall

```sh
curl -fsSL https://raw.githubusercontent.com/mes28io/dotless/main/uninstall.sh | sh
```

Restores your settings first, then removes the app.

## Build from source

```sh
git clone https://github.com/mes28io/dotless && cd dotless && ./build.sh
open build/Dotless.app
```

One Swift file, no dependencies. MIT licensed.

---

More free stuff: [github.com/mes28io/skills](https://github.com/mes28io/skills) — daily skill drops for Claude Code.
