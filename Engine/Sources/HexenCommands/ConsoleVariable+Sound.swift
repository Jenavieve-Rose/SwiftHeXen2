// SPDX-License-Identifier: GPL-2.0-or-later
// Names and defaults follow Raven Software's HeXen II SND_DMA.C.

extension ConsoleVariable {
    public static let precacheSounds = ConsoleVariable("precache", defaultValue: "1")
    public static let noSound = ConsoleVariable("nosound", defaultValue: "0")
    public static let soundVolume = ConsoleVariable("volume", defaultValue: "0.7", isArchived: true)
    public static let loadSoundsAs8Bit = ConsoleVariable("loadas8bit", defaultValue: "0")
    public static let musicVolume = ConsoleVariable("bgmvolume", defaultValue: "1", isArchived: true)
    public static let musicType = ConsoleVariable("bgmtype", defaultValue: "cd", isArchived: true)
    public static let musicBuffer = ConsoleVariable("bgmbuffer", defaultValue: "4096")
    public static let ambientLevel = ConsoleVariable("ambient_level", defaultValue: "0.3")
    public static let ambientFade = ConsoleVariable("ambient_fade", defaultValue: "100")
    public static let noExtraSoundUpdate = ConsoleVariable("snd_noextraupdate", defaultValue: "0")
    public static let showSounds = ConsoleVariable("snd_show", defaultValue: "0")
    public static let mixAhead = ConsoleVariable("_snd_mixahead", defaultValue: "0.1", isArchived: true)
}
