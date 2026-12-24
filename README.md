# DS4Mac

Mac app that turns a **PS4 controller** (DualShock 4) into a keyboard and mouse,
for games that don't support it. It was first called DS4KeyMapper. Sibling of
[Mi4Mac](https://github.com/hifebriansyah/mi4mac), which does the same for a
Xiaomi remote.

## Features

- Works over Bluetooth or USB. The window and menu bar show the battery level.
- Every button, stick direction and trigger can be a keyboard key, a mouse
  button or scrolling. Click a key box, then press the key you want.
- The right stick can press keys or move the mouse, with its own sensitivity and
  an option to invert the Y axis. The stick deadzone is adjustable.
- Profiles, with presets for Digimon World: Next Order, Digimon Story Cyber
  Sleuth, Senran Kagura Burst Re:Newal, Mitsurugi Kamui Hikae and
  [fplay](https://github.com/hifebriansyah/fplay) (PS1 and PSP in the browser).
- "Only in Game / Wine" sends keys only while one of those games, Wine, CrossOver,
  Whisky, GameHub or Steam is in front. Turn it off for fplay, which runs in a
  browser.
- Keys pause while the DS4Mac window is in front. Closing the window keeps the
  mapping running. Pause it or quit from the menu bar.

## Build

Needs the Xcode Command Line Tools.

```bash
./build.sh            # build DS4Mac.app here
./build.sh --install  # also replace /Applications/DS4Mac.app and open it
```

The app needs Accessibility (System Settings → Privacy & Security) to send keys.
If it was allowed before but no longer works after an install, remove it from
that list and add it again.

Settings are in `~/Library/Application Support/DS4KeyMapper/config.json`. That
folder, the program inside the app and the bundle ID keep the old name, so
existing settings still work.

## Files

- `main.swift`: window and menu bar
- `ContentView.swift`: the remapping window
- `DS4Engine.swift`: reads the controller and battery, sends keys and mouse events
- `Models.swift`: buttons, profiles and game presets
