// SPDX-License-Identifier: MIT
// Copyright (c) 2026 peses0326

/// The global shortcut that opens (and, pressed again, cancels) the switcher.
///
/// Shift is reserved for direction: when the shortcut does not include ⇧, holding
/// ⇧ with it opens the switcher with the previous window selected instead.
public struct Shortcut: Equatable {
    public struct Modifiers: OptionSet, Equatable {
        public let rawValue: Int
        public init(rawValue: Int) { self.rawValue = rawValue }
        public static let control = Modifiers(rawValue: 1 << 0)
        public static let option = Modifiers(rawValue: 1 << 1)
        public static let shift = Modifiers(rawValue: 1 << 2)
        public static let command = Modifiers(rawValue: 1 << 3)
        static let all: Modifiers = [.control, .option, .shift, .command]
    }

    public let keyCode: Int64
    public let modifiers: Modifiers
    public init(keyCode: Int64, modifiers: Modifiers) {
        self.keyCode = keyCode; self.modifiers = modifiers.intersection(.all)
    }

    /// ⌥Tab.
    public static let standard = Shortcut(keyCode: 48, modifiers: .option)

    public enum Problem: Equatable {
        /// Needs ⌃, ⌥ or ⌘: a bare key or ⇧+key would block ordinary typing.
        case needsModifier
        /// Esc and the switcher's own ⌘W / ⌘Q / ⌘M must keep their meaning.
        case reserved
    }

    public var problem: Problem? {
        if modifiers.intersection([.control, .option, .command]).isEmpty { return .needsModifier }
        if keyCode == 53 || Self.modifierKeyCodes.contains(keyCode) { return .reserved }
        if modifiers.subtracting(.shift) == .command && [12, 13, 46].contains(keyCode) { return .reserved }
        return nil
    }

    /// ⌘Tab (or ⌘⇧Tab) belongs to the macOS app switcher, which sees it before any
    /// event tap; ScreenTap has to turn that system shortcut off to receive it.
    public var replacesSystemAppSwitcher: Bool {
        keyCode == 48 && modifiers.subtracting(.shift) == .command
    }

    /// Whether a key-down with these modifiers triggers the shortcut, and in which direction.
    public func match(keyCode: Int64, modifiers pressed: Modifiers) -> (matches: Bool, backward: Bool) {
        let pressed = pressed.intersection(.all)
        guard keyCode == self.keyCode else { return (false, false) }
        if modifiers.contains(.shift) { return (pressed == modifiers, false) }
        return (pressed.subtracting(.shift) == modifiers, pressed.contains(.shift))
    }

    /// e.g. "⌃⌥Space", in Apple's standard modifier order.
    public var displayName: String {
        var text = ""
        if modifiers.contains(.control) { text += "⌃" }
        if modifiers.contains(.option) { text += "⌥" }
        if modifiers.contains(.shift) { text += "⇧" }
        if modifiers.contains(.command) { text += "⌘" }
        return text + Self.keyName(keyCode)
    }

    // MARK: Persistence

    public var storedValue: [String: Int] { ["keyCode": Int(keyCode), "modifiers": modifiers.rawValue] }
    public init?(storedValue: Any?) {
        guard let values = storedValue as? [String: Int], let key = values["keyCode"], let mods = values["modifiers"] else { return nil }
        let shortcut = Shortcut(keyCode: Int64(key), modifiers: Modifiers(rawValue: mods))
        guard shortcut.problem == nil else { return nil }
        self = shortcut
    }

    // MARK: Key names

    static let modifierKeyCodes: Set<Int64> = [54, 55, 56, 57, 58, 59, 60, 61, 62, 63]

    /// Names by physical key (ANSI layout), so the label does not change with the input source.
    public static func keyName(_ keyCode: Int64) -> String {
        if let name = names[keyCode] { return name }
        return "Key \(keyCode)"
    }
    private static let names: [Int64: String] = [
        0: "A", 1: "S", 2: "D", 3: "F", 4: "H", 5: "G", 6: "Z", 7: "X", 8: "C", 9: "V", 10: "§", 11: "B",
        12: "Q", 13: "W", 14: "E", 15: "R", 16: "Y", 17: "T", 18: "1", 19: "2", 20: "3", 21: "4", 22: "6",
        23: "5", 24: "=", 25: "9", 26: "7", 27: "-", 28: "8", 29: "0", 30: "]", 31: "O", 32: "U", 33: "[",
        34: "I", 35: "P", 36: "Return", 37: "L", 38: "J", 39: "'", 40: "K", 41: ";", 42: "\\", 43: ",",
        44: "/", 45: "N", 46: "M", 47: ".", 48: "Tab", 49: "Space", 50: "`", 51: "Delete", 53: "Esc",
        65: "Keypad .", 67: "Keypad *", 69: "Keypad +", 71: "Clear", 75: "Keypad /", 76: "Enter", 78: "Keypad -",
        81: "Keypad =", 82: "Keypad 0", 83: "Keypad 1", 84: "Keypad 2", 85: "Keypad 3", 86: "Keypad 4",
        87: "Keypad 5", 88: "Keypad 6", 89: "Keypad 7", 91: "Keypad 8", 92: "Keypad 9",
        122: "F1", 120: "F2", 99: "F3", 118: "F4", 96: "F5", 97: "F6", 98: "F7", 100: "F8", 101: "F9",
        109: "F10", 103: "F11", 111: "F12", 105: "F13", 107: "F14", 113: "F15", 106: "F16", 64: "F17",
        79: "F18", 80: "F19", 90: "F20", 114: "Help", 115: "Home", 116: "Page Up", 117: "⌦", 119: "End",
        121: "Page Down", 123: "←", 124: "→", 125: "↓", 126: "↑",
    ]
}
