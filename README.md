# Keyboard Lock

A small macOS menu-bar app that blocks the keyboard (and, optionally, the trackpad)
for 1, 3 or 5 minutes so the laptop can be cleaned.

- Window with 1 / 3 / 5 minute buttons and a big countdown while locked.
- Global shortcut (default ⌃⌥⌘L, set your own in the window) locks for 3 minutes from any app.
- Unlock early: "Unlock now" button, or hold Esc for 2 seconds. The timer always ends it.
- Optional "Also lock the trackpad" tickbox.
- Starts at login (toggle in the menu-bar menu).

## Build

```sh
./build.sh
```

Compiles `main.swift`, installs `/Applications/Keyboard Lock.app`, saves window pictures to
`snapshots/` and starts the app in the menu bar. Needs the Xcode Command Line Tools.

On first use macOS asks for Accessibility permission (System Settings > Privacy & Security >
Accessibility). The app is signed ad hoc, so a rebuild may make macOS ask again.
