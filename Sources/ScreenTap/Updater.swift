// SPDX-License-Identifier: MIT
// Copyright (c) 2026 peses0326
import AppKit
import CryptoKit
import Security
import ScreenTapCore

/// Checks GitHub Releases for a newer ScreenTap and installs it in place.
///
/// Permissions survive an update only when macOS sees the same app: same bundle
/// identifier and a code signature that satisfies the running app's designated
/// requirement (the stable "ScreenTap Self-Signed" certificate). The installer
/// therefore verifies the download against the running app's own requirement,
/// replaces the bundle at the same path, and never adds a quarantine flag.
final class Updater {
    static let repository = "peses0326/sreen-tap_for_mac"
    static var releasesPage: URL { URL(string: "https://github.com/\(repository)/releases/latest")! }

    /// Called on the main thread whenever `available` or `installing` changes.
    var changed: (() -> Void)?
    private(set) var available: ReleaseInfo?
    private(set) var installing = false
    private var checking = false
    private var timer: Timer?
    private let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.timeoutIntervalForRequest = 30
        configuration.timeoutIntervalForResource = 300
        return URLSession(configuration: configuration)
    }()

    var currentVersion: AppVersion? {
        AppVersion(Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "")
    }

    private static let automaticKey = "checkForUpdates"
    static var automatic: Bool {
        get { UserDefaults.standard.object(forKey: automaticKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: automaticKey) }
    }

    /// One request shortly after launch and then every 12 hours; nothing else runs in the background.
    func start() {
        timer?.invalidate(); timer = nil
        guard Self.automatic else { return }
        DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
            guard Self.automatic else { return }
            self?.check(userInitiated: false)
        }
        let timer = Timer(timeInterval: 12 * 60 * 60, repeats: true) { [weak self] _ in self?.check(userInitiated: false) }
        timer.tolerance = 60 * 60
        RunLoop.main.add(timer, forMode: .common); self.timer = timer
    }

    func check(userInitiated: Bool) {
        guard !checking, !installing else { return }
        checking = true
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        request.setValue("ScreenTap/\(currentVersion?.description ?? "dev")", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { [weak self] data, response, error in
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            let json = data.flatMap { try? JSONSerialization.jsonObject(with: $0) as? [String: Any] }
            let release = json.flatMap(ReleaseInfo.init(json:))
            DispatchQueue.main.async {
                guard let self else { return }
                self.checking = false
                guard error == nil, status == 200, let release else {
                    if userInitiated {
                        self.alert(L.text("업데이트를 확인하지 못했습니다", "Could not check for updates"),
                                   error?.localizedDescription ?? L.text("GitHub 응답 \(status)", "GitHub responded \(status)"))
                    }
                    return
                }
                let newer = release.isNewer(than: self.currentVersion) ? release : nil
                if newer != self.available { self.available = newer; self.changed?() }
                if userInitiated && newer == nil {
                    self.alert(L.text("최신 버전입니다", "ScreenTap is up to date"),
                               L.text("현재 버전 \(self.currentVersion?.description ?? "dev")이 최신입니다.",
                                      "Version \(self.currentVersion?.description ?? "dev") is the latest."))
                }
            }
        }.resume()
    }

    // MARK: Install

    /// Asks, downloads, verifies, then hands over to a small helper that swaps the
    /// bundle once this process has quit and opens the new version.
    func install(prepareToQuit: @escaping () -> Void) {
        guard let release = available, !installing else { return }
        NSApp.activate(ignoringOtherApps: true)
        let confirm = NSAlert()
        confirm.messageText = L.text("ScreenTap \(release.version)(으)로 업데이트할까요?", "Update to ScreenTap \(release.version)?")
        confirm.informativeText = L.text(
            "현재 \(currentVersion?.description ?? "dev") → \(release.version)\n\n새 버전을 내려받아 체크섬과 서명을 확인한 뒤 교체하고 다시 실행합니다.\n\n업데이트 후 다시 권한 설정이 필요할 수 있습니다. 손쉬운 사용·화면 기록이 ‘허용 대기’로 보이면 시스템 설정에서 ScreenTap을 −로 지운 뒤 다시 허용해 주세요.",
            "Current \(currentVersion?.description ?? "dev") → \(release.version)\n\nScreenTap downloads the new version, checks its checksum and signature, replaces itself and relaunches.\n\nYou may need to set up permissions again after updating. If Accessibility or Screen Recording shows “Awaiting permission”, remove ScreenTap with − in System Settings and allow it again.")
        confirm.addButton(withTitle: L.text("업데이트", "Update"))
        confirm.addButton(withTitle: L.text("나중에", "Later"))
        confirm.addButton(withTitle: L.text("릴리스 노트", "Release notes"))
        switch confirm.runModal() {
        case .alertFirstButtonReturn: break
        case .alertThirdButtonReturn: NSWorkspace.shared.open(URL(string: release.pageURL) ?? Self.releasesPage); return
        default: return
        }
        let destination = Bundle.main.bundleURL
        guard destination.pathExtension == "app",
              FileManager.default.isWritableFile(atPath: destination.deletingLastPathComponent().path) else {
            fail(L.text("\(destination.deletingLastPathComponent().path) 폴더에 쓸 수 없습니다. 릴리스 페이지에서 직접 받아 주세요.",
                        "Cannot write to \(destination.deletingLastPathComponent().path). Download the update from the release page."), release)
            return
        }
        installing = true; changed?()
        download(release) { [weak self] result in
            guard let self else { return }
            switch result {
            case .failure(let message):
                self.installing = false; self.changed?(); self.fail(message, release)
            case .success(let staged):
                if !staged.sameIdentity {
                    let warn = NSAlert()
                    warn.messageText = L.text("권한을 다시 허용해야 합니다", "Permissions will need to be allowed again")
                    warn.informativeText = L.text("새 버전의 서명이 지금 실행 중인 앱과 달라 macOS가 손쉬운 사용·화면 기록 권한을 다시 요청합니다. 계속할까요?",
                                                  "The new version is signed differently from the running app, so macOS will ask for Accessibility and Screen Recording again. Continue?")
                    warn.addButton(withTitle: L.text("계속", "Continue")); warn.addButton(withTitle: L.text("취소", "Cancel"))
                    if warn.runModal() != .alertFirstButtonReturn {
                        try? FileManager.default.removeItem(at: staged.workDirectory)
                        self.installing = false; self.changed?(); return
                    }
                }
                guard self.launchSwap(newApp: staged.app, destination: destination, workDirectory: staged.workDirectory) else {
                    self.installing = false; self.changed?()
                    self.fail(L.text("설치 도우미를 실행하지 못했습니다.", "Could not start the installer helper."), release); return
                }
                prepareToQuit()
                NSApp.terminate(nil)
            }
        }
    }

    private struct Staged { let app: URL; let workDirectory: URL; let sameIdentity: Bool }
    private enum Outcome { case success(Staged), failure(String) }

    /// Diagnostic (`--verify-latest-release [reference.app]`): downloads and verifies the
    /// latest release exactly like an update would, without installing it.
    func verifyLatestRelease(reference: URL, done: @escaping (String) -> Void) {
        var request = URLRequest(url: URL(string: "https://api.github.com/repos/\(Self.repository)/releases/latest")!)
        request.setValue("ScreenTap/\(currentVersion?.description ?? "dev")", forHTTPHeaderField: "User-Agent")
        session.dataTask(with: request) { [weak self] data, _, _ in
            guard let self, let data, let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                  let release = ReleaseInfo(json: json) else { done("FAIL could not read latest release"); return }
            self.download(release, reference: reference) { outcome in
                switch outcome {
                case .failure(let message): done("FAIL \(release.version): \(message)")
                case .success(let staged):
                    try? FileManager.default.removeItem(at: staged.workDirectory)
                    done("OK \(release.version): checksum, unzip, signature and identifier verified; same identity as \(reference.path): \(staged.sameIdentity)")
                }
            }
        }.resume()
    }

    private func download(_ release: ReleaseInfo, reference: URL = Bundle.main.bundleURL, completion: @escaping (Outcome) -> Void) {
        let finish: (Outcome) -> Void = { outcome in DispatchQueue.main.async { completion(outcome) } }
        guard let zipURL = URL(string: release.zipURL), let sumsURL = release.checksumsURL.flatMap(URL.init(string:)) else {
            finish(.failure(L.text("릴리스에 체크섬 파일이 없습니다.", "The release has no checksum file."))); return
        }
        session.dataTask(with: sumsURL) { [weak self] sums, _, error in
            guard let self else { return }
            guard let sums, error == nil, let listing = String(data: sums, encoding: .utf8),
                  let expected = expectedChecksum(for: ReleaseInfo.zipName, in: listing) else {
                finish(.failure(L.text("체크섬을 받지 못했습니다.", "Could not read the release checksum."))); return
            }
            self.session.downloadTask(with: zipURL) { file, response, error in
                guard let file, error == nil, (response as? HTTPURLResponse)?.statusCode == 200 else {
                    finish(.failure(error?.localizedDescription ?? L.text("다운로드에 실패했습니다.", "Download failed."))); return
                }
                finish(Self.stage(zip: file, expected: expected, version: release.version, reference: reference))
            }.resume()
        }.resume()
    }

    /// Runs off the main thread: checksum, unzip, and signature checks.
    private static func stage(zip: URL, expected: String, version: AppVersion, reference: URL) -> Outcome {
        let fileManager = FileManager.default
        let work = fileManager.temporaryDirectory.appendingPathComponent("ScreenTap-update-\(UUID().uuidString)")
        func failure(_ message: String) -> Outcome { try? fileManager.removeItem(at: work); return .failure(message) }
        do { try fileManager.createDirectory(at: work, withIntermediateDirectories: true) }
        catch { return .failure(error.localizedDescription) }
        guard let data = try? Data(contentsOf: zip) else { return failure(L.text("내려받은 파일을 읽지 못했습니다.", "Could not read the download.")) }
        let digest = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest == expected else { return failure(L.text("체크섬이 일치하지 않습니다.", "Checksum mismatch.")) }

        let unzip = Process()
        unzip.executableURL = URL(fileURLWithPath: "/usr/bin/ditto")
        unzip.arguments = ["-x", "-k", zip.path, work.path]
        do { try unzip.run(); unzip.waitUntilExit() } catch { return failure(error.localizedDescription) }
        let app = work.appendingPathComponent("ScreenTap.app")
        guard unzip.terminationStatus == 0, fileManager.fileExists(atPath: app.path) else {
            return failure(L.text("압축을 풀지 못했습니다.", "Could not unpack the update."))
        }
        guard let bundle = Bundle(url: app),
              bundle.bundleIdentifier == Bundle.main.bundleIdentifier,
              let newVersion = AppVersion(bundle.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""),
              !(newVersion < version) else {
            return failure(L.text("내려받은 앱이 ScreenTap \(version)이 아닙니다.", "The download is not ScreenTap \(version)."))
        }

        var newCode: SecStaticCode?
        guard SecStaticCodeCreateWithPath(app as CFURL, [], &newCode) == errSecSuccess, let newCode,
              SecStaticCodeCheckValidity(newCode, SecCSFlags(rawValue: kSecCSCheckNestedCode | kSecCSStrictValidate), nil) == errSecSuccess else {
            return failure(L.text("내려받은 앱의 서명이 올바르지 않습니다.", "The downloaded app's signature is not valid."))
        }
        // Same designated requirement as the running app ⇒ macOS keeps its permissions.
        var ownCode: SecStaticCode?, ownRequirement: SecRequirement?
        var sameIdentity = false
        if SecStaticCodeCreateWithPath(reference as CFURL, [], &ownCode) == errSecSuccess, let ownCode,
           SecCodeCopyDesignatedRequirement(ownCode, [], &ownRequirement) == errSecSuccess, let ownRequirement {
            sameIdentity = SecStaticCodeCheckValidity(newCode, [], ownRequirement) == errSecSuccess
        }
        return .success(Staged(app: app, workDirectory: work, sameIdentity: sameIdentity))
    }

    /// Starts a detached shell helper: wait for this process to exit, swap the bundle
    /// (restoring the old one if the copy fails), then open the app at the same path.
    private func launchSwap(newApp: URL, destination: URL, workDirectory: URL) -> Bool {
        let script = """
        pid="$1"; new="$2"; dest="$3"; work="$4"
        i=0
        while kill -0 "$pid" 2>/dev/null; do
          i=$((i+1)); [ "$i" -gt 300 ] && exit 1
          sleep 0.1
        done
        backup="$dest.previous"
        rm -rf "$backup"
        if mv "$dest" "$backup"; then
          if ditto "$new" "$dest"; then rm -rf "$backup"
          else rm -rf "$dest"; mv "$backup" "$dest"; fi
        fi
        xattr -dr com.apple.quarantine "$dest" 2>/dev/null
        rm -rf "$work"
        open "$dest"
        """
        let helper = Process()
        helper.executableURL = URL(fileURLWithPath: "/bin/sh")
        helper.arguments = ["-c", script, "screentap-update", String(getpid()), newApp.path, destination.path, workDirectory.path]
        helper.standardInput = FileHandle.nullDevice
        helper.standardOutput = FileHandle.nullDevice
        helper.standardError = FileHandle.nullDevice
        do { try helper.run(); return true } catch { return false }
    }

    private func fail(_ message: String, _ release: ReleaseInfo) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert()
        alert.messageText = L.text("업데이트하지 못했습니다", "Update failed")
        alert.informativeText = message
        alert.addButton(withTitle: L.text("릴리스 페이지 열기", "Open release page"))
        alert.addButton(withTitle: L.text("닫기", "Close"))
        if alert.runModal() == .alertFirstButtonReturn { NSWorkspace.shared.open(URL(string: release.pageURL) ?? Self.releasesPage) }
    }

    private func alert(_ title: String, _ message: String) {
        NSApp.activate(ignoringOtherApps: true)
        let alert = NSAlert(); alert.messageText = title; alert.informativeText = message
        alert.runModal()
    }
}
