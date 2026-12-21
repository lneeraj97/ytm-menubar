// The Settings window: how dark or light the popup's glass is, and which glass.
// Saved in UserDefaults; the popup re-applies the look whenever they change.

import AppKit
import SwiftUI

enum Look {
    static let defaults = UserDefaults.standard

    static func register() {
        defaults.register(defaults: ["darkTint": 0.3, "lightTint": 0.0, "clearGlass": false])
    }

    /// A plain layer over the glass: plain glass reads mid-grey in dark mode, while the system
    /// Now Playing popup is near black. Glass's own tintColor is only a hint, so it can't go that dark.
    static var tint: NSColor {
        Colors.pair(light: .white.withAlphaComponent(defaults.double(forKey: "lightTint")),
                    dark: .black.withAlphaComponent(defaults.double(forKey: "darkTint")))
    }

    /// Sets the glass style on the view `glassBackground` made. Liquid Glass only.
    static func apply(to view: NSView?) {
        guard #available(macOS 26, *), let glass = view as? NSGlassEffectView else { return }
        glass.style = defaults.bool(forKey: "clearGlass") ? .clear : .regular
    }
}

/// Looks like a System Settings pane: grouped sections, sliders with their value beside them.
struct SettingsView: View {
    @AppStorage("darkTint") var darkTint = 0.3
    @AppStorage("lightTint") var lightTint = 0.0
    @AppStorage("clearGlass") var clearGlass = false

    var body: some View {
        VStack(spacing: 0) {
            Form {
                Section("Dark mode") { tintRow("Darkness", $darkTint) }
                Section("Light mode") { tintRow("Brightness", $lightTint) }
                Section {
                    Toggle("Clear glass", isOn: $clearGlass)
                } header: {
                    Text("Glass")
                } footer: {
                    Text("More see-through, so the desktop shows behind the popup.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .formStyle(.grouped)
            .scrollDisabled(true)

            HStack {
                Spacer()
                Button("Reset to Defaults") {
                    darkTint = 0.3
                    lightTint = 0
                    clearGlass = false
                }
            }
            .padding([.horizontal, .bottom], 20)
        }
        .frame(width: 400)
        .fixedSize()
    }

    func tintRow(_ title: String, _ value: Binding<Double>) -> some View {
        LabeledContent(title) {
            HStack(spacing: 10) {
                Slider(value: value, in: 0...0.9).frame(width: 180)
                Text("\(Int((value.wrappedValue * 100).rounded()))%")
                    .monospacedDigit().foregroundStyle(.secondary).frame(width: 36, alignment: .trailing)
            }
        }
    }
}

final class SettingsController {
    let window: NSWindow

    init() {
        let host = NSHostingController(rootView: SettingsView())
        host.sizingOptions = .preferredContentSize
        window = NSWindow(contentViewController: host)
        window.title = "Settings"
        window.styleMask = [.titled, .closable]
        window.isReleasedWhenClosed = false
    }

    /// Opens beside the popup so the popup stays in view while you drag.
    func show(beside popup: NSRect?) {
        if let popup {
            window.setFrameTopLeftPoint(NSPoint(x: popup.minX - window.frame.width - 12, y: popup.maxY))
        } else {
            window.center()
        }
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
