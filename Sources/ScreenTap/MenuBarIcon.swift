// SPDX-License-Identifier: MIT
// Copyright (c) 2026 peses0326
import AppKit

/// Menu bar icon styles the user can pick in the setup window.
/// `.app` (a small copy of the application icon) is the default.
enum MenuBarIcon: String, CaseIterable {
    case app, outline, stack, windows, layers

    private static let defaultsKey = "menuBarIcon"
    static var current: MenuBarIcon {
        get { UserDefaults.standard.string(forKey: defaultsKey).flatMap(MenuBarIcon.init(rawValue:)) ?? .app }
        set { UserDefaults.standard.set(newValue.rawValue, forKey: defaultsKey) }
    }

    var title: String {
        switch self {
        case .app: return L.text("앱 아이콘", "App icon")
        case .outline: return L.text("선 아이콘", "Outline")
        case .stack: return L.text("겹친 창", "Stacked windows")
        case .windows: return L.text("창", "Window")
        case .layers: return L.text("레이어", "Layers")
        }
    }

    /// `badged` adds a red dot in the top-right corner (an update is available).
    func image(badged: Bool = false) -> NSImage {
        let base = plainImage()
        guard badged else { return base }
        let badgedImage = NSImage(size: base.size, flipped: false) { rect in
            base.draw(in: rect)
            if base.isTemplate {
                // A coloured dot makes the whole image non-template, so tint the glyph
                // by hand with the menu bar's current label colour.
                NSColor.labelColor.set(); rect.fill(using: .sourceAtop)
            }
            let diameter = (min(rect.width, rect.height) * 0.42).rounded()
            let dot = NSRect(x: rect.maxX - diameter, y: rect.maxY - diameter, width: diameter, height: diameter)
            NSGraphicsContext.current?.compositingOperation = .clear
            NSBezierPath(ovalIn: dot.insetBy(dx: -1.2, dy: -1.2)).fill()
            NSGraphicsContext.current?.compositingOperation = .sourceOver
            NSColor.systemRed.setFill(); NSBezierPath(ovalIn: dot).fill()
            return true
        }
        badgedImage.accessibilityDescription = L.text("ScreenTap · 업데이트 있음", "ScreenTap · update available")
        return badgedImage
    }

    private func plainImage() -> NSImage {
        let image: NSImage
        switch self {
        case .app: image = Self.appIcon()
        case .outline: image = Self.outline()
        case .stack: image = Self.symbol("rectangle.on.rectangle")
        case .windows: image = Self.symbol("macwindow.on.rectangle")
        case .layers: image = Self.symbol("square.stack.3d.up")
        }
        image.accessibilityDescription = "ScreenTap"
        return image
    }

    /// Full-colour application icon redrawn at menu bar size from the large icon artwork.
    private static func appIcon() -> NSImage {
        let source = NSApp.applicationIconImage ?? NSImage()
        return NSImage(size: NSSize(width: 18, height: 18), flipped: false) { rect in
            source.draw(in: rect, from: .zero, operation: .sourceOver, fraction: 1)
            return true
        }
    }

    private static func symbol(_ name: String) -> NSImage {
        let image = NSImage(systemSymbolName: name, accessibilityDescription: "ScreenTap") ?? outline()
        image.isTemplate = true
        return image
    }

    private static func outline() -> NSImage {
        let image = NSImage(size: NSSize(width: 20, height: 18))
        image.lockFocus()
        NSColor.black.setStroke()
        let back = NSBezierPath(roundedRect: NSRect(x: 1, y: 6, width: 13, height: 10), xRadius: 2, yRadius: 2)
        back.lineWidth = 1.2; back.stroke()
        let front = NSBezierPath(roundedRect: NSRect(x: 5, y: 2, width: 14, height: 11), xRadius: 2, yRadius: 2)
        NSColor.white.setFill(); front.fill(); front.lineWidth = 1.2; front.stroke()
        let arrow = NSBezierPath(); arrow.lineWidth = 1.4; arrow.lineCapStyle = .round; arrow.lineJoinStyle = .round
        arrow.move(to: NSPoint(x: 8, y: 7.5)); arrow.line(to: NSPoint(x: 15.5, y: 7.5))
        arrow.move(to: NSPoint(x: 12.5, y: 10)); arrow.line(to: NSPoint(x: 15.5, y: 7.5)); arrow.line(to: NSPoint(x: 12.5, y: 5))
        arrow.stroke(); image.unlockFocus(); image.isTemplate = true
        return image
    }
}
