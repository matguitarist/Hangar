import AppKit
import ControllerKit
import GameController
import HangarKit
import Observation

/// Game controllers (S-029): an Xbox, PlayStation or Switch pad drives couch mode while Hangar is in front.
/// Reads the pad 60 times a second only while one is connected and Hangar is the active app.
@Observable
final class ControllerCenter {
    /// The connected pads, for the one in use's name, buttons and battery. Presses are read here, not there.
    let monitor = ControllerMonitor.forApp(defaults: nil)
    /// "Controller connected", shown for a moment.
    private(set) var justConnected = false

    @ObservationIgnored private var mapper = GamepadMapper()
    @ObservationIgnored private var timer: Timer?
    @ObservationIgnored private var observers: [NSObjectProtocol] = []
    @ObservationIgnored var onEvent: (GamepadEvent) -> Void = { _ in }

    func start() {
        let center = NotificationCenter.default
        observers = [
            center.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.connected(announce: true) }
            },
            center.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated { self?.connected(announce: false) }
            },
        ]
        GCController.startWirelessControllerDiscovery {}
        connected(announce: false)
    }

    /// The inputs couch mode reads on one controller, found once per controller.
    struct Buttons {
        let controller: GCController
        let play, back, details: GCControllerButtonInput?

        /// Where its own console puts them: A plays on every pad, at the bottom on Xbox, on the right on Switch.
        init(_ controller: GCController) {
            let layout = ButtonLayout.native(for: .detect(name: controller.vendorName, category: controller.productCategory))
            let inputs = ControllerButton.inputs(of: controller)
            func input(_ button: ControllerButton) -> GCControllerButtonInput? { inputs.first { $0.button == button }?.input }
            self.controller = controller
            play = input(layout.confirm)
            back = input(layout.back)
            details = input(.top)
        }
    }
    @ObservationIgnored private var buttons: Buttons?

    private var pad: GCExtendedGamepad? {
        GCController.current?.extendedGamepad ?? GCController.controllers().lazy.compactMap(\.extendedGamepad).first
    }

    private func connected(announce: Bool) {
        guard let pad else {
            timer?.invalidate()
            timer = nil
            buttons = nil
            return
        }
        if announce {
            justConnected = true
            Store.log.post(.info, "Controller connected: \(pad.controller?.vendorName ?? "")", source: "Couch")
            Task { try? await Task.sleep(for: .seconds(2.5)); justConnected = false }
        }
        if timer == nil {
            timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 60, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.poll() }
            }
        }
    }

    private func poll() {
        guard NSApp.isActive, let pad, let controller = pad.controller else { return }
        let buttons = buttons.flatMap { $0.controller === controller ? $0 : nil } ?? Buttons(controller)
        self.buttons = buttons
        var state = GamepadState(stickX: pad.leftThumbstick.xAxis.value, stickY: pad.leftThumbstick.yAxis.value,
                                 a: buttons.play?.isPressed == true, b: buttons.back?.isPressed == true,
                                 y: buttons.details?.isPressed == true,
                                 menu: pad.buttonMenu.isPressed || pad.buttonHome?.isPressed == true)
        if pad.dpad.left.isPressed { state.dpad = .left }
        else if pad.dpad.right.isPressed { state.dpad = .right }
        else if pad.dpad.up.isPressed { state.dpad = .up }
        else if pad.dpad.down.isPressed { state.dpad = .down }
        for event in mapper.step(state, now: Date()) { onEvent(event) }
    }
}

extension AppModel {
    /// A controller's press, as couch mode reads it. The self-test sends these too.
    func gamepad(_ event: GamepadEvent) {
        switch event {
        case let .move(direction): couch(.move(direction))
        case .a: couch(.play)
        case .b: couch(.back)
        case .y: couch(.details)
        case .menu: couch(.menu)
        }
    }
}
