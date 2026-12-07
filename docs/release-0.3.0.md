# ScreenTap 0.3.0

Your shortcut, a steadier switcher, and permissions that survive updates.

- **Change the shortcut.** Menu → Settings → *Switcher shortcut*: click the button
  and press a new combination. It must include ⌃, ⌥ or ⌘. Esc cancels, and
  *Default (⌥Tab)* restores the original. Adding ⇧ still opens with the previous
  window selected, unless your shortcut already uses ⇧.
- **Close and quit from the switcher.** ⌘W closes the selected window and keeps the
  switcher open for the next one. ⌘Q quits the selected window's app (Finder is
  excluded). ⌘M minimizes.
- **Faster picking.** The selected card is drawn 1.5× larger. Space switches like
  Return, and 1–9 / 0 jump straight to a numbered card.
- **Kill switch.** A small *✕ Quit* button sits in the switcher's top-right corner.
- **Input never gets stuck.** The keyboard tap runs on its own thread and stops
  swallowing input if ScreenTap stalls for 1.5 seconds. Hung screen-capture
  requests time out after 4 seconds.
- **Menu bar icon picker** in the settings window, and sharper small app icons.
- **Stable signature.** Releases are now signed with a fixed self-signed
  certificate, so Accessibility and Screen Recording stay allowed across future
  updates.

## Updating from 0.2.x

Because the signature changed, macOS asks for permissions one more time. Quit the
old ScreenTap, remove its entries from System Settings → Privacy & Security →
Accessibility and Screen & System Audio Recording with `−`, then open the new app
and allow both again. Later updates keep these permissions.

## Install

Download `ScreenTap-macOS-arm64.zip`, unzip it, and move `ScreenTap.app` to
Applications. The optional DMG contains the same app.

Requires Apple Silicon and macOS 14 or later. The app is not notarized; if macOS
warns about an unidentified developer, right-click the app in Finder and choose
Open. ScreenTap does not capture audio.
