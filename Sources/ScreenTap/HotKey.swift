// SPDX-License-Identifier: MIT
// Copyright (c) 2026 peses0326
import AppKit

/// Global event tap for ⌥Tab and switcher input.
///
/// The tap runs on its own thread so a busy or stalled main thread (thumbnail
/// drawing, AX callbacks, permission dialogs) can never hold up keyboard and mouse
/// input for every other application. `handle` is therefore called on the tap
/// thread: it must decide quickly and must not wait on the main thread.
final class HotKey {
    private var tap: CFMachPort?
    private var source: CFRunLoopSource?
    private var thread: Thread?
    private var runLoop: CFRunLoop?
    /// Called on the tap thread. Return true to swallow the event.
    var handle: ((CGEventType, CGEvent) -> Bool)?
    /// Called on the main thread after macOS disabled the tap.
    var disabled: (() -> Void)?

    var isEnabled: Bool { tap.map { CGEvent.tapIsEnabled(tap: $0) } ?? false }

    func stop() {
        if let tap { CGEvent.tapEnable(tap: tap, enable: false); CFMachPortInvalidate(tap) }
        if let runLoop, let source { CFRunLoopRemoveSource(runLoop, source, .commonModes) }
        if let runLoop { CFRunLoopStop(runLoop) }
        source = nil; tap = nil; runLoop = nil; thread = nil
    }

    func start() -> Bool {
        if isEnabled { return true }
        stop()
        let mask = (1 << CGEventType.keyDown.rawValue) | (1 << CGEventType.keyUp.rawValue) | (1 << CGEventType.flagsChanged.rawValue) | (1 << CGEventType.leftMouseDown.rawValue) | (1 << CGEventType.leftMouseUp.rawValue) | (1 << CGEventType.rightMouseDown.rawValue) | (1 << CGEventType.rightMouseUp.rawValue)
        let callback: CGEventTapCallBack = { _, type, event, context in
            guard let context else { return Unmanaged.passUnretained(event) }
            let hotkey = Unmanaged<HotKey>.fromOpaque(context).takeUnretainedValue()
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                if let tap = hotkey.tap { CGEvent.tapEnable(tap: tap, enable: true) }
                DispatchQueue.main.async { hotkey.disabled?() }
                return Unmanaged.passUnretained(event)
            }
            return hotkey.handle?(type, event) == true ? nil : Unmanaged.passUnretained(event)
        }
        guard let tap = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
            eventsOfInterest: CGEventMask(mask), callback: callback, userInfo: Unmanaged.passUnretained(self).toOpaque()) else { return false }
        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)!
        self.tap = tap; self.source = source
        let ready = DispatchSemaphore(value: 0)
        var loop: CFRunLoop?
        let thread = Thread {
            loop = CFRunLoopGetCurrent()
            CFRunLoopAddSource(loop, source, .commonModes)
            CGEvent.tapEnable(tap: tap, enable: true)
            ready.signal()
            CFRunLoopRun()
        }
        thread.name = "ScreenTap event tap"
        thread.qualityOfService = .userInteractive
        thread.start()
        ready.wait()
        self.thread = thread; self.runLoop = loop
        return true
    }
}
