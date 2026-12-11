import Foundation
import CoreGraphics
import ImageIO
import ScreenTapCore

final class WindowOrderTests {
    func testIndividualWindowsOfSameAppHaveIndependentRecency() {
        let browserA = WindowKey(pid: 10, id: 1), browserB = WindowKey(pid: 10, id: 2)
        let terminal = WindowKey(pid: 20, id: 3)
        var order = WindowOrder()
        order.touch(browserA); order.touch(terminal); order.touch(browserB)
        checkEqual(order.sorted([browserA, browserB, terminal]), [browserB, terminal, browserA])
        order.touch(browserA)
        checkEqual(order.sorted([browserA, browserB, terminal]), [browserA, browserB, terminal])
    }
    func testUnseenWindowsRetainInitialZOrderAndClosedWindowsArePruned() {
        let a = WindowKey(pid: 1, id: 1), b = WindowKey(pid: 2, id: 2), c = WindowKey(pid: 3, id: 3)
        var order = WindowOrder(); order.touch(c); order.prune(live: [a, b])
        checkEqual(order.sorted([b, a, c]), [b, a, c])
    }
    func testPIDPreventsReusedWindowIDFromInheritingRecency() {
        let old = WindowKey(pid: 1, id: 8), new = WindowKey(pid: 2, id: 8), other = WindowKey(pid: 3, id: 9)
        var order = WindowOrder(); order.touch(old)
        checkEqual(order.sorted([other, new]), [other, new])
    }
    func testQuickForwardReverseAndEmptySelection() {
        var selection = Selection()
        selection.reset(count: 3, selectPrevious: true); checkEqual(selection.index, 1)
        selection.move(-2); checkEqual(selection.index, 2)
        selection.move(7); checkEqual(selection.index, 0)
        selection.select(99); checkEqual(selection.index, 0)
        selection.reset(count: 0, selectPrevious: true); selection.move(-1)
        checkEqual(selection.index, 0)
    }
}

final class MemoryBudgetTests {
    func testStrictBudgetWithLRUEviction() {
        let cache = ByteCache<Int, String>(limit: 10)
        checkTrue(cache.insert("a", for: 1, cost: 4)); checkTrue(cache.insert("b", for: 2, cost: 4))
        checkEqual(cache.value(for: 1), "a")
        checkTrue(cache.insert("c", for: 3, cost: 4))
        checkNil(cache.value(for: 2)); checkEqual(cache.value(for: 1), "a")
        checkEqual(cache.bytes, 8)
        checkFalse(cache.insert("oversized", for: 4, cost: 11)); checkEqual(cache.bytes, 8)
        cache.removeAll(); checkEqual(cache.bytes, 0); checkEqual(cache.count, 0)
    }
    func testReplacementAndNegativeCostsCannotBreakAccounting() {
        let cache = ByteCache<Int, Int>(limit: 10)
        cache.insert(1, for: 1, cost: 9); cache.insert(2, for: 1, cost: 3)
        checkEqual(cache.bytes, 3)
        checkFalse(cache.insert(3, for: 1, cost: -1)); checkEqual(cache.bytes, 0)
    }
    func testMany4KWindowsNeverExceedBudget() {
        let cache = ByteCache<Int, Int>(limit: 12 * 1024 * 1024)
        let (w, h) = ThumbnailSize.fit(width: 3840, height: 2160)
        checkLessOrEqual(w, 480); checkLessOrEqual(h, 300)
        for id in 0..<1000 {
            cache.insert(id, for: id, cost: w * h * 4)
            checkLessOrEqual(cache.bytes, cache.limit)
        }
        checkLess(cache.count, 30)
    }
    func testPortraitTinyAndInvalidSizes() {
        let (w, h) = ThumbnailSize.fit(width: 1000, height: 4000)
        checkEqual(w, 75); checkEqual(h, 300)
        let (smallW, smallH) = ThumbnailSize.fit(width: 10, height: 10)
        checkEqual(smallW, 10); checkEqual(smallH, 10)
        let (badW, badH) = ThumbnailSize.fit(width: .infinity, height: 0)
        checkEqual(badW, 1); checkEqual(badH, 1)
    }
    func testRetainDropsClosedWindowsWithoutTouchingRecency() {
        let cache = ByteCache<Int, Int>(limit: 10)
        cache.insert(1, for: 1, cost: 3); cache.insert(2, for: 2, cost: 3); cache.insert(3, for: 3, cost: 3)
        checkTrue(cache.contains(1)); checkFalse(cache.contains(9))
        cache.retain(only: [1, 3])
        checkFalse(cache.contains(2)); checkEqual(cache.count, 2); checkEqual(cache.bytes, 6)
        // contains() must not refresh recency: key 1 is still the oldest and is evicted first.
        cache.insert(4, for: 4, cost: 4); cache.insert(5, for: 5, cost: 3)
        checkFalse(cache.contains(1)); checkTrue(cache.contains(3))
        checkLessOrEqual(cache.bytes, cache.limit)
    }
    func testClearReleasesCachedReferences() {
        final class Image {}
        let cache = ByteCache<Int, Image>(limit: 100)
        weak var reference: Image?
        do { let image = Image(); reference = image; cache.insert(image, for: 1, cost: 20) }
        checkNotNil(reference)
        cache.removeAll(); checkNil(reference)
    }
}

