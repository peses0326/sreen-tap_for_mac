# ScreenTap 0.3.1

- **⌘Tab can be the switcher shortcut.** Previously macOS's own app switcher took
  ⌘Tab before ScreenTap could record it. Now, while you record a shortcut and while
  ⌘Tab is your ScreenTap shortcut, ScreenTap turns the system ⌘Tab / ⌘⇧Tab app
  switcher off. Quitting ScreenTap, switching back to another shortcut, or losing
  Accessibility permission turns it back on.
- If ScreenTap ever quits unexpectedly with ⌘Tab selected, open it again (it hands
  ⌘Tab back on launch) or log out and back in.

## Install

Quit the running ScreenTap, download `ScreenTap-macOS-arm64.zip`, unzip it, and move
`ScreenTap.app` to Applications. Updating from 0.3.0 keeps your permissions.
Requires Apple Silicon and macOS 14 or later. ScreenTap does not capture audio.
