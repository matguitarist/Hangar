import ControllerKit
import ControllerKitUI
import HangarKit
import SwiftUI

/// The bar at the bottom of couch mode: what each button or key does, named in words, not only glyphs.
/// With a controller connected, its own buttons (a cross on a DualSense, A on an Xbox pad) and its battery.
struct CouchHints: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: Space.xl) {
            if let controller = model.controllers.monitor.current {
                HStack(spacing: Space.sm) {
                    Image(systemName: "dpad").font(.title2)
                    Text("Move").font(.title3)
                }
                .accessibilityElement(children: .combine)
                ForEach(Self.controller(controller.family), id: \.label) { hint in
                    HStack(spacing: Space.sm) {
                        ControllerButtonIcon(hint.button, on: controller.family, height: Space.xl)
                        Text(hint.label).font(.title3)
                    }
                    .accessibilityElement(children: .combine)
                }
            } else {
                ForEach(Self.keyboard, id: \.label) { hint in
                    HStack(spacing: Space.sm) {
                        Text(hint.key)
                            .font(.callout.weight(.semibold).monospaced())
                            .padding(.horizontal, Space.sm)
                            .padding(.vertical, 2)
                            .background(.quaternary, in: .rect(cornerRadius: Radius.control / 2, style: .continuous))
                        Text(hint.label).font(.title3)
                    }
                    .accessibilityElement(children: .combine)
                }
            }
            Spacer()
            if let battery = model.controllers.monitor.current?.battery {
                ControllerBatteryView(battery).font(.title3)
            }
        }
        .foregroundStyle(.secondary)
    }

    struct Hint { let key: String; let label: String }
    struct PadHint { let button: ControllerButton; let label: String }

    /// The buttons ControllerCenter reads on this kind of controller.
    static func controller(_ family: ControllerFamily) -> [PadHint] {
        let layout = ButtonLayout.native(for: family)
        return [PadHint(button: layout.confirm, label: String(localized: "Play")),
                PadHint(button: .top, label: String(localized: "Details")),
                PadHint(button: layout.back, label: String(localized: "Back"))]
    }

    static var keyboard: [Hint] {
        [Hint(key: "←→↑↓", label: String(localized: "Move")),
         Hint(key: "↩", label: String(localized: "Play")),
         Hint(key: String(localized: "Space"), label: String(localized: "Details")),
         Hint(key: "esc", label: String(localized: "Back"))]
    }
}

/// "Controller connected", for a moment, over whatever Hangar shows.
struct ControllerToast: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        if model.controllers.justConnected {
            Label("Controller connected", systemImage: "gamecontroller.fill")
                .font(.headline)
                .padding(.horizontal, Space.lg)
                .padding(.vertical, Space.sm)
                .background(.regularMaterial, in: Capsule())
                .padding(.top, Space.lg)
                .transition(.move(edge: .top).combined(with: .opacity))
                .accessibilityAddTraits(.isStaticText)
        }
    }
}
