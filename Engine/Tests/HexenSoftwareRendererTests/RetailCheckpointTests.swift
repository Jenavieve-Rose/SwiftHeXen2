// SPDX-License-Identifier: GPL-2.0-or-later
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// The finished screens of the reference demos at the checkpoint frames, console and centre print included.
///
/// The expected values are SHA-256 digests of the screens HeXen II itself drew (`Reference/capture_frame.c`,
/// `demo-NNN.idx`), so equal digests mean 0 differing indices without committing game pixels.
/// `Reference/verify_frames.py` makes the same comparison stage by stage against a fresh C run. Frames 230, 700
/// and 900 of crusader-village1 show translucent water, particles and the centre print (design doc D-23).
@Suite(
    "Retail demo checkpoints", .tags(.retailData, .parity), .enabled(if: ReferenceDemos.isAvailable),
    .serialized)
struct RetailCheckpointTests {
    static let referenceDigests: [String: [Int: String]] = [
        "paladin-demo1": [
            32: "6ed620c2b3fbc7cb98c2aa5cea1b8b4672621baac894cc646b055544ceb347bc",
            128: "633bf8d4dca62674a3ac0578c65deb37048029dab7be080e40ca3f0a6bc9092b",
            256: "97309b1ef5227eb3c00bb8544fcf4615731c3b68563439a0fa1aa4495ff5306c",
        ],
        "crusader-village1": [
            32: "75120dcf4e5b33ea07e1baa7eb608bec64c4b2d7986e257e020c68c2405a9286",
            128: "987157da8e60dec23d47fa6c0a5d5fa366ffd4ca6ce1272a9489864758ff1a8a",
            230: "7a87180aaf22b2a43aa5af3a6cd51d4c1df28f237305708ec3a1cef06f5d33a9",
            256: "0e7498f63e94d07dabbcc27921c97bf1d2c4d0a5cf187bd819c94f6d91f1976e",
            700: "7f7e95c3f78679ec28a23dd96a3ceb7208d44bf795ec37601cebcfe7207255c1",
            900: "c2dabef2657d1077843fd6abc2db1b34fb95e4418a69a953fa5dd0e4994a0fbe",
        ],
        "paladin-rider1a": [
            32: "cf85479ca3d6e543644203a08734e6804f06e27008a5557b4ee22d9fbd9bed47",
            128: "3fbf84a96a6ff55b1aac2e956f5ed7f25d05217a7343938f9972643302a67993",
            256: "0b89b7a81427764a381716e10281cf17008598944e3ad68b9f2151b18b80a150",
        ],
    ]

    @Test(
        "T5.5: the 12 checkpoint screens match HeXen II's in every index",
        arguments: ["paladin-demo1", "crusader-village1", "paladin-rider1a"])
    func checkpoints(demo: String) throws {
        let screens = try ReferenceScreens()
        let renderer = try screens.renderer()
        let expected = try #require(Self.referenceDigests[demo])
        var digests: [Int: String] = [:]
        try screens.play(demo, through: try #require(expected.keys.max()), renderer: renderer) { number in
            guard expected[number] != nil else { return }
            digests[number] = ReferenceScreens.digest(renderer.framebuffer.pixels)
        }
        #expect(digests == expected)
    }
}
