// SPDX-License-Identifier: GPL-2.0-or-later
import HexenTestSupport
import Testing

@testable import HexenSoftwareRenderer

/// The finished screens of the reference demos at the checkpoint frames: status bar, console and centre print
/// included.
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
            32: "4e4fb0981af204520289991196e0cc636a83652f68353324408417264c084458",
            128: "a723b1d65dc4193cf91e7fd006fa0797c09f7aa2cf8325b202060484ee3e4836",
            256: "be5b84aa600e304acee889f59056d2560291b5dd8abe92ffbb37b6367acde928",
        ],
        "crusader-village1": [
            32: "1cb8c24651648a7b2b1b0907d38835b2634d74ef33d357eebf28c50f9b6e7f7d",
            128: "342895811e2be2fdd04c7a79749c41959b315dda14fa8343125a565140a59c4a",
            230: "4b3f54ed3d5e25c47cfc93717938e8a8f799ed0fe2f0ae1bf6241928fd07d4be",
            256: "22a28561c3e99b6ab89a09f5445b452295355454a3fc37ef7430051088c8738f",
            1000: "25d41f846dae49694f1cb19734f21e77f38efcc21110fcfadccdcb2b12b8a5f0",
            1700: "a1d38e5ce01b2aaad90ad6797d90b121bb34e02372903d711815e5ffda134099",
        ],
        "paladin-rider1a": [
            32: "7818b087d1b2f1c136a4f0995b61f8e95c9f13a9d3e7e63bd89d67f75e2115d6",
            128: "6f04ba1229484cebf6cc5ea6bd0ae109c996d279a2bddcbf8c92789bcd42200d",
            256: "60ebfa9b81995c04155f95122ec9b14c34278311c7f55e82393afc245475d92b",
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
