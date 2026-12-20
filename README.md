# MyClipboard — macOS Menu Bar Clipboard Manager

Lightweight, native menu bar clipboard manager. Zero external dependencies — pure Swift + Apple's built-in frameworks (SwiftUI, AppKit, Carbon, ServiceManagement). Compiles with `swiftc` + Xcode Command Line Tools only.

## Features

- **Menu bar app** (`LSUIElement = true`) — shows `doc.on.clipboard` icon, no Dock icon. Left-click opens popover with history, **Clear Unpinned**, **Launch at Login** (SMAppService), and **Quit**.
- **Clipboard monitoring** — polls `NSPasteboard.general.changeCount` every 0.4s; text + PNG images (`~/Library/Application Support/MyClipboard/images/`); dedup (move-to-top), ignores empty strings, persists last 50 items to `history.json`.
- **Global hotkey `Shift + Command + C`** via Carbon `RegisterEventHotKey`. Opens a centered **Spotlight-style `NSPanel` (`.nonactivatingPanel`)** with search, Up/Down, Enter to paste, Esc to close. Paste writes to `NSPasteboard`, hides panel, returns focus, and simulates `Command+V` via `CGEvent`. Shows **Accessibility banner** if `AXIsProcessTrusted()` is false with a button to open System Settings.
- **Pinning & actions** — pin/unpin (pinned stay on top and survive Clear Unpinned), delete per item (trash icon / context menu), relative timestamps, char count / image dimensions.

## Build

```bash
./build.sh          # builds /Applications/MyClipboard.app (arm64, macOS 13.0) + ad-hoc codesign
open /Applications/MyClipboard.app
```

On a non-macOS host (Linux CI) `./build.sh` skips compilation and reports diagnostics; re-run on a Mac to produce the real bundle.

## Permissions

Accessibility is required for auto-paste (`CGEvent` posting). Grant it at **System Settings → Privacy & Security → Accessibility → MyClipboard** (the app's banner has a direct link). Clipboard paste still copies to `Cmd+V` manually if not granted.

## Project layout

```
MyClipboard/
  Sources/
    App.swift              # @main, NSStatusItem, NSPopover, hotkey + floating panel orchestration
    ClipboardStore.swift   # NSPasteboard polling, dedup, persistence (history.json + images/), paste + Cmd+V
    ClipboardItem.swift    # Codable model + relative time
    HotKeyManager.swift    # Carbon RegisterEventHotKey (Shift+Cmd+C)
    FloatingPanel.swift    # NSPanel .nonactivatingPanel
    SpotlightView.swift    # Spotlight panel UI (search, keyboard nav, banner)
    MenuBarView.swift      # Popover UI (list, pin/delete, footer)
  Info.plist               # CFBundleIdentifier com.doudou.MyClipboard, LSUIElement=true
  build.sh                 # swiftc → .app bundle → codesign
```

## Requirements

- macOS 13.0+, Apple Silicon (arm64). Intel builds: change `-target` in `build.sh`.
- Xcode Command Line Tools (`xcode-select --install`).
