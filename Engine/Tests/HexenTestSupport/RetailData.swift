// SPDX-License-Identifier: GPL-2.0-or-later
import CryptoKit
import Foundation

/// Finds the retail HeXen II data used by tests tagged `.retailData`.
///
/// Set `SWIFTHEXEN2_DATA` to a `data1` directory, or keep the data in `GameData/data1` (or plain
/// `data1`) beside the project. Tests use `RetailData.isAvailable` with `.enabled(if:)` so they skip
/// cleanly. The mission pack is the `portals` folder beside `data1`.
public enum RetailData {
    public static let environmentKey = "SWIFTHEXEN2_DATA"

    /// The original game patched to v1.11. Demo or unpatched packs are rejected so counts stay exact.
    public static let expectedDigests = [
        "pak0.pak": "57936acc4cd9abed7acb480dd9c6d59c7c98e96e4eca4e2d04f390d2dfa5ffde",
        "pak1.pak": "6940cc03dc731f9c19f4e8a21259d7f191bd60a7487b50ceed3f8268e0d32a56",
        // Portal of Praevus, in the `portals` folder.
        "pak3.pak": "f5f53e360d49af9d7f8bd3b136a0ebab70e9ddcace13cf8aa5e182d986a0a48c",
    ]

    /// Folders, relative to an enclosing folder, where the project search looks for `data1`.
    public static let searchedLocations = ["GameData/data1", "data1"]

    /// The `data1` directory, or `nil` when no copy can be found.
    public static let directory: URL? = locateDirectory(
        environment: ProcessInfo.processInfo.environment,
        searchingUpwardFrom: URL(filePath: #filePath).deletingLastPathComponent()
    )

    public static var isAvailable: Bool { directory != nil }

    public static func file(_ name: String) -> URL? {
        directory?.appending(path: name)
    }

    /// The string table for the located data: the player's own, or the source release's (design doc D-3).
    public static let stringTable: StringTableSource? = directory.flatMap {
        locateStringTable(dataDirectory: $0, searchingUpwardFrom: URL(filePath: #filePath).deletingLastPathComponent())
    }

    /// The mission pack's `portals` folder beside `data1`, or `nil` when it holds no `pak3.pak`.
    public static let missionPackDirectory: URL? = directory.flatMap(locateMissionPack(besideDataDirectory:))

    /// Whether the mission pack's data is present (tests tagged `.missionPackData`).
    public static var hasMissionPack: Bool { missionPackDirectory != nil }

    /// Whether a pack file in the located data matches the retail release byte for byte.
    public static func hasExpectedDigest(_ name: String) throws -> Bool {
        guard let directory else { return false }
        return try hasExpectedDigest(name, in: directory)
    }

    /// Whether `name` inside `directory` matches the retail release byte for byte.
    /// Names are compared case-insensitively, as retail installs often ship `PAK0.PAK`.
    public static func hasExpectedDigest(_ name: String, in directory: URL) throws -> Bool {
        guard let expected = expectedDigests[name.lowercased()] else { return false }
        let url = directory.appending(path: name)
        guard FileManager.default.fileExists(atPath: url.path) else { return false }
        let digest = SHA256.hash(data: try Data(contentsOf: url, options: .mappedIfSafe))
        return digest.map { String(format: "%02x", $0) }.joined() == expected
    }

    /// The configured directory when `SWIFTHEXEN2_DATA` is set, otherwise the first of
    /// `searchedLocations` holding `pak0.pak`, found walking up from `start`. A configured directory
    /// without `pak0.pak` yields `nil` rather than falling back, so a typo never tests other data.
    public static func locateDirectory(environment: [String: String], searchingUpwardFrom start: URL) -> URL? {
        if let configured = environment[environmentKey], !configured.isEmpty {
            let url = URL(filePath: configured, directoryHint: .isDirectory)
            return containsPackFiles(url) ? url : nil
        }
        return firstAncestor(of: start) { folder in
            searchedLocations
                .map { folder.appending(path: $0, directoryHint: .isDirectory) }
                .first(where: containsPackFiles)
        }
    }

    /// The folder named `portals` (in any capitalisation) beside `dataDirectory`, when it holds `pak3.pak`.
    public static func locateMissionPack(besideDataDirectory dataDirectory: URL) -> URL? {
        let install = dataDirectory.deletingLastPathComponent()
        guard let folder = file(namedIgnoringCase: "portals", in: install) else { return nil }
        return file(namedIgnoringCase: "pak3.pak", in: folder) == nil ? nil : folder
    }

    /// The player's `strings.txt` in `dataDirectory` when it exists; otherwise the copy in Raven's
    /// source release, found walking up from `start`. Retail ships the file loose, never in a pack.
    public static func locateStringTable(
        dataDirectory: URL, searchingUpwardFrom start: URL
    ) -> StringTableSource? {
        if let own = file(namedIgnoringCase: "strings.txt", in: dataDirectory) {
            return .playersCopy(own)
        }
        return firstAncestor(of: start) { folder in
            let portals = folder.appending(path: "hexen2/H2MP/Portals", directoryHint: .isDirectory)
            return file(namedIgnoringCase: "strings.txt", in: portals).map(StringTableSource.sourceRelease)
        }
    }

    private static func containsPackFiles(_ directory: URL) -> Bool {
        file(namedIgnoringCase: "pak0.pak", in: directory) != nil
    }

    /// The first non-`nil` result of `find`, trying `start` and then each enclosing folder.
    private static func firstAncestor<Found>(of start: URL, where find: (URL) -> Found?) -> Found? {
        var folder = start
        while folder.pathComponents.count > 1 {
            if let found = find(folder) { return found }
            folder.deleteLastPathComponent()
        }
        return nil
    }

    private static func file(namedIgnoringCase name: String, in directory: URL) -> URL? {
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        return names.first { $0.lowercased() == name }.map { directory.appending(path: $0) }
    }
}

/// Where a string table was found. Tests report which one they ran against.
public enum StringTableSource: Equatable, Sendable {
    /// `strings.txt` from the player's own `data1`.
    case playersCopy(URL)
    /// `Portals/Strings.txt` from Raven's source release, used until the player adds their own.
    case sourceRelease(URL)

    public var url: URL {
        switch self {
        case .playersCopy(let url), .sourceRelease(let url): url
        }
    }
}
