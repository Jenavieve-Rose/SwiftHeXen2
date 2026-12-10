// SPDX-License-Identifier: GPL-2.0-or-later
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// The finished screens of the reference demos at the checkpoint frames, console and centre print included.
///
/// The expected values are SHA-256 digests of the screens HeXen II itself drew (`Reference/capture_frame.c`,
/// `demo-NNN.idx`), so equal digests mean 0 differing indices without committing game pixels.
/// `Reference/verify_frames.py` makes the same comparison stage by stage against a fresh C run. Frames 230, 1000
/// and 1700 of crusader-village1 show translucent water, particles and the centre print (design doc D-23, D-27).
@Suite(
    "Retail demo checkpoints", .tags(.retailData, .parity), .enabled(if: ReferenceDemos.isAvailable),
    .serialized)
struct RetailCheckpointTests {
    static let referenceDigests: [String: [Int: String]] = [
        "paladin-demo1": [
            32: "6ed620c2b3fbc7cb98c2aa5cea1b8b4672621baac894cc646b055544ceb347bc",
            128: "3ea8fff48f21e1636ee8b9f4ef0a2f902f6b78d71d701a109b6c442c7d101587",
            256: "4cd2c09b8395889373487a6bd50ac841f593c1f4858445fae69bdc2123dd4d9e",
        ],
        "crusader-village1": [
            32: "75120dcf4e5b33ea07e1baa7eb608bec64c4b2d7986e257e020c68c2405a9286",
            128: "4c4691827f6623ec57f629992dde416be6c62f69d9899d8138ff51b3995342ca",
            230: "73d094dfadd81d96cca6fe350ec27d1681a4d6dce979a5d549b33a6323f3166a",
            256: "afc90452d39d3780e2c8bf8864237a2a698d6e280d335e54722b8b6e901bf7be",
            1000: "319c222478adc838038a196086c53a6b9688bc033a785e2572013ee41ce9509a",
            1700: "94906ca41d91dddc1de37d766378f2e300c7066e79435981775ed260c516642a",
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
