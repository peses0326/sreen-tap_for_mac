// SPDX-License-Identifier: MIT
// Copyright (c) 2026 peses0326
import AppKit
import ScreenTapCore

extension Shortcut {
    private static let defaultsKey = "switcherShortcut"
    /// The user's saved shortcut, or ⌥Tab.
    static var saved: Shortcut {
        get { Shortcut(storedValue: UserDefaults.standard.object(forKey: defaultsKey)) ?? .standard }
        set {
            if newValue == .standard { UserDefaults.standard.removeObject(forKey: defaultsKey) }
            else { UserDefaults.standard.set(newValue.storedValue, forKey: defaultsKey) }
        }
    }
}

/// Private SkyLight call that turns a system symbolic hot key on or off for this login
/// session (the same switch other window switchers use to take over ⌘Tab).
@_silgen_name("CGSSetSymbolicHotKeyEnabled")
private func CGSSetSymbolicHotKeyEnabled(_ hotKey: Int32, _ enabled: Bool) -> Int32

/// The macOS ⌘Tab / ⌘⇧Tab app switcher.
enum SystemAppSwitcher {
    private static let hotKeys: [Int32] = [1, 2]
    private(set) static var suppressed = false
    static func setSuppressed(_ value: Bool) {
        guard value != suppressed else { return }
        suppressed = value
        for key in hotKeys { _ = CGSSetSymbolicHotKeyEnabled(key, !value) }
    }
    /// Always hand ⌘Tab back, even if this process never turned it off (e.g. after a crash).
    static func restore() {
        suppressed = false
        for key in hotKeys { _ = CGSSetSymbolicHotKeyEnabled(key, true) }
    }
}

extension Shortcut.Modifiers {
    init(_ flags: CGEventFlags) {
        var value: Shortcut.Modifiers = []
        if flags.contains(.maskControl) { value.insert(.control) }
        if flags.contains(.maskAlternate) { value.insert(.option) }
        if flags.contains(.maskShift) { value.insert(.shift) }
        if flags.contains(.maskCommand) { value.insert(.command) }
        self = value
    }
    init(_ flags: NSEvent.ModifierFlags) {
        var value: Shortcut.Modifiers = []
        if flags.contains(.control) { value.insert(.control) }
        if flags.contains(.option) { value.insert(.option) }
        if flags.contains(.shift) { value.insert(.shift) }
        if flags.contains(.command) { value.insert(.command) }
        self = value
    }
}
