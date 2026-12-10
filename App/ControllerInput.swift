// SPDX-License-Identifier: GPL-2.0-or-later
// Stands in for the joystick code of Raven's HeXen II IN_WIN.C (IN_Commands: buttons as K_JOY1 on and K_AUX keys;
// IN_JoyMove: an axis turns the view). Every button becomes a key the player can bind (`ControllerLayout`); the
// right stick looks around as the mouse does.
import GameController
import HexenCommands
import HexenHost

/// Reads the first extended gamepad once a frame: buttons that went down or up as keys, the right stick as motion.
@MainActor
final class ControllerInput {
    /// A control and the key it acts as. In a menu or the console, `menuKey` stands in for it, so the pad
    /// can work the menus (A is Enter, B is Escape).
    private struct Control {
        let key: Key
        var menuKey: Key?
        let isPressed: (GCExtendedGamepad) -> Bool
    }

    private static let threshold: Float = 0.5
    /// How far a fully tilted right stick turns per second, in mouse points at `sensitivity 1`.
    static let lookSpeed = 1200.0

    private static let controls: [Control] = [
        Control(key: ControllerLayout.jump, menuKey: .enter) { $0.buttonA.isPressed },
        Control(key: ControllerLayout.crouch, menuKey: .escape) { $0.buttonB.isPressed },
        Control(key: ControllerLayout.useItem) { $0.buttonX.isPressed },
        Control(key: ControllerLayout.nextWeapon) { $0.buttonY.isPressed },
        Control(key: ControllerLayout.inventoryLeft) { $0.leftShoulder.isPressed },
        Control(key: ControllerLayout.inventoryRight) { $0.rightShoulder.isPressed },
        Control(key: ControllerLayout.information) { $0.leftTrigger.isPressed },
        Control(key: ControllerLayout.attack) { $0.rightTrigger.isPressed },
        // The menu button is Escape, which can never be bound: it opens and closes the menus.
        Control(key: .escape, menuKey: .escape) { $0.buttonMenu.isPressed },
        Control(key: ControllerLayout.options) { $0.buttonOptions?.isPressed == true },
        Control(key: ControllerLayout.leftStickClick) { $0.leftThumbstickButton?.isPressed == true },
        Control(key: ControllerLayout.rightStickClick) { $0.rightThumbstickButton?.isPressed == true },
        Control(key: ControllerLayout.stickForward) { $0.leftThumbstick.yAxis.value > threshold },
        Control(key: ControllerLayout.stickRight) { $0.leftThumbstick.xAxis.value > threshold },
        Control(key: ControllerLayout.stickBack) { $0.leftThumbstick.yAxis.value < -threshold },
        Control(key: ControllerLayout.stickLeft) { $0.leftThumbstick.xAxis.value < -threshold },
        // The pad's cross is the arrow keys: menus move with it, and default.cfg walks and turns with it.
        Control(key: .upArrow) { $0.dpad.up.isPressed },
        Control(key: .rightArrow) { $0.dpad.right.isPressed },
        Control(key: .downArrow) { $0.dpad.down.isPressed },
        Control(key: .leftArrow) { $0.dpad.left.isPressed },
    ]

    /// The key each held control went down as, so its release matches even if the destination changed.
    private var held: [Int: Key] = [:]

    /// Whether an extended gamepad is connected.
    static var isConnected: Bool {
        GCController.controllers().contains { $0.extendedGamepad != nil }
    }

    /// The input since the last poll. A controller that goes away releases everything it held.
    func poll(destination: KeyDestination, frameTime: Double) -> [InputEvent] {
        let pad =
            GCController.current?.extendedGamepad ?? GCController.controllers().lazy.compactMap(\.extendedGamepad).first
        var events: [InputEvent] = []
        for (index, control) in Self.controls.enumerated() {
            let isDown = pad.map(control.isPressed) ?? false
            if isDown, held[index] == nil {
                let key = destination == .game ? control.key : control.menuKey ?? control.key
                held[index] = key
                events.append(.key(KeyEvent(key: key, isPressed: true)))
            } else if !isDown, let key = held.removeValue(forKey: index) {
                events.append(.key(KeyEvent(key: key, isPressed: false)))
            }
        }
        if let pad, destination == .game, let motion = Self.look(pad.rightThumbstick, frameTime: frameTime) {
            events.append(.pointerMotion(motion))
        }
        return events
    }

    /// The right stick as pointer motion: right turns right, up looks up (the pointer's y grows downwards).
    private static func look(_ stick: GCControllerDirectionPad, frameTime: Double) -> SIMD2<Double>? {
        let tilt = SIMD2(Double(stick.xAxis.value), Double(-stick.yAxis.value))
        let deadZone = 0.15
        guard abs(tilt.x) > deadZone || abs(tilt.y) > deadZone else { return nil }
        return tilt * lookSpeed * frameTime
    }

    /// Focus is gone: forget what was held, as the host releases every key itself.
    func reset() {
        held.removeAll()
    }
}
