// SPDX-License-Identifier: GPL-2.0-or-later
import Foundation

/// The three reference demos the C engine records from scripted input (design doc D-13, T4.8).
///
/// `Reference/verify_replay.py` (run by `Scripts/parity.sh`) records them into `Reference/build/demos` and pins
/// their record counts and digests in `Reference/demos/pins.tsv`; the demos are never committed, since they are
/// made from the retail data. These tests play them through the Swift client.
public enum ReferenceDemos {
    public static let reference = URL(filePath: #filePath).deletingLastPathComponent()
        .appending(path: "../../../Reference").standardizedFileURL
    public static let folder = reference.appending(path: "build/demos")

    /// The recording of `demo`.
    public static func data(_ demo: String) throws -> Data {
        try Data(contentsOf: folder.appending(path: "\(demo).dem"))
    }

    /// `demo` → (records, SHA-256) from the pins file.
    public static let pins: [String: (records: Int, digest: String)] = {
        guard let text = try? String(contentsOf: reference.appending(path: "demos/pins.tsv"), encoding: .utf8) else {
            return [:]
        }
        var pins: [String: (Int, String)] = [:]
        for line in text.split(separator: "\n").dropFirst() {
            let fields = line.split(separator: "\t").map(String.init)
            guard fields.count == 4, let records = Int(fields[1]) else { continue }
            pins[fields[0]] = (records, fields[3])
        }
        return pins
    }()

    public static var isAvailable: Bool {
        RetailData.isAvailable
            && pins.keys.allSatisfy { FileManager.default.fileExists(atPath: folder.appending(path: "\($0).dem").path) }
            && !pins.isEmpty
    }
}
