import SwiftUI
import AppKit
import GameController

// MARK: - Key Capture Monitor

final class KeyCaptureManager: ObservableObject {
    private var monitor: Any?

    func startCapturing(onCaptured: @escaping (UInt16) -> Void) {
        stopCapturing()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { event in
            if event.type == .keyDown {
                onCaptured(event.keyCode)
                return nil
            } else if event.type == .flagsChanged {
                // Only capture when a modifier is pressed down (not released)
                let flags = event.modifierFlags.intersection([.shift, .control, .option, .command])
                if !flags.isEmpty {
                    onCaptured(event.keyCode)
                    return nil
                }
            }
            return event
        }
    }

    func stopCapturing() {
        if let m = monitor {
            NSEvent.removeMonitor(m)
            monitor = nil
        }
    }

    deinit {
        stopCapturing()
    }
}

// MARK: - Main Content View

struct ContentView: View {
    @ObservedObject var engine: DS4Engine
    @StateObject private var keyCapture = KeyCaptureManager()
    @State private var showingAddProfile = false
    @State private var newProfileName = ""

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider()

            if !engine.isAccessibilityTrusted {
                accessibilityBanner
                Divider()
            }

            profileAndSettingsBar
            Divider()

            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(DS4Group.allCases) { group in
                        groupSection(group)
                    }
                }
                .padding(16)
            }

            Divider()
            footerBar
        }
        .frame(minWidth: 600, minHeight: 620)
        .onDisappear {
            cancelCapture()
        }
        .sheet(isPresented: $showingAddProfile) {
            VStack(spacing: 14) {
                Text("New Mapping Profile")
                    .font(.headline)
                TextField("Profile name (e.g. Elden Ring)", text: $newProfileName)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 260)
                HStack {
                    Button("Cancel") {
                        newProfileName = ""
                        showingAddProfile = false
                    }
                    Button("Create") {
                        engine.addNewProfile(name: newProfileName)
                        newProfileName = ""
                        showingAddProfile = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(20)
        }
    }

    // MARK: - Header

    private var headerBar: some View {
        HStack(spacing: 12) {
            Image(systemName: "gamecontroller.fill")
                .font(.system(size: 24))
                .foregroundColor(engine.connectedControllerName != nil ? .green : .secondary)

            VStack(alignment: .leading, spacing: 2) {
                Text("DS4Mac")
                    .font(.headline)
                HStack(spacing: 6) {
                    Circle()
                        .fill(engine.connectedControllerName != nil ? Color.green : Color.orange)
                        .frame(width: 8, height: 8)
                    Text(engine.connectedControllerName ?? "No Controller Detected — Connect DS4 via Bluetooth or USB")
                        .font(.subheadline)
                        .foregroundColor(.secondary)
                        .lineLimit(1)

                    if engine.connectedControllerName != nil {
                        batteryBadge
                    }
                }
            }

            Spacer()

            Toggle(isOn: Binding(
                get: { engine.isEnabled },
                set: { engine.isEnabled = $0; engine.refreshSnapshot() }
            )) {
                Text(engine.isEnabled ? "ON" : "PAUSED")
                    .font(.system(.subheadline, design: .rounded).bold())
                    .foregroundColor(engine.isEnabled ? .green : .secondary)
            }
            .toggleStyle(.switch)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 12)
        .background(Color(NSColor.windowBackgroundColor))
    }

    private var batteryBadge: some View {
        let pct = engine.batteryPercentage
        let state = engine.batteryState
        let isCharging = (state == .charging)
        let isFull = (state == .full)

        let iconName: String = {
            if isCharging { return "battery.100.bolt" }
            guard let p = pct else { return "battery.0" }
            if p >= 88 { return "battery.100" }
            if p >= 63 { return "battery.75" }
            if p >= 38 { return "battery.50" }
            if p >= 13 { return "battery.25" }
            return "battery.0"
        }()

        let tintColor: Color = {
            if isCharging || isFull { return .green }
            if let p = pct, p <= 20 { return .red }
            if let p = pct, p <= 40 { return .orange }
            return .green
        }()

        let labelText: String = {
            let pStr = pct.map { "\($0)%" } ?? "N/A"
            switch state {
            case .charging: return "\(pStr) Charging"
            case .full: return "\(pStr) Full"
            case .discharging: return "\(pStr) Not Charging"
            default: return pStr
            }
        }()

        return HStack(spacing: 4) {
            Image(systemName: iconName)
                .foregroundColor(tintColor)
                .font(.caption)
            Text(labelText)
                .font(.caption.weight(.medium))
                .foregroundColor(.primary)
        }
        .padding(.horizontal, 7)
        .padding(.vertical, 2)
        .background(
            Capsule()
                .fill(tintColor.opacity(0.14))
        )
        .overlay(
            Capsule()
                .stroke(tintColor.opacity(0.35), lineWidth: 0.8)
        )
    }

    // MARK: - Accessibility Banner

    private var accessibilityBanner: some View {
        HStack(spacing: 10) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundColor(.yellow)
                .font(.title3)
            VStack(alignment: .leading, spacing: 2) {
                Text("Accessibility Permission Required")
                    .font(.subheadline.bold())
                Text("Enable DS4KeyMapper in System Settings → Privacy & Security → Accessibility so it can send keyboard keys to games.")
                    .font(.caption)
                    .foregroundColor(.secondary)
            }
            Spacer()
            Button("Open Settings") {
                engine.requestAccessibilityPermission()
            }
            .buttonStyle(.borderedProminent)
            .controlSize(.small)
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color.yellow.opacity(0.12))
    }

    // MARK: - Profile & Settings Bar

    private var profileAndSettingsBar: some View {
        VStack(spacing: 10) {
            HStack(spacing: 8) {
                Text("Profile:")
                    .font(.subheadline.bold())

                Picker("", selection: Binding(
                    get: { engine.config.activeProfileID },
                    set: { engine.selectProfile(id: $0) }
                )) {
                    ForEach(engine.config.profiles) { prof in
                        Text(prof.name).tag(prof.id)
                    }
                }
                .labelsHidden()
                .frame(width: 210)

                Button {
                    showingAddProfile = true
                } label: {
                    Image(systemName: "plus")
                }
                .help("Create new profile")

                if engine.config.profiles.count > 1 {
                    Button {
                        engine.deleteActiveProfile()
                    } label: {
                        Image(systemName: "trash")
                    }
                    .help("Delete current profile")
                }

                Spacer()

                Menu("Presets") {
                    Button("Load Digimon World: Next Order Preset") {
                        engine.resetActiveToDigimonPreset()
                    }
                    Button("Load Digimon Story Cyber Sleuth Preset") {
                        engine.resetActiveToDigimonCyberSleuthPreset()
                    }
                    Button("Load Senran Kagura Burst Re:Newal Preset") {
                        engine.resetActiveToSenranKaguraPreset()
                    }
                    Button("Load Mitsurugi Kamui Hikae Preset") {
                        engine.resetActiveToMitsurugiPreset()
                    }
                    Button("Load fplay Preset") {
                        engine.resetActiveToFplayPreset()
                    }
                    Divider()
                    Button("Clear All Bindings", role: .destructive) {
                        engine.clearAllBindings()
                    }
                }
                .frame(width: 95)
            }

            HStack(spacing: 16) {
                Toggle("Only in Game / Wine", isOn: Binding(
                    get: { engine.config.onlyInGameApps },
                    set: { engine.setOnlyInGameApps($0) }
                ))
                .font(.caption)
                .help("When checked, keys are only sent while GameHub / Wine / Digimon / Senran Kagura is focused. Uncheck to work in any app.")

                Divider().frame(height: 14)

                HStack(spacing: 6) {
                    Text("Deadzone: \(Int(engine.activeProfile.deadzone * 100))%")
                        .font(.caption)
                        .foregroundColor(.secondary)
                        .frame(width: 88, alignment: .leading)
                    Slider(value: Binding(
                        get: { engine.activeProfile.deadzone },
                        set: {
                            var p = engine.activeProfile
                            p.deadzone = $0
                            engine.activeProfile = p
                        }
                    ), in: 0.10...0.60)
                    .frame(width: 100)
                }

                Spacer()

                HStack(spacing: 4) {
                    Text("L:(\(String(format: "%.1f", engine.leftStickXY.0)),\(String(format: "%.1f", engine.leftStickXY.1)))")
                    Text("R:(\(String(format: "%.1f", engine.rightStickXY.0)),\(String(format: "%.1f", engine.rightStickXY.1)))")
                }
                .font(.system(.caption2, design: .monospaced))
                .foregroundColor(.secondary)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .background(Color(NSColor.controlBackgroundColor).opacity(0.6))
    }

    // MARK: - Group Section

    @ViewBuilder
    private func groupSection(_ group: DS4Group) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(group.rawValue)
                    .font(.subheadline.bold())
                    .foregroundColor(.primary)

                if group == .rightStick {
                    Spacer()
                    Picker("", selection: Binding(
                        get: { engine.activeProfile.rightStickMode },
                        set: {
                            var p = engine.activeProfile
                            p.rightStickMode = $0
                            engine.activeProfile = p
                        }
                    )) {
                        ForEach(RightStickMode.allCases) { mode in
                            Text(mode.rawValue).tag(mode)
                        }
                    }
                    .pickerStyle(.segmented)
                    .frame(width: 210)
                }
            }

            if group == .rightStick && engine.activeProfile.rightStickMode == .mouse {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Mouse Sensitivity: \(Int(engine.activeProfile.mouseSensitivity))")
                            .font(.caption)
                            .frame(width: 135, alignment: .leading)
                        Slider(value: Binding(
                            get: { engine.activeProfile.mouseSensitivity },
                            set: {
                                var p = engine.activeProfile
                                p.mouseSensitivity = $0
                                engine.activeProfile = p
                            }
                        ), in: 3...35)
                    }
                    Toggle("Invert Y Axis", isOn: Binding(
                        get: { engine.activeProfile.invertMouseY },
                        set: {
                            var p = engine.activeProfile
                            p.invertMouseY = $0
                            engine.activeProfile = p
                        }
                    ))
                    .font(.caption)
                }
                .padding(10)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(NSColor.controlBackgroundColor)))
            } else {
                LazyVGrid(columns: [GridItem(.flexible(), spacing: 10), GridItem(.flexible(), spacing: 10)], spacing: 6) {
                    ForEach(group.inputs) { input in
                        bindingRow(for: input)
                    }
                }
            }
        }
    }

    // MARK: - Single Button Row

    private func bindingRow(for input: DS4Input) -> some View {
        let isPressed = engine.activeInputs.contains(input)
        let isCapturing = (engine.capturingInput == input)
        let binding = engine.activeProfile.binding(for: input)

        return HStack(spacing: 8) {
            Circle()
                .fill(isPressed ? Color.green : Color.gray.opacity(0.3))
                .frame(width: 9, height: 9)

            Text(input.label)
                .font(.system(.callout))
                .lineLimit(1)

            Spacer(minLength: 4)

            Button {
                if isCapturing {
                    cancelCapture()
                } else {
                    startCapture(for: input)
                }
            } label: {
                Text(isCapturing ? "Press any key…" : binding.displayName)
                    .font(.system(.caption, design: .monospaced).weight(isCapturing ? .bold : .medium))
                    .frame(minWidth: 92)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 6)
                            .fill(isCapturing ? Color.accentColor.opacity(0.25) : (binding.isMapped ? Color.primary.opacity(0.08) : Color.clear))
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: 6)
                            .stroke(isCapturing ? Color.accentColor : Color.gray.opacity(0.3), lineWidth: isCapturing ? 1.5 : 1)
                    )
            }
            .buttonStyle(.plain)

            Menu {
                Button("Press Keyboard Key…") {
                    startCapture(for: input)
                }
                Divider()
                Button("Mouse Left Click") {
                    cancelCapture()
                    engine.setBinding(.mouseLeft, for: input)
                }
                Button("Mouse Right Click") {
                    cancelCapture()
                    engine.setBinding(.mouseRight, for: input)
                }
                Button("Mouse Middle Click") {
                    cancelCapture()
                    engine.setBinding(.mouseMiddle, for: input)
                }
                Button("Scroll Up") {
                    cancelCapture()
                    engine.setBinding(.scrollUp, for: input)
                }
                Button("Scroll Down") {
                    cancelCapture()
                    engine.setBinding(.scrollDown, for: input)
                }
                Divider()
                Button("Clear (Unmap)", role: .destructive) {
                    cancelCapture()
                    engine.setBinding(.none, for: input)
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .foregroundColor(.secondary)
            }
            .menuStyle(.borderlessButton)
            .frame(width: 20)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 6)
        .background(
            RoundedRectangle(cornerRadius: 8)
                .fill(isPressed ? Color.green.opacity(0.14) : Color(NSColor.controlBackgroundColor))
        )
    }

    // MARK: - Footer

    private var footerBar: some View {
        HStack {
            if let cap = engine.capturingInput {
                Text("Listening for key for \(cap.label)… Press any keyboard key (Shift/Ctrl/Arrows/Letters work!)")
                    .font(.caption.bold())
                    .foregroundColor(.accentColor)
                Spacer()
                Button("Cancel") {
                    cancelCapture()
                }
                .controlSize(.small)
            } else {
                Text("Click any key box to remap it. Switch to your game window and play — keys pause automatically while this window is focused.")
                    .font(.caption)
                    .foregroundColor(.secondary)
                Spacer()
                Button("Refresh DS4") {
                    engine.refreshControllers()
                }
                .controlSize(.small)
            }
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 8)
    }

    // MARK: - Capture Actions

    private func startCapture(for input: DS4Input) {
        engine.capturingInput = input
        engine.refreshSnapshot()
        keyCapture.startCapturing { keyCode in
            DispatchQueue.main.async {
                engine.setBinding(.key(keyCode), for: input)
                cancelCapture()
            }
        }
    }

    private func cancelCapture() {
        keyCapture.stopCapturing()
        engine.capturingInput = nil
        engine.refreshSnapshot()
    }
}
