// SPDX-License-Identifier: MIT
// Copyright (c) 2026 peses0326
import AppKit
import ApplicationServices
import ScreenTapCore
import Darwin

final class AppController: NSObject, NSApplicationDelegate {
    private let windows = WindowService()
    private let thumbnails = ThumbnailService()
    private let hotkey = HotKey()
    private let updater = Updater()
    private var item: NSStatusItem!
    private var panel: NSPanel?
    private var view: SwitcherView?
    private var records: [WindowRecord] = []
    private var selection = Selection()
    private var session: UInt64 = 0
    private var visible = false { didSet { tapState.setOpen(visible) } }
    private var loading = false
    private var pendingSteps = 0
    private var released = false
    private var page = -1
    private var pageSize = 12
    private var columns = 4
    private var permissions: PermissionsController?
    private var lastAccessibility: Bool?
    private var lastScreenRecording: Bool?
    private var appVersion: String { Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev" }
    private let tapState = TapState()
    // Only touched on the event-tap thread.
    private var consumedKeys: Set<Int64> = []
    private var consumedMouseUps: Set<CGEventType> = []
    private var workspaceTokens: [NSObjectProtocol] = []

    func applicationDidFinishLaunching(_ notification: Notification) {
        if let flag = CommandLine.arguments.firstIndex(of: "--verify-latest-release") {
            let next = CommandLine.arguments.index(after: flag)
            let reference = next < CommandLine.arguments.count ? URL(fileURLWithPath: CommandLine.arguments[next]) : Bundle.main.bundleURL
            updater.verifyLatestRelease(reference: reference) { line in
                print(line); fflush(stdout)
                DispatchQueue.main.async { NSApp.terminate(nil) }
            }
            return
        }
        if CommandLine.arguments.contains("--render-preview") {
            renderPreview()
            NSApp.terminate(nil)
            return
        }
        NSApp.setActivationPolicy(.accessory)
        item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        updateStatusIcon()
        rebuildMenu()
        updater.changed = { [weak self] in self?.rebuildMenu(); self?.updateStatusIcon() }
        updater.start()
        tapState.shortcut = Shortcut.saved
        SystemAppSwitcher.restore()
        hotkey.handle = { [weak self] type, event in self?.filter(type, event) ?? false }
        hotkey.disabled = { [weak self] in self?.dismiss() }
        thumbnails.onPressure = { [weak self] in
            self?.view?.status = L.text("메모리 압력으로 미리보기를 비웠습니다", "Previews cleared to relieve memory pressure")
            self?.view?.needsDisplay = true
        }
        let center = NSWorkspace.shared.notificationCenter
        for name in [NSWorkspace.willSleepNotification, NSWorkspace.sessionDidResignActiveNotification] {
            workspaceTokens.append(center.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in self?.dismiss() })
        }
        workspaceTokens.append(center.addObserver(forName: NSWorkspace.didDeactivateApplicationNotification, object: nil, queue: .main) { [weak self] notification in
            guard let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app.bundleIdentifier == "com.apple.systempreferences" else { return }
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) {
                guard let self else { return }
                if let permissions = self.permissions, permissions.window?.isVisible == true { permissions.refresh() }
                else { _ = self.refreshPermissions() }
            }
        })
        workspaceTokens.append(NotificationCenter.default.addObserver(forName: NSApplication.didBecomeActiveNotification, object: nil, queue: .main) { [weak self] _ in
            guard let self else { return }
            if let permissions = self.permissions, permissions.window?.isVisible == true { permissions.refresh() }
            else { _ = self.refreshPermissions() }
        })
        if !refreshPermissions().isReady { showPermissions() }
        if CommandLine.arguments.contains("--preview") { showPreview() }
    }

    private func rebuildMenu() {
        let menu = NSMenu()
        @discardableResult func add(_ title: String, _ selector: Selector) -> NSMenuItem {
            let entry = NSMenuItem(title: title, action: selector, keyEquivalent: ""); entry.target = self; menu.addItem(entry)
            return entry
        }
        if let release = updater.available {
            let headline = add(L.text("새 버전 \(release.version) 사용 가능", "ScreenTap \(release.version) is available"), #selector(installUpdate))
            headline.image = Self.redDot
            headline.attributedTitle = NSAttributedString(string: headline.title, attributes: [.font: NSFont.boldSystemFont(ofSize: 13)])
            let button = add(updater.installing ? L.text("업데이트 중…", "Updating…") : L.text("업데이트하기…", "Update now…"), #selector(installUpdate))
            button.isEnabled = !updater.installing
            let note = NSMenuItem(title: "", action: nil, keyEquivalent: ""); note.isEnabled = false
            note.attributedTitle = NSAttributedString(string: L.text("업데이트 시 다시 권한 설정이 필요할 수 있습니다.", "You may need to allow permissions again after updating."),
                                                      attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
            menu.addItem(note)
            add(L.text("릴리스 노트 보기", "View release notes"), #selector(openReleaseNotes))
            menu.addItem(.separator())
        }
        add(L.text("창 전환기 열기", "Open window switcher"), #selector(openFromMenu))
        add(L.text("설정 · 권한 / 단축키 / 메뉴 아이콘", "Settings · Permissions / Shortcut / Menu icon"), #selector(reconnect))
        add(L.text("메모리 진단 복사", "Copy memory diagnostics"), #selector(copyDiagnostics))
        add(L.text("ScreenTap 정보", "About ScreenTap"), #selector(showAbout))
        add(L.text("업데이트 확인…", "Check for Updates…"), #selector(checkForUpdates))
        add(L.text("자동으로 업데이트 확인", "Check for Updates Automatically"), #selector(toggleAutomaticUpdates)).state = Updater.automatic ? .on : .off
        menu.addItem(.separator())
        let language = NSMenuItem(title: L.text("언어", "Language"), action: nil, keyEquivalent: "")
        let languages = NSMenu()
        for (code, name) in [("auto", L.text("시스템 / System", "System / 시스템")), ("ko", "한국어"), ("en", "English")] {
            let entry = NSMenuItem(title: name, action: #selector(setLanguage(_:)), keyEquivalent: "")
            entry.target = self; entry.representedObject = code; entry.state = L.language == code ? .on : .off
            languages.addItem(entry)
        }
        language.submenu = languages; menu.addItem(language)
        menu.addItem(.separator())
        add(L.text("☕ 후원하기", "☕ Support ScreenTap"), #selector(openSupport)).toolTip = Self.supportURL.absoluteString
        menu.addItem(.separator())
        add(L.text("ScreenTap 종료", "Quit ScreenTap"), #selector(quit))
        item.menu = menu
    }

    @objc private func setLanguage(_ sender: NSMenuItem) {
        UserDefaults.standard.set(sender.representedObject as? String, forKey: "language")
        dismiss(); rebuildMenu()
        if permissions?.window?.isVisible == true { permissions?.close(); permissions = nil; showPermissions() }
    }
    private static let redDot: NSImage = {
        let image = NSImage(size: NSSize(width: 10, height: 10), flipped: false) { rect in
            NSColor.systemRed.setFill(); NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill(); return true
        }
        return image
    }()
    private func updateStatusIcon() {
        item.button?.image = MenuBarIcon.current.image(badged: updater.available != nil)
    }
    @objc private func installUpdate() {
        updater.install { [weak self] in
            guard let self else { return }
            self.dismiss(); self.hotkey.stop(); SystemAppSwitcher.restore()
        }
    }
    @objc private func openReleaseNotes() {
        NSWorkspace.shared.open(updater.available.flatMap { URL(string: $0.pageURL) } ?? Updater.releasesPage)
    }
    @objc private func checkForUpdates() { updater.check(userInitiated: true) }
    @objc private func toggleAutomaticUpdates() {
        Updater.automatic.toggle(); updater.start(); rebuildMenu()
    }
    static let supportURL = URL(string: "https://buymeacoffee.com/parkes")!
    @objc private func openSupport() { NSWorkspace.shared.open(Self.supportURL) }
    @objc private func showAbout() {
        NSApp.activate(ignoringOtherApps: true)
        let credits = NSMutableAttributedString(string: L.text("창을 보고, 선택하고, 하던 일을 이어가세요.\n\n", "See your windows. Keep your flow.\n\n"))
        credits.append(NSAttributedString(string: L.text("☕ 커피 한 잔으로 후원하기", "☕ Buy me a coffee"), attributes: [.link: Self.supportURL]))
        let centered = NSMutableParagraphStyle(); centered.alignment = .center
        credits.addAttributes([.paragraphStyle: centered, .font: NSFont.systemFont(ofSize: 11)], range: NSRange(location: 0, length: credits.length))
        NSApp.orderFrontStandardAboutPanel(options: [
            .applicationName: "ScreenTap", .applicationVersion: appVersion, .credits: credits])
    }
    func applicationWillTerminate(_ notification: Notification) { SystemAppSwitcher.restore() }
    @objc private func quit() { dismiss(); hotkey.stop(); SystemAppSwitcher.restore(); NSApp.terminate(nil) }
    @objc private func reconnect() {
        hotkey.stop(); windows.stop(); lastAccessibility = nil
        updateSystemAppSwitcher()
        showPermissions()
    }
    @objc private func openFromMenu() {
        guard AXIsProcessTrusted() else { showPermissions(); return }
        summon(step: 0)
    }

    /// Runs on the event-tap thread: decides synchronously whether to swallow the
    /// event and hands the actual work to the main thread. When the switcher is
    /// closed, everything except the switcher shortcut passes straight through.
    private func filter(_ type: CGEventType, _ event: CGEvent) -> Bool {
        // While the settings window records a new shortcut, every key must reach it.
        if tapState.paused, type == .keyDown || type == .keyUp { consumedKeys.removeAll(); return false }
        switch type {
        case .leftMouseUp, .rightMouseUp:
            return consumedMouseUps.remove(type) != nil
        case .leftMouseDown, .rightMouseDown:
            guard tapState.claim() else { return false }
            consumedMouseUps.insert(type == .leftMouseDown ? .leftMouseUp : .rightMouseUp)
            DispatchQueue.main.async { [weak self] in self?.tapState.acknowledge(); self?.mouseDown(type) }
            return true
        case .keyUp:
            return consumedKeys.remove(event.getIntegerValueField(.keyboardEventKeycode)) != nil
        case .keyDown:
            let key = event.getIntegerValueField(.keyboardEventKeycode)
            let flags = event.flags
            let shortcut = tapState.shortcut.match(keyCode: key, modifiers: Shortcut.Modifiers(flags))
            if shortcut.matches {
                // The shortcut toggles: open on the first press, cancel on the next.
                if event.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
                    let backward = shortcut.backward
                    tapState.toggle()
                    DispatchQueue.main.async { [weak self] in self?.tapState.acknowledge(); self?.toggle(backward: backward) }
                }
                consumedKeys.insert(key); return true
            }
            guard tapState.claim() else { return false }
            DispatchQueue.main.async { [weak self] in self?.tapState.acknowledge(); self?.keyDown(key, flags: flags) }
            consumedKeys.insert(key); return true
        default:
            // The switcher stays open after ⌥ is released; modifier changes never commit.
            return false
        }
    }

    private func toggle(backward: Bool) {
        if visible { dismiss(); return }
        guard AXIsProcessTrusted() else { tapState.setOpen(false); return }
        summon(step: backward ? -1 : 1)
    }

    private func mouseDown(_ type: CGEventType) {
        guard visible, let panel, let view, panel.isVisible, type == .leftMouseDown,
              panel.frame.contains(NSEvent.mouseLocation) else { dismiss(); return }
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x - panel.frame.minX, y: panel.frame.maxY - mouse.y)
        switch SwitcherHitTest.click(at: point, width: view.bounds.width, columns: columns,
                                    count: view.records.count, offset: view.offset) {
        case .select(let index): selection.select(index); commit()
        case .cancel: dismiss()
        case .quit: quit()
        }
    }

    private func keyDown(_ key: Int64, flags: CGEventFlags) {
        // If the panel is somehow gone while we still think it is open, release input.
        guard visible, panel?.isVisible == true else { dismiss(); return }
        if key == 53 { dismiss() }
        else if key == 36 || key == 76 || key == 49 { if loading { released = true } else { commit() } }
        else if flags.contains(.maskCommand), key == 13 {
            // ⌘W closes the selected window but keeps the switcher open for the next one.
            if !loading, records.indices.contains(selection.index) {
                let record = records[selection.index]
                windows.perform("close", on: record)
                removeRecords(where: { $0.key == record.key })
            }
        } else if flags.contains(.maskCommand), key == 12 {
            // ⌘Q quits the selected window's application and drops all of its windows.
            if !loading, records.indices.contains(selection.index) {
                let pid = records[selection.index].key.pid
                if let app = NSRunningApplication(processIdentifier: pid),
                   app.bundleIdentifier != "com.apple.finder", app.terminate() {
                    removeRecords(where: { $0.key.pid == pid })
                } else { NSSound.beep() }
            }
        } else if flags.contains(.maskCommand), key == 46 {
            if !loading, records.indices.contains(selection.index) {
                windows.perform("minimize", on: records[selection.index])
                dismiss()
            }
        } else if let number = Self.digitKeys[key] {
            // 1…9, 0 = tenth card on the current page, matching the badges drawn on each card.
            if !loading {
                let index = max(page, 0) * pageSize + number - 1
                if number <= pageSize, records.indices.contains(index) { selection.select(index); commit() }
                else { NSSound.beep() }
            }
        } else if [123, 124, 125, 126, 48].contains(key) {
            let delta: Int
            switch key {
            case 123: delta = -1
            case 124: delta = 1
            case 125: delta = columns
            case 126: delta = -columns
            default: delta = flags.contains(.maskShift) ? -1 : 1
            }
            if loading { pendingSteps += delta } else { selection.move(delta); render() }
        }
    }

    /// Remove closed windows from the open switcher, keeping the selection on the
    /// card that took the removed one's place.
    private func removeRecords(where shouldRemove: (WindowRecord) -> Bool) {
        let current = selection.index
        let removedBefore = records.prefix(current).filter(shouldRemove).count
        records.removeAll(where: shouldRemove)
        guard !records.isEmpty else { dismiss(); return }
        selection.reset(count: records.count, selectPrevious: false)
        selection.select(min(current - removedBefore, records.count - 1))
        page = -1; render()
    }

    /// Virtual key codes for the number row and keypad, mapped to 1-based card numbers (0 → 10).
    private static let digitKeys: [Int64: Int] = [
        18: 1, 19: 2, 20: 3, 21: 4, 23: 5, 22: 6, 26: 7, 28: 8, 25: 9, 29: 10,
        83: 1, 84: 2, 85: 3, 86: 4, 87: 5, 88: 6, 89: 7, 91: 8, 92: 9, 82: 10,
    ]

    private func summon(step: Int) {
        dismiss()
        session += 1
        let token = session
        visible = true; loading = true; pendingSteps = step; released = false
        createPanel()
        view?.status = L.text("열린 창을 가져오는 중…", "Loading open windows…")
        view?.needsDisplay = true
        panel?.orderFrontRegardless()
        windows.snapshot { [weak self] records in
            guard let self, self.visible, token == self.session else { return }
            self.records = records
            self.selection.reset(count: records.count, selectPrevious: false)
            self.selection.move(self.pendingSteps)
            self.loading = false
            if self.released { self.commit(); return }
            self.view?.status = records.isEmpty ? L.text("전환할 창이 없습니다. 접근성 권한을 확인하세요.", "No windows found. Check Accessibility permission.") : ""
            self.render()
        }
    }

    private func createPanel() {
        let mouse = NSEvent.mouseLocation
        let screen = NSScreen.screens.first(where: { $0.frame.contains(mouse) }) ?? NSScreen.main!
        let area = screen.visibleFrame
        columns = max(1, min(4, Int((area.width - 60) / 230)))
        let rows = max(1, min(3, Int((area.height - 140) / 184)))
        pageSize = columns * rows
        let size = NSSize(width: min(area.width - 36, CGFloat(columns) * 250 + 40), height: CGFloat(rows) * 184 + 104)
        let rect = NSRect(x: area.midX - size.width / 2, y: area.midY - size.height / 2, width: size.width, height: size.height)
        let panel = NSPanel(contentRect: rect, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        panel.isOpaque = false; panel.backgroundColor = .clear; panel.hasShadow = true
        panel.level = .popUpMenu
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        panel.hidesOnDeactivate = false; panel.isReleasedWhenClosed = false
        let view = SwitcherView(frame: NSRect(origin: .zero, size: size))
        view.choose = { [weak self] index in self?.selection.select(index); self?.commit() }
        view.cancel = { [weak self] in self?.dismiss() }
        view.quit = { [weak self] in self?.quit() }
        view.image = { [weak thumbnails] key in thumbnails?.cache.value(for: key) }
        panel.contentView = view; self.panel = panel; self.view = view
    }

    private func render() {
        guard visible, let view else { return }
        let nextPage = selection.index / pageSize
        let offset = nextPage * pageSize
        let visibleRecords = Array(records.dropFirst(offset).prefix(pageSize))
        if page != nextPage {
            page = nextPage
            view.reset(records: visibleRecords, selected: selection.index, offset: offset, total: records.count, columns: columns)
            thumbnails.load(visibleRecords, alive: Set(records.map(\.key)), onImage: { [weak self] in self?.view?.needsDisplay = true }, onStatus: { [weak self] status in
                self?.view?.status = status; self?.view?.needsDisplay = true
            })
        } else { view.selected = selection.index; view.needsDisplay = true }
    }

    private func commit() {
        guard visible, !loading, records.indices.contains(selection.index) else { dismiss(); return }
        let record = records[selection.index]
        dismiss()
        // Let the panel's orderOut commit before any AX IPC or activation occurs.
        DispatchQueue.main.async { [weak self] in
            self?.windows.focus(record) { success in
                if !success { NSSound.beep() }
            }
        }
    }

    private func dismiss() {
        session += 1; visible = false; loading = false; released = false; page = -1
        panel?.orderOut(nil)
        view?.clear(); panel?.contentView = nil
        panel = nil; view = nil; records.removeAll()
        thumbnails.cancel()
    }

    private func refreshPermissions() -> PermissionStatus {
        let accessibility = AXIsProcessTrusted()
        let recording = CGPreflightScreenCaptureAccess()
        if accessibility {
            if lastAccessibility != true { windows.start() }
        } else {
            hotkey.stop()
            if lastAccessibility == true { windows.stop(); dismiss() }
        }
        let shortcut = accessibility && hotkey.start()
        if lastScreenRecording == true && !recording { thumbnails.clear(); view?.needsDisplay = true }
        if lastScreenRecording == false && recording && visible && !loading { page = -1; render() }
        lastAccessibility = accessibility; lastScreenRecording = recording
        updateSystemAppSwitcher()
        return PermissionStatus(accessibility: accessibility, screenRecording: recording, shortcut: shortcut)
    }

    /// Turn the macOS ⌘Tab switcher off only while ScreenTap can actually handle ⌘Tab
    /// (its event tap is running), or while the settings window is recording a shortcut
    /// so that ⌘Tab can be typed at all. Otherwise the user would be left with no ⌘Tab.
    private func updateSystemAppSwitcher() {
        let recording = tapState.paused
        let active = hotkey.isEnabled && tapState.shortcut.replacesSystemAppSwitcher
        SystemAppSwitcher.setSuppressed(recording || active)
    }

    @objc private func showPermissions() {
        if permissions == nil {
            let controller = PermissionsController()
            controller.readStatus = { [weak self] in
                self?.refreshPermissions() ?? PermissionStatus(accessibility: false, screenRecording: false, shortcut: false)
            }
            controller.restart = { [weak self] in self?.restartForPermissions() }
            controller.menuIconChanged = { [weak self] _ in self?.updateStatusIcon() }
            controller.recordingShortcut = { [weak self] recording in
                self?.dismiss(); self?.tapState.paused = recording; self?.updateSystemAppSwitcher()
            }
            controller.shortcutChanged = { [weak self] shortcut in
                Shortcut.saved = shortcut; self?.tapState.shortcut = shortcut; self?.updateSystemAppSwitcher()
            }
            permissions = controller
        }
        permissions?.present()
    }

    private func restartForPermissions() {
        dismiss()
        let configuration = NSWorkspace.OpenConfiguration()
        configuration.createsNewApplicationInstance = true
        NSWorkspace.shared.openApplication(at: Bundle.main.bundleURL, configuration: configuration) { app, error in
            DispatchQueue.main.async {
                guard let app, app.processIdentifier != getpid(), error == nil else {
                    let alert = NSAlert()
                    alert.messageText = L.text("앱을 다시 시작하지 못했습니다", "Could not restart the app")
                    alert.informativeText = L.text("메뉴에서 ScreenTap을 종료한 뒤 다시 열어 주세요.", "Quit ScreenTap from its menu, then open it again.")
                    alert.runModal(); return
                }
                NSApp.terminate(nil)
            }
        }
    }

    private func memoryReport() -> String {
        let footprint = MemoryDiagnostics.footprint()
        return "ScreenTap \(appVersion)\nmacOS: \(ProcessInfo.processInfo.operatingSystemVersionString)\nPhysical footprint: \(footprint)\nThumbnail bytes: \(thumbnails.cache.bytes) / \(thumbnails.cache.limit)\nThumbnail count: \(thumbnails.cache.count)\nVisible windows: \(records.count)\nAccessibility: \(AXIsProcessTrusted())\nScreen recording: \(CGPreflightScreenCaptureAccess())\nSwitcher open: \(visible)\nRunning app: \(Bundle.main.bundlePath)\n\(permissions?.diagnosticReport ?? "Permission setup not opened\n")\(thumbnails.diagnosticReport)"
    }
    @objc private func copyDiagnostics() {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(memoryReport(), forType: .string)
    }

    private func showPreview() {
        createPanel(); visible = true
        let titles = ["ScreenTap · Memory budget", "~/projects — zsh", "# engineering", "Weekly calendar"]
        let apps = ["Chrome", "Terminal", "Slack", "Calendar"]
        records = (0..<17).map { index -> WindowRecord in
            let key = WindowKey(pid: getpid(), id: UInt32(index + 1))
            return WindowRecord(key: key, title: titles[index % 4], appName: apps[index % 4],
                minimized: index == 5, hidden: false, element: AXUIElementCreateApplication(getpid()))
        }
        selection.reset(count: records.count, selectPrevious: true)
        let offset = 0
        view?.reset(records: Array(records.prefix(pageSize)), selected: selection.index, offset: offset, total: records.count, columns: columns)
        view?.status = L.text("레이아웃 미리보기 · 실제 창 캡처가 아닙니다", "Layout preview · synthetic data")
        panel?.orderFrontRegardless()
    }

    private func renderPreview() {
        showPreview()
        panel?.orderOut(nil)
        guard let view, let bitmap = view.bitmapImageRepForCachingDisplay(in: view.bounds) else { return }
        view.cacheDisplay(in: view.bounds, to: bitmap)
        if let png = bitmap.representation(using: .png, properties: [:]) {
            let path = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("docs/layout-preview.png")
            do { try png.write(to: path); print("Rendered: \(path.path)") }
            catch { fputs("Preview export failed: \(error)\n", stderr) }
        }
        print(memoryReport())
        dismiss()
    }
}

/// Switcher open/closed state shared with the event-tap thread.
///
/// Fail-safe: if the main thread has not picked up a swallowed event within
/// `stallLimit`, the tap stops swallowing input so the rest of the system keeps
/// working even when ScreenTap itself is stuck.
final class TapState {
    private let lock = NSLock()
    private var open = false
    private var waitingSince: UInt64?
    private var currentShortcut = Shortcut.standard
    private var isPaused = false
    /// The switcher shortcut; read on the tap thread for every key-down.
    var shortcut: Shortcut {
        get { lock.lock(); defer { lock.unlock() }; return currentShortcut }
        set { lock.lock(); currentShortcut = newValue; lock.unlock() }
    }
    /// True while a new shortcut is being recorded: the tap passes all keys through.
    var paused: Bool {
        get { lock.lock(); defer { lock.unlock() }; return isPaused }
        set { lock.lock(); isPaused = newValue; lock.unlock() }
    }
    private let stallLimit: UInt64 = 1_500_000_000

    func setOpen(_ value: Bool) { lock.lock(); open = value; if !value { waitingSince = nil }; lock.unlock() }
    func toggle() { lock.lock(); open.toggle(); lock.unlock() }
    /// Called on the tap thread: true when the switcher should swallow this event.
    func claim() -> Bool {
        lock.lock(); defer { lock.unlock() }
        guard open else { return false }
        let now = DispatchTime.now().uptimeNanoseconds
        if let since = waitingSince {
            if now - since > stallLimit { open = false; waitingSince = nil; return false }
        } else { waitingSince = now }
        return true
    }
    /// Called on the main thread once it handles a forwarded event.
    func acknowledge() { lock.lock(); waitingSince = nil; lock.unlock() }
}
