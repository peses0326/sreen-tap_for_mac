// SPDX-License-Identifier: MIT
// Copyright (c) 2026 peses0326
import Foundation

/// A dotted release version such as "0.3.1" or the tag "v0.3.1".
public struct AppVersion: Comparable, CustomStringConvertible {
    public let parts: [Int]
    public init?(_ text: String) {
        var text = text.trimmingCharacters(in: .whitespaces)
        if text.hasPrefix("v") || text.hasPrefix("V") { text.removeFirst() }
        let parts = text.split(separator: ".", omittingEmptySubsequences: false).map { Int($0) }
        guard !parts.isEmpty, parts.count <= 4, !parts.contains(where: { $0 == nil || $0! < 0 }) else { return nil }
        self.parts = parts.map { $0! }
    }
    public var description: String { parts.map(String.init).joined(separator: ".") }
    public static func < (a: AppVersion, b: AppVersion) -> Bool {
        for index in 0..<max(a.parts.count, b.parts.count) {
            let x = index < a.parts.count ? a.parts[index] : 0
            let y = index < b.parts.count ? b.parts[index] : 0
            if x != y { return x < y }
        }
        return false
    }
    public static func == (a: AppVersion, b: AppVersion) -> Bool { !(a < b) && !(b < a) }
}

/// What the update checker needs from GitHub's "latest release" response.
public struct ReleaseInfo: Equatable {
    public let version: AppVersion
    public let pageURL: String
    public let zipURL: String
    public let checksumsURL: String?
    public let notes: String

    public static let zipName = "ScreenTap-macOS-arm64.zip"

    /// Parses `GET /repos/{owner}/{repo}/releases/latest`. Drafts, prereleases and
    /// releases without the app ZIP are ignored.
    public init?(json: [String: Any]) {
        guard json["draft"] as? Bool != true, json["prerelease"] as? Bool != true,
              let tag = json["tag_name"] as? String, let version = AppVersion(tag),
              let page = json["html_url"] as? String,
              let assets = json["assets"] as? [[String: Any]] else { return nil }
        func url(_ name: String) -> String? {
            assets.first(where: { $0["name"] as? String == name })?["browser_download_url"] as? String
        }
        guard let zip = url(Self.zipName), zip.hasPrefix("https://") else { return nil }
        self.version = version; self.pageURL = page; self.zipURL = zip
        self.checksumsURL = url("SHA256SUMS")
        self.notes = json["body"] as? String ?? ""
    }

    public func isNewer(than current: AppVersion?) -> Bool {
        guard let current else { return false }
        return current < version
    }
}

/// Finds the expected hex SHA-256 for `file` in a `shasum -a 256` listing.
public func expectedChecksum(for file: String, in listing: String) -> String? {
    for line in listing.split(whereSeparator: \.isNewline) {
        let fields = line.split(separator: " ", omittingEmptySubsequences: true)
        guard fields.count >= 2 else { continue }
        var name = String(fields[fields.count - 1])
        if name.hasPrefix("*") { name.removeFirst() }
        if name == file || name.hasSuffix("/" + file) {
            let hash = fields[0].lowercased()
            if hash.count == 64, hash.allSatisfy({ $0.isHexDigit }) { return hash }
        }
    }
    return nil
}
