<p align="center"><img src="site/assets/icon.png" width="112" height="112" alt="ScreenTap icon"></p>
<h1 align="center">ScreenTap</h1>
<p align="center">See your windows. Keep your flow.</p>
<p align="center">Native macOS · Swift + AppKit · MIT License</p>
<p align="center"><a href="README.md">한국어</a> · <b>English</b></p>
<p align="center"><a href="https://buymeacoffee.com/parkes"><img src="https://img.shields.io/badge/Buy%20Me%20a%20Coffee-FFDD00?style=flat&logo=buymeacoffee&logoColor=black" alt="Buy Me a Coffee"></a></p>

![ScreenTap window switcher](site/assets/switcher-demo.png)

> Rendered with the app's own renderer. The window contents are a public demo and contain no personal screens or messages.

ScreenTap is a macOS window switcher with per-window previews and most-recently-used ordering. It runs on Apple frameworks only, with no external runtime packages. It focuses on small thumbnails and fast switching rather than search or full-size previews.

[Download](https://github.com/peses0326/sreen-tap_for_mac/releases/latest) · [Landing page source](site/index.html) · [License](LICENSE) · [Notice](NOTICE.md)

## Install and run

1. Download `ScreenTap-macOS-arm64.zip` from Releases and unzip it.
2. Move `ScreenTap.app` to Applications and open it. The ScreenTap icon appears in the menu bar.
3. Allow ScreenTap in System Settings → Privacy & Security → **Accessibility**.
4. Allow it in **Screen & System Audio Recording** too. No audio is captured.
5. The setup window updates its status automatically. If it still says *Awaiting permission* after you allowed it, use **Restart app**: macOS may need a new process to apply the change.
6. If another switcher uses ⌥Tab, quit it or change ScreenTap's shortcut in the menu → Settings.

Requires Apple Silicon and macOS 14 or later (tested on macOS 26.6). Releases are signed with a fixed self-signed certificate (`ScreenTap Self-Signed`), so Accessibility and Screen Recording stay allowed across updates. The app is not notarized: if macOS warns about an unidentified developer on first launch, right-click the app in Finder and choose **Open**. Coming from an older ad-hoc signed build, remove the old ScreenTap entries with `−` in System Settings once and allow the new app again.

The app's language follows the system by default. Choose **Language → English / 한국어** in the menu to switch.

## Controls

| Input | Action |
|---|---|
| ⌥Tab (configurable) | Open the switcher. One press keeps it open with the previous window selected |
| Arrows / Tab / ⇧Tab | Move the selection; pages turn automatically |
| Return / Space / click a window | Switch to the selected window |
| 1–9, 0 | Jump to the n-th window on the current page (0 = tenth) |
| Esc / shortcut again / click outside or on a margin / right-click | Close without switching |
| ⌘W | Close the selected window (the switcher stays open so you can close several) |
| ⌘Q | Quit the selected window's app (switcher stays open; Finder excluded) |
| ⌘M | Minimize the selected window |
| `✕ Quit` (top right) | Quit ScreenTap entirely (a kill switch if input ever gets stuck) |
| Menu → Settings → Switcher shortcut | Change the shortcut (must include ⌃, ⌥ or ⌘; add ⇧ to go backwards) or restore the default. Choosing ⌘Tab replaces the macOS app switcher while ScreenTap runs and restores it when ScreenTap quits |
| Menu → Open window switcher | Open the switcher from the menu |
| Menu → Language | System / Korean / English |
| Menu → Check for Updates | Look for a new release on GitHub |
| Menu → ☕ Support ScreenTap | Open Buy Me a Coffee |

The selected window's preview is drawn 1.5× larger. Clicking a margin inside the switcher or anywhere outside cancels, and that click is not passed to the app behind it. Releasing ⌥ does not close the switcher, so you can take your time.

Each window of the same app is listed separately. Recency comes from focus events observed since ScreenTap launched; windows not yet observed keep their current on-screen stacking order. Hidden, minimized and other-Space windows reported by Accessibility are included. Windows without an image are shown with their app icon.

## Updates

ScreenTap checks GitHub Releases once after launch and then every 12 hours. The request goes to `api.github.com` and carries only the app version. Turn off **Check for Updates Automatically** in the menu to stop it.

- When a newer version exists, a **red dot** appears on the menu bar icon.
- Click the icon to see the new version and an **Update now…** button.
- Updating downloads the ZIP, verifies the `SHA256SUMS` checksum, code signature and bundle identifier, replaces the app at the same location and relaunches it. If the copy fails, the previous app is put back.
- **You may need to set up permissions again after updating.** To keep them, ScreenTap only installs builds signed with the same certificate, installs them at the same path and never adds a quarantine flag. If a new build is signed differently, you are warned before installing. If permissions still show *Awaiting permission*, remove ScreenTap with `−` in System Settings and allow it again.

## Memory design

- Only the current page of windows (up to 12) is captured, one at a time, while the switcher is open.
- Captures are requested at up to 480×300 pixels and downscaled if macOS returns a larger image.
- The image cache is capped at **12 MiB**. Closing the switcher releases the grid, icons and panel, and keeps thumbnails within the cap so the next open is instant. Reopening draws cached images first and refreshes them in the background; closed windows' thumbnails are dropped.
- Only one OS capture request is in flight, even with rapid paging or reopening.
- No periodic capture or idle timers: ScreenTap listens to Accessibility and app-activation events.
- The cache is also cleared on OS memory-pressure warnings.

The cache cap is not a limit for the whole app: AppKit, ScreenCaptureKit, WindowServer and GPU allocations are separate.

## Build and check

Requires Command Line Tools or Xcode with the macOS 26 SDK. The package's minimum deployment target is macOS 14.

```sh
./scripts/test.sh
./scripts/build.sh
open dist/ScreenTap.app
```

`CoreChecks` is a standalone executable so checks run without a full Xcode install. It also verifies the pixel output of the renderer shared by the app and the marketing images, and macOS decoding of the ICNS icon.

```sh
# Regenerate the icon and public demo image
./scripts/build-assets.sh

# Build the ZIP and SHA256 checksums
./scripts/package.sh

# Optional: also build a DMG where disk images can be created
./scripts/package.sh --dmg
```

Local builds are ad-hoc signed by default, so macOS asks for permissions again after each rebuild. Set `SIGN_IDENTITY` to a stable signing certificate to avoid that.

## GitHub workflows

- `check.yml`: core checks, app build, static landing-page check.
- `pages.yml`: deploys `site/` to GitHub Pages.
- `release.yml`: run manually to test, sign with the stable certificate, package and create a GitHub Release.

## Scope

An independent implementation written with Apple frameworks; it contains no third-party code or images. Design notes are in [docs/architecture.md](docs/architecture.md).

Activating windows on other Spaces, in full screen or minimized may need more testing depending on the app and macOS version. Per-app exclusion rules, tab grouping and launch at login are not included.

To match Accessibility windows with capture windows, ScreenTap optionally uses the private `_AXUIElementGetWindow` function, isolated in `WindowService.swift`; it falls back to `AXWindowNumber` and skips the window if both fail. Choosing ⌘Tab as the shortcut uses the private `CGSSetSymbolicHotKeyEnabled` call to turn the system app switcher off while ScreenTap runs. ScreenTap is not built for the Mac App Store.

## Support

If ScreenTap helps you, you can buy me a coffee. It is also in the app menu under **☕ Support ScreenTap**.

[☕ Buy Me a Coffee](https://buymeacoffee.com/parkes)

## Copyright and license

Copyright © 2026 **peses0326**. [MIT License](LICENSE).

Open-sourcing does not transfer copyright; it grants others the right to use, modify and distribute the code under the license terms. See [NOTICE.md](NOTICE.md).
