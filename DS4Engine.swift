import Foundation
import AppKit
import GameController
import CoreGraphics
import ApplicationServices
import IOKit.hid

// MARK: - Direct IOKit HID Battery Reader for DualShock 4 (Bluetooth & USB)

final class DS4HIDBatteryReader {
    struct Reading: Equatable {
        var percent: Int
        var state: GCDeviceBattery.State
    }

    var onUpdate: ((Reading?) -> Void)?

    private var manager: IOHIDManager?
    private var reportBuffers: [IOHIDDevice: UnsafeMutablePointer<UInt8>] = [:]
    private let bufferSize = 547
    private var lastReading: Reading?

    func start() {
        let mgr = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
        let matches: [[String: Any]] = [
            [kIOHIDVendorIDKey as String: 0x054C, kIOHIDProductIDKey as String: 0x05C4], // DS4 v1
            [kIOHIDVendorIDKey as String: 0x054C, kIOHIDProductIDKey as String: 0x09CC], // DS4 v2
            [kIOHIDVendorIDKey as String: 0x054C, kIOHIDProductIDKey as String: 0x0BA0], // DS4 Wireless Adapter
        ]
        IOHIDManagerSetDeviceMatchingMultiple(mgr, matches as CFArray)

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDManagerRegisterDeviceMatchingCallback(mgr, { ctx, _, _, device in
            guard let ctx = ctx else { return }
            let reader = Unmanaged<DS4HIDBatteryReader>.fromOpaque(ctx).takeUnretainedValue()
            reader.attachDevice(device)
        }, ctx)

        IOHIDManagerRegisterDeviceRemovalCallback(mgr, { ctx, _, _, device in
            guard let ctx = ctx else { return }
            let reader = Unmanaged<DS4HIDBatteryReader>.fromOpaque(ctx).takeUnretainedValue()
            reader.detachDevice(device)
        }, ctx)

        IOHIDManagerScheduleWithRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
        IOHIDManagerOpen(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
        self.manager = mgr

        if let devs = IOHIDManagerCopyDevices(mgr) as? Set<IOHIDDevice> {
            for d in devs {
                attachDevice(d)
            }
        }
    }

    func stop() {
        for (dev, ptr) in reportBuffers {
            IOHIDDeviceRegisterInputReportCallback(dev, ptr, bufferSize, nil, nil)
            ptr.deallocate()
        }
        reportBuffers.removeAll()
        if let mgr = manager {
            IOHIDManagerUnscheduleFromRunLoop(mgr, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
            IOHIDManagerClose(mgr, IOOptionBits(kIOHIDOptionsTypeNone))
            manager = nil
        }
    }

    deinit {
        stop()
    }

    private func attachDevice(_ device: IOHIDDevice) {
        if reportBuffers[device] != nil { return }

        // On Bluetooth, requesting read-only Feature Report 0x02 switches DS4 from basic 10-byte
        // report 0x01 into extended 78-byte report 0x11 which includes real battery & charging status.
        let transport = (IOHIDDeviceGetProperty(device, kIOHIDTransportKey as CFString) as? String) ?? ""
        if transport.lowercased().contains("bluetooth") {
            var feat = [UInt8](repeating: 0, count: 64)
            var featLen = feat.count
            _ = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, 0x02, &feat, &featLen)
        }

        let buf = UnsafeMutablePointer<UInt8>.allocate(capacity: bufferSize)
        buf.initialize(repeating: 0, count: bufferSize)
        reportBuffers[device] = buf

        let ctx = Unmanaged.passUnretained(self).toOpaque()
        IOHIDDeviceRegisterInputReportCallback(device, buf, bufferSize, { ctx, _, _, _, reportID, reportPtr, reportLen in
            guard let ctx = ctx else { return }
            let reader = Unmanaged<DS4HIDBatteryReader>.fromOpaque(ctx).takeUnretainedValue()
            reader.handleReport(reportID: reportID, ptr: reportPtr, len: reportLen)
        }, ctx)
    }

    private func detachDevice(_ device: IOHIDDevice) {
        if let ptr = reportBuffers.removeValue(forKey: device) {
            IOHIDDeviceRegisterInputReportCallback(device, ptr, bufferSize, nil, nil)
            ptr.deallocate()
        }
        if reportBuffers.isEmpty {
            lastReading = nil
            onUpdate?(nil)
        }
    }

    private func handleReport(reportID: UInt32, ptr: UnsafeMutablePointer<UInt8>, len: CFIndex) {
        // Bluetooth full report (ID 0x11, len >= 33): status byte is at offset 32
        // USB full report (ID 0x01, len >= 31): status byte is at offset 30
        let statusByte: UInt8
        if reportID == 0x11 && len >= 33 {
            statusByte = ptr[32]
        } else if reportID == 0x01 && len >= 31 {
            statusByte = ptr[30]
        } else {
            return
        }

        let cablePlugged = (statusByte & 0x10) != 0
        let rawLevel = Int(statusByte & 0x0F)

        let percent: Int
        let state: GCDeviceBattery.State
        if cablePlugged {
            if rawLevel >= 11 {
                percent = 100
                state = .full
            } else if rawLevel == 10 {
                percent = 100
                state = .charging
            } else {
                percent = max(5, min(95, rawLevel * 10 + 5))
                state = .charging
            }
        } else {
            // Wireless DS4 reports 0..9 -> 10%..100%
            percent = max(10, min(100, (rawLevel + 1) * 10))
            state = .discharging
        }

        let reading = Reading(percent: percent, state: state)
        if reading != lastReading {
            lastReading = reading
            onUpdate?(reading)
        }
    }
}

final class DS4Engine: ObservableObject {
    @Published var config: AppConfig
    @Published var isEnabled: Bool = true {
        didSet {
            if !isEnabled { releaseAllOutputs() }
            onStatusChange?()
        }
    }
    @Published var connectedControllerName: String? = nil
    @Published var batteryLevel: Float? = nil
    @Published var batteryState: GCDeviceBattery.State = .unknown
    @Published var isAccessibilityTrusted: Bool = AXIsProcessTrusted()
    @Published var activeInputs: Set<DS4Input> = []
    @Published var leftStickXY: (Float, Float) = (0, 0)
    @Published var rightStickXY: (Float, Float) = (0, 0)
    @Published var capturingInput: DS4Input? = nil {
        didSet {
            if capturingInput != nil { releaseAllOutputs() }
        }
    }
    @Published var frontmostAppName: String = ""
    @Published var isSendingActive: Bool = false

