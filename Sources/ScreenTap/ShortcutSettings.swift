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