final class CaptureGateTests {
    func testAbandonedCaptureFreesTheSlot() {
        var gate = CaptureGate()
        _ = gate.begin()!
        checkNil(gate.begin())
        gate.abandon()
        checkNotNil(gate.begin())
    }
    func testDismissAndReopenNeverStartsASecondCapture() {
        var gate = CaptureGate()
        let old = gate.begin()!
        gate.invalidate()
        checkNil(gate.begin())
        checkFalse(gate.complete(old))
        let current = gate.begin()!
        checkTrue(gate.complete(current))
    }
    func testManyPageChangesRejectStaleResultAndKeepOneSlot() {
        var gate = CaptureGate()
        let token = gate.begin()!
        for _ in 0..<1000 { gate.invalidate(); checkNil(gate.begin()) }
        checkFalse(gate.complete(token))
        checkFalse(gate.inFlight)
        let latest = gate.begin()!
        checkEqual(latest, 1000)
        checkTrue(gate.complete(latest))
    }
    func testDuplicateCompletionCannotProduceAnImage() {
        var gate = CaptureGate()
        let token = gate.begin()!
        checkTrue(gate.complete(token))
        checkFalse(gate.complete(token))
    }
}

final class PreviewRegressionTests {
    func testOversizedCaptureIsDownsampledInsteadOfDiscarded() {
        guard let context = CGContext(data: nil, width: 1920, height: 1080, bitsPerComponent: 8,
            bytesPerRow: 1920 * 4, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { checkTrue(false); return }
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 1920, height: 1080))
        guard let raw = context.makeImage(), let thumbnail = ThumbnailBitmap.make(from: raw) else { checkTrue(false); return }
        checkEqual(thumbnail.width, 480); checkEqual(thumbnail.height, 270)
        checkLessOrEqual(thumbnail.bytesPerRow * thumbnail.height, 480 * 300 * 4)
        guard let data = thumbnail.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { checkTrue(false); return }
        checkTrue(bytes[0] > 240); checkTrue(bytes[0] > bytes[1]); checkTrue(bytes[0] > bytes[2]); checkEqual(bytes[3], 255)
    }
    func testPortraitCaptureStaysInsideBudget() {
        guard let context = CGContext(data: nil, width: 1000, height: 4000, bitsPerComponent: 8,
            bytesPerRow: 4000, space: CGColorSpaceCreateDeviceRGB(),
            bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let raw = context.makeImage(), let thumbnail = ThumbnailBitmap.make(from: raw) else { checkTrue(false); return }
        checkEqual(thumbnail.width, 75); checkEqual(thumbnail.height, 300)
    }
    func testBlankMarginsGuttersAndUnusedCellsCancel() {
        for point in [CGPoint(x: 10, y: 10), CGPoint(x: 30, y: 40), CGPoint(x: 265, y: 80),
                      CGPoint(x: 40, y: 640), CGPoint(x: 700, y: 300), CGPoint(x: -5, y: 80)] {
            checkEqual(SwitcherHitTest.click(at: point, width: 1040, columns: 4, count: 5, offset: 0), .cancel)
        }
    }
    func testQuitButtonIsHitInTopRightOnly() {
        let button = SwitcherHitTest.quitButton(width: 1040)
        checkEqual(SwitcherHitTest.click(at: CGPoint(x: button.midX, y: button.midY), width: 1040, columns: 4, count: 5, offset: 0), .quit)
        checkLessOrEqual(button.maxY, SwitcherHitTest.cell(index: 0, width: 1040, columns: 4).minY)
    }
    func testClickSelectsExactTileOnLaterPage() {
        checkEqual(SwitcherHitTest.click(at: CGPoint(x: 30, y: 80), width: 1040, columns: 4, count: 5, offset: 12), .select(12))
        checkEqual(SwitcherHitTest.click(at: CGPoint(x: 30, y: 270), width: 1040, columns: 4, count: 5, offset: 12), .select(16))
        checkEqual(SwitcherHitTest.click(at: CGPoint(x: 30, y: 80), width: 1040, columns: 4, count: 0, offset: 0), .cancel)
    }
}