    var onStatusChange: (() -> Void)?

    private var controller: GCController?
    private let hidBatteryReader = DS4HIDBatteryReader()
    private var hidBatteryReading: DS4HIDBatteryReader.Reading?
    private var pollTimer: DispatchSourceTimer?
    private let pollQueue = DispatchQueue(label: "com.shiki.ds4keymapper.poll", qos: .userInteractive)
    private let stateLock = NSLock()

    // Output tracking (guarded by pollQueue / stateLock)
    private var heldBindings: Set<OutputBinding> = []
    private var activeModifierFlags: CGEventFlags = []
    private var lastScrollTime: TimeInterval = 0
    private var lastUIUpdate: TimeInterval = 0
    private var lastPublishedInputs: Set<DS4Input> = []
    private let eventSource: CGEventSource? = CGEventSource(stateID: .hidSystemState)

    // Snapshot for lock-free/safe access from pollQueue
    private struct PollSnapshot {
        var enabled: Bool
        var capturing: Bool
        var trusted: Bool
        var profile: MapperProfile
        var onlyInGameApps: Bool
        var shouldEmitNow: Bool
    }
    private var snapshot: PollSnapshot

    private var axCheckTimer: Timer?
    private var configURL: URL {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let dir = appSupport.appendingPathComponent("DS4KeyMapper", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir.appendingPathComponent("config.json")
    }

    init() {
        var loaded = DS4Engine.loadConfigFromDisk() ?? AppConfig.defaultConfig()
        var addedMissingPreset = false
        if !loaded.profiles.contains(where: { $0.name.lowercased().contains("cyber sleuth") }) {
            let cs = MapperProfile.digimonCyberSleuthPreset()
            let insertIdx = max(0, loaded.profiles.count - 1)
            loaded.profiles.insert(cs, at: insertIdx)
            addedMissingPreset = true
        }
        if !loaded.profiles.contains(where: { $0.name.lowercased().contains("senran") }) {
            let senran = MapperProfile.senranKaguraPreset()
            let insertIdx = max(0, loaded.profiles.count - 1)
            loaded.profiles.insert(senran, at: insertIdx)
            addedMissingPreset = true
        }
        if !loaded.profiles.contains(where: { $0.name.lowercased().contains("mitsurugi") }) {
            let mitsurugi = MapperProfile.mitsurugiPreset()
            let insertIdx = max(0, loaded.profiles.count - 1)
            loaded.profiles.insert(mitsurugi, at: insertIdx)
            addedMissingPreset = true
        }
        if !loaded.profiles.contains(where: { $0.name.lowercased().contains("fplay") }) {
            let fplay = MapperProfile.fplayPreset()
            let insertIdx = max(0, loaded.profiles.count - 1)
            loaded.profiles.insert(fplay, at: insertIdx)
            addedMissingPreset = true
        }
        self.config = loaded
        let prof = loaded.profiles.first(where: { $0.id == loaded.activeProfileID }) ?? loaded.profiles[0]
        self.snapshot = PollSnapshot(
            enabled: true,
            capturing: false,
            trusted: AXIsProcessTrusted(),
            profile: prof,
            onlyInGameApps: loaded.onlyInGameApps,
            shouldEmitNow: false
        )
        if addedMissingPreset {
            saveConfig()
        }

        hidBatteryReader.onUpdate = { [weak self] reading in
            DispatchQueue.main.async {
                guard let self = self else { return }
                self.hidBatteryReading = reading
                self.refreshBatteryInfo()
            }
        }
        hidBatteryReader.start()

        setupGameController()
        setupWorkspaceObserver()
        setupAccessibilityPolling()
        startPollingLoop()
    }

    deinit {
        stop()
    }

    func stop() {
        pollTimer?.cancel()
        pollTimer = nil
        axCheckTimer?.invalidate()
        axCheckTimer = nil
        hidBatteryReader.stop()
        releaseAllOutputs()
    }

    // MARK: - Config Management

    var activeProfile: MapperProfile {
        get {
            config.profiles.first(where: { $0.id == config.activeProfileID }) ?? config.profiles[0]
        }
        set {
            if let idx = config.profiles.firstIndex(where: { $0.id == newValue.id }) {
                config.profiles[idx] = newValue
                saveConfig()
                refreshSnapshot()
            }
        }
    }

    func selectProfile(id: UUID) {
        releaseAllOutputs()
        config.activeProfileID = id
        saveConfig()
        refreshSnapshot()
    }

    func setBinding(_ binding: OutputBinding, for input: DS4Input) {
        var prof = activeProfile
        prof.setBinding(binding, for: input)
        activeProfile = prof
    }

    func resetActiveToDigimonPreset() {
        applyPreset(MapperProfile.digimonPreset())
    }

    func resetActiveToDigimonCyberSleuthPreset() {
        applyPreset(MapperProfile.digimonCyberSleuthPreset())
    }

    func resetActiveToSenranKaguraPreset() {
        applyPreset(MapperProfile.senranKaguraPreset())
    }

    func resetActiveToMitsurugiPreset() {
        applyPreset(MapperProfile.mitsurugiPreset())
    }

    func resetActiveToFplayPreset() {
        applyPreset(MapperProfile.fplayPreset())
    }

    private func applyPreset(_ preset: MapperProfile) {
        releaseAllOutputs()
        var prof = preset
        prof.id = activeProfile.id
        prof.name = activeProfile.name
        activeProfile = prof
    }

    func clearAllBindings() {
        releaseAllOutputs()
        var prof = activeProfile
        prof.bindings = [:]
        activeProfile = prof
    }

    func addNewProfile(name: String) {
        let clean = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let finalName = clean.isEmpty ? "Profile \(config.profiles.count + 1)" : clean
        let prof = MapperProfile.blankPreset(name: finalName)
        config.profiles.append(prof)
        config.activeProfileID = prof.id
        saveConfig()
        refreshSnapshot()
    }

    func deleteActiveProfile() {
        guard config.profiles.count > 1 else { return }
        releaseAllOutputs()
        config.profiles.removeAll { $0.id == config.activeProfileID }
        config.activeProfileID = config.profiles[0].id
        saveConfig()
        refreshSnapshot()
    }

    func setOnlyInGameApps(_ value: Bool) {
        config.onlyInGameApps = value
        saveConfig()
        refreshSnapshot()
    }

    private func saveConfig() {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        if let data = try? encoder.encode(config) {
            try? data.write(to: configURL, options: .atomic)
        }
    }

    private static func loadConfigFromDisk() -> AppConfig? {
        let appSupport = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first!
        let url = appSupport.appendingPathComponent("DS4KeyMapper/config.json")
        guard let data = try? Data(contentsOf: url) else { return nil }
        return try? JSONDecoder().decode(AppConfig.self, from: data)
    }

    // MARK: - Accessibility

    func requestAccessibilityPermission() {
        let key = kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String
        let options = [key: true] as CFDictionary
        let trusted = AXIsProcessTrustedWithOptions(options)
        DispatchQueue.main.async {
            self.isAccessibilityTrusted = trusted
            self.refreshSnapshot()
        }
        if !trusted, let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    private func setupAccessibilityPolling() {
        axCheckTimer = Timer.scheduledTimer(withTimeInterval: 1.2, repeats: true) { [weak self] _ in
            guard let self = self else { return }
            let trusted = AXIsProcessTrusted()
            if trusted != self.isAccessibilityTrusted {
                self.isAccessibilityTrusted = trusted
                self.refreshSnapshot()
            }
            self.refreshBatteryInfo()
        }
    }

    func refreshBatteryInfo() {
        // Prefer direct IOKit HID reading for DualShock 4 (accurate over Bluetooth & USB)
        if let hid = hidBatteryReading {
            let newLevel = Float(hid.percent) / 100.0
            if newLevel != batteryLevel || hid.state != batteryState {
                batteryLevel = newLevel
                batteryState = hid.state
                onStatusChange?()
            }
            return
        }

        stateLock.lock()
        let ctrl = self.controller
        stateLock.unlock()

        // Fallback to GCDeviceBattery only when macOS actually reports a valid known state
        guard let battery = ctrl?.battery, battery.batteryState != .unknown else {
            if batteryLevel != nil || batteryState != .unknown {
                batteryLevel = nil
                batteryState = .unknown
                onStatusChange?()
            }
            return
        }

        let newLevel: Float? = battery.batteryLevel >= 0 ? battery.batteryLevel : nil
        let newState = battery.batteryState

        if newLevel != batteryLevel || newState != batteryState {
            batteryLevel = newLevel
            batteryState = newState
            onStatusChange?()
        }
    }

    var batteryPercentage: Int? {
        guard let level = batteryLevel else { return nil }
        return max(0, min(100, Int(round(level * 100))))
    }

    var batteryStatusText: String? {
        guard connectedControllerName != nil else { return nil }
        let pctStr = batteryPercentage.map { "\($0)%" } ?? "--%"
        switch batteryState {
        case .charging:
            return "\(pctStr) • Charging"
        case .full:
            return "\(pctStr) • Full"
        case .discharging:
            return "\(pctStr) • Not Charging"
        case .unknown:
            return batteryPercentage != nil ? pctStr : nil
        @unknown default:
            return batteryPercentage != nil ? pctStr : nil
        }
    }

    // MARK: - Focus Tracking

    private func setupWorkspaceObserver() {
        updateFrontmostApp()
        NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.updateFrontmostApp()
        }
    }

    private func updateFrontmostApp() {
        let front = NSWorkspace.shared.frontmostApplication
        let name = front?.localizedName ?? ""
        let bundle = front?.bundleIdentifier ?? ""
        frontmostAppName = name

        let isSelf = (bundle == Bundle.main.bundleIdentifier) || (front?.processIdentifier == ProcessInfo.processInfo.processIdentifier)
        let isGameApp: Bool = {
            let lowName = name.lowercased()
            let lowBundle = bundle.lowercased()
            let keywords = ["wine", "digimon", "cybersleuth", "digister", "senran", "skburst", "mitsurugi", "kamui", "gamehub", "gamemac", "crossover", "whisky", "steam", "d3d"]
            return keywords.contains { lowName.contains($0) || lowBundle.contains($0) }
        }()

        let shouldEmit: Bool
        if isSelf {
            // Never emit synthetic keys into DS4KeyMapper itself while user is configuring it
            shouldEmit = false
        } else if config.onlyInGameApps {
            shouldEmit = isGameApp
        } else {
            shouldEmit = true
        }

        let prevEmit: Bool
        stateLock.lock()
        prevEmit = snapshot.shouldEmitNow
        snapshot.shouldEmitNow = shouldEmit
        stateLock.unlock()

        isSendingActive = shouldEmit && isEnabled && isAccessibilityTrusted && (connectedControllerName != nil)

        if prevEmit && !shouldEmit {
            releaseAllOutputs()
        }
    }

    func refreshSnapshot() {
        let prof = activeProfile
        stateLock.lock()
        snapshot.enabled = isEnabled
        snapshot.capturing = (capturingInput != nil)
        snapshot.trusted = isAccessibilityTrusted
        snapshot.profile = prof
        snapshot.onlyInGameApps = config.onlyInGameApps
        stateLock.unlock()
        updateFrontmostApp()
    }

    // MARK: - GameController Setup

    private func setupGameController() {
        // Critical: allows macOS to deliver DS4 inputs while Wine/GameHub is in foreground!
        GCController.shouldMonitorBackgroundEvents = true

        NotificationCenter.default.addObserver(
            forName: .GCControllerDidConnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.refreshControllers()
        }

        NotificationCenter.default.addObserver(
            forName: .GCControllerDidDisconnect,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            self?.releaseAllOutputs()
            self?.refreshControllers()
        }

        refreshControllers()
    }

    func refreshControllers() {
        let controllers = GCController.controllers()
        // Prefer real DualShock / DualSense over virtual gamepads (e.g. GamePad-1)
        let chosen =
            controllers.first(where: { $0.extendedGamepad is GCDualShockGamepad || $0.extendedGamepad is GCDualSenseGamepad })
            ?? controllers.first(where: { ($0.vendorName ?? "").lowercased().contains("dualshock") })
            ?? controllers.first(where: { $0.extendedGamepad != nil })
            ?? controllers.first
        stateLock.lock()
        self.controller = chosen
        stateLock.unlock()

        if let c = chosen {
            let vendor = c.vendorName ?? "Game Controller"
            connectedControllerName = vendor
            refreshBatteryInfo()
        } else {
            connectedControllerName = nil
            batteryLevel = nil
            batteryState = .unknown
            activeInputs = []
            leftStickXY = (0, 0)
            rightStickXY = (0, 0)
        }
        updateFrontmostApp()
        onStatusChange?()
    }

    // MARK: - 120Hz Polling Loop

    private func startPollingLoop() {
        let timer = DispatchSource.makeTimerSource(queue: pollQueue)
        timer.schedule(deadline: .now(), repeating: .milliseconds(8), leeway: .milliseconds(1))
        timer.setEventHandler { [weak self] in
            self?.pollTick()
        }
        self.pollTimer = timer
        timer.resume()
    }

    private func pollTick() {
        stateLock.lock()
        let ctrl = self.controller
        let snap = self.snapshot
        stateLock.unlock()

        guard let pad = ctrl?.extendedGamepad else {
            if !heldBindings.isEmpty {
                releaseAllOutputsOnPollQueue()
            }
            return
        }

        let dz = Float(snap.profile.deadzone)
        let triggerThreshold: Float = 0.35

        var pressedNow = Set<DS4Input>()

        // Face buttons (GCExtendedGamepad: A = Cross, B = Circle, X = Square, Y = Triangle on DS4)
        if pad.buttonA.isPressed { pressedNow.insert(.cross) }
        if pad.buttonB.isPressed { pressedNow.insert(.circle) }
        if pad.buttonX.isPressed { pressedNow.insert(.square) }
        if pad.buttonY.isPressed { pressedNow.insert(.triangle) }

        // Shoulders & Triggers
        if pad.leftShoulder.isPressed { pressedNow.insert(.l1) }
        if pad.rightShoulder.isPressed { pressedNow.insert(.r1) }
        if pad.leftTrigger.value >= triggerThreshold { pressedNow.insert(.l2) }
        if pad.rightTrigger.value >= triggerThreshold { pressedNow.insert(.r2) }

        // D-Pad
        if pad.dpad.up.isPressed { pressedNow.insert(.dpadUp) }
        if pad.dpad.down.isPressed { pressedNow.insert(.dpadDown) }
        if pad.dpad.left.isPressed { pressedNow.insert(.dpadLeft) }
        if pad.dpad.right.isPressed { pressedNow.insert(.dpadRight) }

        // Left Stick
        let lx = pad.leftThumbstick.xAxis.value
        let ly = pad.leftThumbstick.yAxis.value
        if ly > dz { pressedNow.insert(.lsUp) }
        if ly < -dz { pressedNow.insert(.lsDown) }
        if lx < -dz { pressedNow.insert(.lsLeft) }
        if lx > dz { pressedNow.insert(.lsRight) }

        // Right Stick
        let rx = pad.rightThumbstick.xAxis.value
        let ry = pad.rightThumbstick.yAxis.value
        if ry > dz { pressedNow.insert(.rsUp) }
        if ry < -dz { pressedNow.insert(.rsDown) }
        if rx < -dz { pressedNow.insert(.rsLeft) }
        if rx > dz { pressedNow.insert(.rsRight) }

        // Stick clicks & center
        if pad.leftThumbstickButton?.isPressed == true { pressedNow.insert(.l3) }
        if pad.rightThumbstickButton?.isPressed == true { pressedNow.insert(.r3) }
        if pad.buttonMenu.isPressed { pressedNow.insert(.options) }
        if pad.buttonOptions?.isPressed == true { pressedNow.insert(.share) }

        // DS4 Touchpad button (GCDualShockGamepad)
        if let ds4 = pad as? GCDualShockGamepad, ds4.touchpadButton.isPressed {
            pressedNow.insert(.touchpad)
        } else if let ds5 = pad as? GCDualSenseGamepad, ds5.touchpadButton.isPressed {
            pressedNow.insert(.touchpad)
        }

        // Update UI (throttled for smooth sticks, immediate on button change)
        let now = ProcessInfo.processInfo.systemUptime
        if pressedNow != lastPublishedInputs || (now - lastUIUpdate) > 0.045 {
            lastPublishedInputs = pressedNow
            lastUIUpdate = now
            DispatchQueue.main.async { [weak self] in
                self?.activeInputs = pressedNow
                self?.leftStickXY = (lx, ly)
                self?.rightStickXY = (rx, ry)
            }
        }

        // Only emit CGEvent when enabled, trusted, not capturing, and target app is focused
        guard snap.enabled && snap.trusted && !snap.capturing && snap.shouldEmitNow else {
            if !heldBindings.isEmpty {
                releaseAllOutputsOnPollQueue()
            }
            return
        }

        // Compute desired active output bindings
        var desiredOutputs = Set<OutputBinding>()
        for input in pressedNow {
            if snap.profile.rightStickMode == .mouse && input.group == .rightStick {
                continue
            }
            let binding = snap.profile.binding(for: input)
            if binding.isMapped {
                desiredOutputs.insert(binding)
            }
        }

        // Release bindings no longer held
        let toRelease = heldBindings.subtracting(desiredOutputs)
        for binding in toRelease {
            sendOutput(binding, down: false)
            heldBindings.remove(binding)
        }

        // Press newly active bindings
        let toPress = desiredOutputs.subtracting(heldBindings)
        for binding in toPress {
            sendOutput(binding, down: true)
            heldBindings.insert(binding)
        }

        // Continuous scroll while scroll binding is held
        if (desiredOutputs.contains(.scrollUp) || desiredOutputs.contains(.scrollDown)) && (now - lastScrollTime) >= 0.08 {
            lastScrollTime = now
            if desiredOutputs.contains(.scrollUp) { postScroll(delta: 2) }
            if desiredOutputs.contains(.scrollDown) { postScroll(delta: -2) }
        }

        // Right Stick Mouse Look mode
        if snap.profile.rightStickMode == .mouse {
            let mag = hypot(rx, ry)
            if mag > dz {
                let norm = (mag - dz) / max(0.001, 1.0 - dz)
                let curved = norm * norm // smooth quadratic acceleration
                let scale = Float(snap.profile.mouseSensitivity) * curved
                let dx = Double((rx / mag) * scale)
                let rawDy = Double((-ry / mag) * scale)
                let dy = snap.profile.invertMouseY ? -rawDy : rawDy
                postMouseMove(dx: dx, dy: dy)
            }
        }
    }

    // MARK: - CGEvent Injection

    func releaseAllOutputs() {
        pollQueue.async { [weak self] in
            self?.releaseAllOutputsOnPollQueue()
        }
    }

    private func releaseAllOutputsOnPollQueue() {
        for binding in heldBindings {
            sendOutput(binding, down: false)
        }
        heldBindings.removeAll()
        activeModifierFlags = []
    }

    private func sendOutput(_ binding: OutputBinding, down: Bool) {
        switch binding {
        case .none:
            break
        case .key(let keyCode):
            if let modFlag = KeyCodeNames.modifierFlag(for: keyCode) {
                if down {
                    activeModifierFlags.insert(modFlag)
                } else {
                    activeModifierFlags.remove(modFlag)
                }
            }
            if let ev = CGEvent(keyboardEventSource: eventSource, virtualKey: CGKeyCode(keyCode), keyDown: down) {
                ev.flags = activeModifierFlags
                ev.post(tap: .cghidEventTap)
            }
        case .mouseLeft:
            postMouseButton(.left, down: down)
        case .mouseRight:
            postMouseButton(.right, down: down)
        case .mouseMiddle:
            postMouseButton(.center, down: down)
        case .scrollUp:
            if down {
                lastScrollTime = ProcessInfo.processInfo.systemUptime
                postScroll(delta: 2)
            }
        case .scrollDown:
            if down {
                lastScrollTime = ProcessInfo.processInfo.systemUptime
                postScroll(delta: -2)
            }
        }
    }

    private func currentMouseLocationCG() -> CGPoint {
        CGEvent(source: nil)?.location ?? .zero
    }

    private func postMouseButton(_ button: CGMouseButton, down: Bool) {
        let loc = currentMouseLocationCG()
        let type: CGEventType
        switch (button, down) {
        case (.left, true): type = .leftMouseDown
        case (.left, false): type = .leftMouseUp
        case (.right, true): type = .rightMouseDown
        case (.right, false): type = .rightMouseUp
        default: type = down ? .otherMouseDown : .otherMouseUp
        }
        if let ev = CGEvent(mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: loc, mouseButton: button) {
            ev.flags = activeModifierFlags
            ev.post(tap: .cghidEventTap)
        }
    }

    private func postMouseMove(dx: Double, dy: Double) {
        let loc = currentMouseLocationCG()
        let newLoc = CGPoint(x: loc.x + dx, y: loc.y + dy)
        let isLeftDown = heldBindings.contains(.mouseLeft)
        let isRightDown = heldBindings.contains(.mouseRight)
        let type: CGEventType = isLeftDown ? .leftMouseDragged : (isRightDown ? .rightMouseDragged : .mouseMoved)
        let btn: CGMouseButton = isRightDown ? .right : .left
        if let ev = CGEvent(mouseEventSource: eventSource, mouseType: type, mouseCursorPosition: newLoc, mouseButton: btn) {
            ev.setDoubleValueField(.mouseEventDeltaX, value: dx)
            ev.setDoubleValueField(.mouseEventDeltaY, value: dy)
            ev.flags = activeModifierFlags
            ev.post(tap: .cghidEventTap)
        }
    }

    private func postScroll(delta: Int32) {
        if let ev = CGEvent(scrollWheelEvent2Source: eventSource, units: .line, wheelCount: 1, wheel1: delta, wheel2: 0, wheel3: 0) {
            ev.post(tap: .cghidEventTap)
        }
    }
}
