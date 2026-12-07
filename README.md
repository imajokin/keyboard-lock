# Keyboard Lock

A small, free macOS app that blocks your keyboard (and, if you like, your trackpad) for
1, 3 or 5 minutes, so you can wipe your laptop without typing into whatever is open.

![Keyboard Lock window](snapshots/idle.png)
![Keyboard Lock while locked](snapshots/locked.png)

- **Lock for 1, 3 or 5 minutes** from the window, or from the keyboard icon in the menu bar.
- **Keyboard shortcut** from any app: ⌃⌥⌘L (Control + Option + Command + L) locks for 3 minutes.
  Click the shortcut in the window to set your own.
- **Big countdown** while locked, with a soft sound when it locks and another when it unlocks.
- **Unlock early** with the "Unlock now" button, or by holding **Esc for 2 seconds**.
  The timer always unlocks it in the end.
- **Also lock the trackpad** (optional tickbox). The "Unlock now" button is hidden then,
  so holding Esc is the early way out.
- **Starts at login** so the shortcut always works. Switch it off in the menu-bar menu.

Works on macOS 13 (Ventura) or later, on both Apple-silicon (M1/M2/M3/M4…) and Intel Macs.

## Install (no developer tools needed)

1. **Download** [Keyboard-Lock.zip](https://github.com/imajokin/keyboard-lock/releases/latest/download/Keyboard-Lock.zip)
   (also on the [Releases page](https://github.com/imajokin/keyboard-lock/releases)).
2. **Unzip it** (double-click the zip; Safari may already have done this) and drag
   **Keyboard Lock** into your **Applications** folder.
3. **Open it the first time.** The app is free and not sold through Apple, so macOS warns
   that it "could not verify" it. To allow it:
   - **macOS 15 (Sequoia) or later:** double-click Keyboard Lock, click **Done** on the warning,
     then open **System Settings → Privacy & Security**, scroll down, click **Open Anyway**
     next to "Keyboard Lock", and confirm with your password.
   - **macOS 13–14:** right-click (or Control-click) Keyboard Lock in Applications, choose
     **Open**, then click **Open** again.
   - Or, in Terminal: `xattr -dr com.apple.quarantine "/Applications/Keyboard Lock.app"`,
     then double-click the app.
4. **Allow it to block keys.** Click **3 min** once. macOS asks you to allow Keyboard Lock
   under **System Settings → Privacy & Security → Accessibility**. Switch it on, come back
   and click **3 min** again. Every app that blocks the keyboard needs this permission.
5. **Try it:** click **1 min**, press a few keys (nothing happens), then hold **Esc** for
   2 seconds to unlock.

After that, a keyboard icon sits in your menu bar. Click it to open the window, or just
press your shortcut.

## Uninstall

1. Click the keyboard icon in the menu bar → untick **Start at login** → **Quit Keyboard Lock**.
2. Drag **Keyboard Lock** from Applications to the Trash.
3. Optional: remove it from **System Settings → Privacy & Security → Accessibility**
   (select it and click **−**).

## Good to know

- The power button and Touch ID can't be blocked by any app, so wipe around them gently.
- If the app ever crashes, macOS hands the keyboard straight back.
- After installing a newer version, macOS may ask for the Accessibility permission again.
  If the lock button stops working, switch Keyboard Lock off and on again in that list.

## Build it yourself

You need the Xcode Command Line Tools (`xcode-select --install`).

```sh
git clone https://github.com/imajokin/keyboard-lock.git
cd keyboard-lock
./build.sh     # builds, installs to /Applications, saves window pictures to snapshots/, starts it
./package.sh   # builds the download zip (Apple silicon + Intel) into dist/
```

Everything is in one file, `main.swift`: AppKit for the window and menu bar, a Carbon hotkey
for the shortcut, and a Core Graphics event tap that swallows key (and trackpad) events while
locked.
