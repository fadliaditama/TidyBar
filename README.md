# TidyBar

Lightweight native macOS menu bar manager built with Swift, AppKit, and SwiftUI. Requires no Accessibility or Screen Recording permissions.

## Features

- **Hide / Show Menu Bar Icons**: Uses a collapsible vertical divider (`|`) and toggle button in the macOS menu bar.
- **Smart Auto-Hide**: Automatically hides expanded icons after a configurable delay (5s to 60s), and pauses while your pointer is in the menu bar.
- **Hover to Expand**: Optional hover trigger on the toggle button.
- **Global Keyboard Shortcut**: Toggle hidden icons from anywhere (`⌃⌥B`, `⌃⌥H`, `⌘⇧B`, or `⌃⌥Space`).
- **Safe Order Protection**: Detects if the divider is dragged to the right of the toggle icon so the toggle button can never hide itself, with 1-click reset.
- **Launch at Login**: Native `SMAppService` integration.

## Build

```bash
chmod +x scripts/build-app.sh
./scripts/build-app.sh
```

The built application bundle is created at `dist/TidyBar.app`.

## Usage

1. Open `dist/TidyBar.app` (or copy it to `/Applications` for Launch at Login).
2. Hold **Command (`⌘`)** and drag menu bar icons to the **left** of the vertical divider (`|`) to hide them.
3. Click the TidyBar toggle icon (or press `⌃⌥B`) to hide or show those icons. Right-click the icon for quick actions and Settings.