final class BrandingTests {
    func testProductionRendererDrawsThumbnailContent() {
        guard let thumbnail = CGContext(data: nil, width: 100, height: 50, bitsPerComponent: 8, bytesPerRow: 400,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue),
            let canvas = CGContext(data: nil, width: 540, height: 288, bitsPerComponent: 8, bytesPerRow: 2160,
            space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else { checkTrue(false); return }
        thumbnail.setFillColor(CGColor(srgbRed: 1, green: 0, blue: 0, alpha: 1))
        thumbnail.fill(CGRect(x: 0, y: 0, width: 100, height: 50))
        SwitcherRenderer.draw(in: canvas, size: CGSize(width: 540, height: 288),
            cards: [SwitcherCard(app: "Demo", title: "Window", image: thumbnail.makeImage(), icon: nil)],
            selected: 0, offset: 0, total: 1, columns: 2, status: "", hint: "Option-Tab")
        guard let data = canvas.makeImage()?.dataProvider?.data, let bytes = CFDataGetBytePtr(data) else { checkTrue(false); return }
        var redPixels = 0, greenPixels = 0
        for pixel in 0..<(540 * 288) {
            let i = pixel * 4
            if bytes[i] > 240 && bytes[i+1] < 15 && bytes[i+2] < 15 { redPixels += 1 }
            if bytes[i+1] > 210 && bytes[i] < 180 && bytes[i+2] > 140 { greenPixels += 1 }
        }
        checkTrue(redPixels > 10000); checkTrue(greenPixels > 100)
    }
    func testMacOSRecognizesAppIcon() {
        let url = URL(fileURLWithPath: FileManager.default.currentDirectoryPath).appendingPathComponent("Resources/AppIcon.icns")
        guard let source = CGImageSourceCreateWithURL(url as CFURL, nil) else { checkTrue(false); return }
        checkTrue(CGImageSourceGetCount(source) > 0)
        checkNotNil(CGImageSourceCreateImageAtIndex(source, 0, nil))
    }
}

final class PermissionRequestTests {
    func testDenyThenAllowRegistersWithSystemWithoutOpeningSettings() {
        var native: [PermissionKind] = [], settings: [PermissionKind] = []
        let requests = PermissionRequests(requestSystem: { native.append($0) }, openSettings: { settings.append($0) })
        requests.respond(to: .screenRecording, allowed: false)
        checkTrue(native.isEmpty); checkTrue(settings.isEmpty)
        checkFalse(requests.hasRequested(.screenRecording))
        requests.respond(to: .screenRecording, allowed: true)
        checkEqual(native, [.screenRecording]); checkTrue(settings.isEmpty)
        checkTrue(requests.hasRequested(.screenRecording))
    }
    func testSettingsIsOnlyASeparateExplicitFollowup() {
        var native: [PermissionKind] = [], settings: [PermissionKind] = []
        let requests = PermissionRequests(requestSystem: { native.append($0) }, openSettings: { settings.append($0) })
        requests.respond(to: .screenRecording, allowed: true)
        checkEqual(native.count, 1); checkTrue(settings.isEmpty)
        requests.respond(to: .screenRecording, allowed: true)
        checkEqual(native.count, 1); checkEqual(settings, [.screenRecording])
    }
    func testPermissionsRegisterIndependently() {
        var native: [PermissionKind] = [], settings: [PermissionKind] = []
        let requests = PermissionRequests(requestSystem: { native.append($0) }, openSettings: { settings.append($0) })
        requests.respond(to: .accessibility, allowed: true)
        checkFalse(requests.hasRequested(.screenRecording))
        requests.respond(to: .screenRecording, allowed: true)
        checkEqual(native, [.accessibility, .screenRecording]); checkTrue(settings.isEmpty)
    }
    func testRepeatedClicksDoNotRepeatNativeRequests() {
        var native = 0, settings = 0
        let requests = PermissionRequests(requestSystem: { _ in native += 1 }, openSettings: { _ in settings += 1 })
        requests.respond(to: .screenRecording, allowed: true)
        for _ in 0..<10 { requests.respond(to: .screenRecording, allowed: true) }
        requests.respond(to: .screenRecording, allowed: false)
        checkEqual(native, 1); checkEqual(settings, 10)
    }
}

// Standalone checks run with Command Line Tools; XCTest requires a full Xcode install.
var failures = 0
func checkTrue(_ condition: Bool, file: StaticString = #filePath, line: UInt = #line) {
    if !condition { print("FAIL \(file):\(line)"); failures += 1 }
}
func checkFalse(_ value: Bool, file: StaticString = #filePath, line: UInt = #line) { checkTrue(!value, file: file, line: line) }
func checkEqual<T: Equatable>(_ a: T, _ b: T, file: StaticString = #filePath, line: UInt = #line) { checkTrue(a == b, file: file, line: line) }
func checkLessOrEqual<T: Comparable>(_ a: T, _ b: T, file: StaticString = #filePath, line: UInt = #line) { checkTrue(a <= b, file: file, line: line) }
func checkLess<T: Comparable>(_ a: T, _ b: T, file: StaticString = #filePath, line: UInt = #line) { checkTrue(a < b, file: file, line: line) }
func checkNil<T>(_ a: T?, file: StaticString = #filePath, line: UInt = #line) { checkTrue(a == nil, file: file, line: line) }
func checkNotNil<T>(_ a: T?, file: StaticString = #filePath, line: UInt = #line) { checkTrue(a != nil, file: file, line: line) }

final class ShortcutTests {
    func testDefaultMatchesOptionTabAndShiftReverses() {
        let shortcut = Shortcut.standard
        checkEqual(shortcut.displayName, "⌥Tab")
        checkTrue(shortcut.match(keyCode: 48, modifiers: .option).matches)
        checkFalse(shortcut.match(keyCode: 48, modifiers: .option).backward)
        checkTrue(shortcut.match(keyCode: 48, modifiers: [.option, .shift]).backward)
        checkFalse(shortcut.match(keyCode: 48, modifiers: [.option, .command]).matches)
        checkFalse(shortcut.match(keyCode: 48, modifiers: []).matches)
        checkFalse(shortcut.match(keyCode: 49, modifiers: .option).matches)
    }
    func testCustomShortcutWithShiftRequiresShiftExactly() {
        let shortcut = Shortcut(keyCode: 49, modifiers: [.control, .shift])
        checkEqual(shortcut.displayName, "⌃⇧Space")
        checkTrue(shortcut.match(keyCode: 49, modifiers: [.control, .shift]).matches)
        checkFalse(shortcut.match(keyCode: 49, modifiers: .control).matches)
        checkFalse(shortcut.match(keyCode: 49, modifiers: [.control, .shift]).backward)
    }
    func testInvalidShortcutsAreRejected() {
        checkEqual(Shortcut(keyCode: 0, modifiers: []).problem, .needsModifier)
        checkEqual(Shortcut(keyCode: 0, modifiers: .shift).problem, .needsModifier)
        checkNil(Shortcut(keyCode: 48, modifiers: .command).problem)
        checkTrue(Shortcut(keyCode: 48, modifiers: .command).replacesSystemAppSwitcher)
        checkTrue(Shortcut(keyCode: 48, modifiers: [.command, .shift]).replacesSystemAppSwitcher)
        checkFalse(Shortcut(keyCode: 48, modifiers: [.command, .option]).replacesSystemAppSwitcher)
        checkFalse(Shortcut.standard.replacesSystemAppSwitcher)
        checkEqual(Shortcut(keyCode: 13, modifiers: .command).problem, .reserved)
        checkEqual(Shortcut(keyCode: 53, modifiers: .option).problem, .reserved)
        checkNil(Shortcut(keyCode: 13, modifiers: [.command, .option]).problem)
        checkNil(Shortcut.standard.problem)
    }
    func testStoredValueRoundTripsAndRejectsGarbage() {
        let shortcut = Shortcut(keyCode: 50, modifiers: [.command, .option])
        checkEqual(Shortcut(storedValue: shortcut.storedValue), shortcut)
        checkNil(Shortcut(storedValue: nil))
        checkNil(Shortcut(storedValue: "⌥Tab"))
        checkNil(Shortcut(storedValue: ["keyCode": 0, "modifiers": 0]))
    }
}

final class UpdateTests {
    func testVersionOrdering() {
        checkTrue(AppVersion("0.3.1")! < AppVersion("v0.3.2")!)
        checkTrue(AppVersion("0.3.9")! < AppVersion("0.10.0")!)
        checkTrue(AppVersion("1.0")! == AppVersion("1.0.0")!)
        checkFalse(AppVersion("0.3.1")! < AppVersion("0.3.1")!)
        checkNil(AppVersion("dev")); checkNil(AppVersion("0.3.x")); checkNil(AppVersion(""))
        checkEqual(AppVersion("v1.2.3")!.description, "1.2.3")
    }
    func testReleaseParsing() {
        let assets: [[String: Any]] = [
            ["name": "ScreenTap-macOS-arm64.zip", "browser_download_url": "https://github.com/x/releases/download/v0.4.0/ScreenTap-macOS-arm64.zip"],
            ["name": "SHA256SUMS", "browser_download_url": "https://github.com/x/releases/download/v0.4.0/SHA256SUMS"]]
        let json: [String: Any] = ["tag_name": "v0.4.0", "html_url": "https://github.com/x/releases/tag/v0.4.0", "assets": assets, "body": "notes"]
        let release = ReleaseInfo(json: json)
        checkNotNil(release)
        checkTrue(release?.isNewer(than: AppVersion("0.3.1")) == true)
        checkTrue(release?.isNewer(than: AppVersion("0.4.0")) == false)
        checkTrue(release?.isNewer(than: nil) == false)
        checkNotNil(release?.checksumsURL)
        var draft = json; draft["draft"] = true
        checkNil(ReleaseInfo(json: draft))
        var noZip = json; noZip["assets"] = [assets[1]]
        checkNil(ReleaseInfo(json: noZip))
        var http = json; http["assets"] = [["name": "ScreenTap-macOS-arm64.zip", "browser_download_url": "http://evil/zip"]]
        checkNil(ReleaseInfo(json: http))
    }
    func testChecksumListing() {
        let hash = String(repeating: "ab", count: 32)
        let listing = "\(hash)  ScreenTap-macOS-arm64.zip\n\(String(repeating: "cd", count: 32)) *ScreenTap-0.4.0-arm64.dmg\n"
        checkEqual(expectedChecksum(for: "ScreenTap-macOS-arm64.zip", in: listing), hash)
        checkEqual(expectedChecksum(for: "ScreenTap-0.4.0-arm64.dmg", in: listing), String(repeating: "cd", count: 32))
        checkNil(expectedChecksum(for: "missing.zip", in: listing))
        checkNil(expectedChecksum(for: "x.zip", in: "nothex  x.zip"))
    }
}

@main enum CoreChecks {
    static func main() {
        let order = WindowOrderTests(), memory = MemoryBudgetTests(), capture = CaptureGateTests(), preview = PreviewRegressionTests(), branding = BrandingTests(), permission = PermissionRequestTests(), shortcut = ShortcutTests(), update = UpdateTests()
        let tests: [(String, () -> Void)] = [
            ("permission consent dispatches native request; deny does nothing", permission.testDenyThenAllowRegistersWithSystemWithoutOpeningSettings),
            ("settings opens only on explicit follow-up", permission.testSettingsIsOnlyASeparateExplicitFollowup),
            ("accessibility and recording register independently", permission.testPermissionsRegisterIndependently),
            ("repeated clicks do not duplicate native permission requests", permission.testRepeatedClicksDoNotRepeatNativeRequests),
            ("production renderer displays captured thumbnail pixels", branding.testProductionRendererDrawsThumbnailContent),
            ("macOS decodes application icon", branding.testMacOSRecognizesAppIcon),
            ("oversized screenshot produces visible bounded pixels", preview.testOversizedCaptureIsDownsampledInsteadOfDiscarded),
            ("portrait screenshot normalization", preview.testPortraitCaptureStaysInsideBudget),
            ("blank margins / gutters / empty cells cancel", preview.testBlankMarginsGuttersAndUnusedCellsCancel),
            ("exact tile clicks on later pages", preview.testClickSelectsExactTileOnLaterPage),
            ("quit button sits above the grid", preview.testQuitButtonIsHitInTopRightOnly),
            ("capture dismissal / reopening", capture.testDismissAndReopenNeverStartsASecondCapture),
            ("hung capture can be abandoned", capture.testAbandonedCaptureFreesTheSlot),
            ("1000 rapid page changes", capture.testManyPageChangesRejectStaleResultAndKeepOneSlot),
            ("duplicate capture completion", capture.testDuplicateCompletionCannotProduceAnImage),
            ("individual window MRU", order.testIndividualWindowsOfSameAppHaveIndependentRecency),
            ("stable fallback and pruning", order.testUnseenWindowsRetainInitialZOrderAndClosedWindowsArePruned),
            ("PID identity", order.testPIDPreventsReusedWindowIDFromInheritingRecency),
            ("forward / reverse / empty selection", order.testQuickForwardReverseAndEmptySelection),
            ("strict byte budget and LRU", memory.testStrictBudgetWithLRUEviction),
            ("replacement cost accounting", memory.testReplacementAndNegativeCostsCannotBreakAccounting),
            ("1000 4K window stress", memory.testMany4KWindowsNeverExceedBudget),
            ("portrait and invalid size", memory.testPortraitTinyAndInvalidSizes),
            ("cache survives reopen; closed windows pruned", memory.testRetainDropsClosedWindowsWithoutTouchingRecency),
            ("clear releases image references", memory.testClearReleasesCachedReferences),
            ("default ⌥Tab shortcut and ⇧ reverse", shortcut.testDefaultMatchesOptionTabAndShiftReverses),
            ("custom shortcut including ⇧", shortcut.testCustomShortcutWithShiftRequiresShiftExactly),
            ("invalid shortcuts rejected", shortcut.testInvalidShortcutsAreRejected),
            ("shortcut persistence", shortcut.testStoredValueRoundTripsAndRejectsGarbage),
            ("version ordering", update.testVersionOrdering),
            ("GitHub release parsing", update.testReleaseParsing),
            ("SHA256SUMS lookup", update.testChecksumListing)
        ]
        for (name, test) in tests {
            let before = failures; test(); print("\(before == failures ? "PASS" : "FAIL") \(name)")
        }
        print("\(tests.count) checks, \(failures) failures")
        if failures > 0 { exit(1) }
    }
}
