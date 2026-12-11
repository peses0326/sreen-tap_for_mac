# ScreenTap 0.4.0

In-app updates and an English README.

- **Update notifications.** ScreenTap checks GitHub Releases once after launch and
  every 12 hours. When a new version is out, a red dot appears on the menu bar icon.
  Click the icon to see the new version and **Update now…**.
- **One-click update.** ScreenTap downloads the release, verifies its SHA-256
  checksum, code signature and bundle identifier, replaces itself at the same
  location and relaunches. If copying fails, the previous app is restored.
- **Permissions are kept when possible.** Updates are installed only when they are
  signed with the same certificate, at the same path and without a quarantine flag,
  so macOS keeps Accessibility and Screen Recording. If a build is signed
  differently you are warned first. You may still need to allow permissions again
  in rare cases.
- **Check for Updates…** and **Check for Updates Automatically** in the menu. The
  check sends only the app version to `api.github.com`.
- **English README** (`README.en.md`). The app itself already follows the system
  language and can be switched under Language in the menu.

- **Support ScreenTap.** A ☕ menu item and the About panel link to
  [Buy Me a Coffee](https://buymeacoffee.com/parkes).

## Install

This is the first version with the updater, so install it manually once: quit the
running ScreenTap, download `ScreenTap-macOS-arm64.zip`, unzip it and move
`ScreenTap.app` to Applications. Updating from 0.3.x keeps your permissions. Later
versions can be installed from the menu bar.

Requires Apple Silicon and macOS 14 or later. ScreenTap does not capture audio.
