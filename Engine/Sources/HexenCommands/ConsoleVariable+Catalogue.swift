// SPDX-License-Identifier: GPL-2.0-or-later
// The order is HeXen II's `Host_Init`, as the reference capture `variables.tsv` lists it (newest first there).
// The Win32 drivers' own variables (VID_WIN.C, IN_WIN.C, SYS_WIN.C) belong to the Mac drivers that replace them.

extension ConsoleVariable {
    /// Every variable HeXen II's engine core registers, in registration order.
    public static let hexenCatalogue: [ConsoleVariable] = [
        stereoSeparation, stereoYaw, centerMoveDistance, centerSpeed, centerRollSpeed, idleYawCycle, idleRollCycle,
        idlePitchCycle, idleYawLevel, idleRollLevel, idlePitchLevel, idleScale, crosshair, viewOffsetX, viewOffsetY,
        viewOffsetZ, rollSpeed, rollAngle, bobAmount, bobCycle, bobUp, damageKickTime, damageKickRoll,
        damageKickPitch, gamma, chaseBack, chaseUp, chaseRight, chaseCamera, registered, originalEquipment,
        commandLine, gameDirectory, quake2Features, hostFrameRate, hostSpeeds, dedicatedTickInterval, serverProfile,
        fragLimit, timeLimit, teamplay, sameLevel, noExit, skill, developer, deathmatch, randomClass, cooperative,
        pausable, adaptiveTick, temporary1, notifyTime, originalMissionMenu, noMonsters, gameConfiguration, scratch1,
        scratch2, scratch3, scratch4, savedGameConfiguration, saved1, saved2, saved3, saved4,
        maximumTemporaryEntities, messageTimeout, hostName, serialPort, serialInterrupt, serialBaudRate, serialModem,
        modemDialType, modemClear, modemInitialization, modemHangUp, allowMultipleConnections, maximumVelocity,
        gravity, friction, edgeFriction, stopSpeed, maximumSpeed, acceleration, idealPitchScale, idealRollScale, aim,
        noStep, walkPitch, flyPitch, soundDistance, updatePlayers, updateMonsters, updateMissiles, updateOthers,
        effectScale, effectMaximumSize, fieldOfView, viewSize, consoleSpeed, showRAMIcon, showTurtleIcon,
        showPauseIcon, centerPrintTime, centerPrintSpeed, drawOrder, renderSpeeds, timeGraph, graphHeight, drawFlat,
        ambientLight, clearColor, waterWarp, fullBright, drawEntities, drawViewModel, modelStatistics, drawSpeeds,
        reportSurfaceOverflow, maximumSurfaces, surfaceCount, reportEdgeOverflow, maximumEdges, edgeCount,
        modelTranslucencyBase, modelTranslucencyAdjust, modelMipScale, wholeFrame, translucentWater, leakColor,
        snowFlurry, snowActive, subdivide16, mipCap, mipScale, precacheSounds, noSound, soundVolume, loadSoundsAs8Bit,
        musicVolume, musicType, musicBuffer, ambientLevel, ambientFade, noExtraSoundUpdate, showSounds, mixAhead,
        deathmatchMode, barSpeed, statusBarTemporary, playerName, playerColor, playerClass, upSpeed, forwardSpeed,
        backSpeed, sideSpeed, runSpeedFactor, yawSpeed, pitchSpeed, runTurnFactor, showNetwork, noInterpolation,
        lookSpring, lookStrafe, sensitivity, mousePitch, mouseYaw, mouseForward, mouseSide, prettyLights,
    ]
}
