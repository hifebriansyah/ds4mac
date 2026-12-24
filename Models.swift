import Foundation
import Carbon.HIToolbox
import CoreGraphics

// MARK: - DS4 Input Enum

enum DS4Input: String, CaseIterable, Codable, Identifiable {
    // Face Buttons
    case cross = "cross"
    case circle = "circle"
    case square = "square"
    case triangle = "triangle"

    // Shoulders & Triggers
    case l1 = "l1"
    case r1 = "r1"
    case l2 = "l2"
    case r2 = "r2"

    // D-Pad
    case dpadUp = "dpadUp"
    case dpadDown = "dpadDown"
    case dpadLeft = "dpadLeft"
    case dpadRight = "dpadRight"

    // Left Stick
    case lsUp = "lsUp"
    case lsDown = "lsDown"
    case lsLeft = "lsLeft"
    case lsRight = "lsRight"

    // Right Stick
    case rsUp = "rsUp"
    case rsDown = "rsDown"
    case rsLeft = "rsLeft"
    case rsRight = "rsRight"

    // Stick Clicks & Center
    case l3 = "l3"
    case r3 = "r3"
    case options = "options"
    case share = "share"
    case touchpad = "touchpad"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .cross: return "Cross (✕)"
        case .circle: return "Circle (○)"
        case .square: return "Square (□)"
        case .triangle: return "Triangle (△)"
        case .l1: return "L1"
        case .r1: return "R1"
        case .l2: return "L2 Trigger"
        case .r2: return "R2 Trigger"
        case .dpadUp: return "D-Pad Up (↑)"
        case .dpadDown: return "D-Pad Down (↓)"
        case .dpadLeft: return "D-Pad Left (←)"
        case .dpadRight: return "D-Pad Right (→)"
        case .lsUp: return "Left Stick Up"
        case .lsDown: return "Left Stick Down"
        case .lsLeft: return "Left Stick Left"
        case .lsRight: return "Left Stick Right"
        case .rsUp: return "Right Stick Up"
        case .rsDown: return "Right Stick Down"
        case .rsLeft: return "Right Stick Left"
        case .rsRight: return "Right Stick Right"
        case .l3: return "L3 (Left Stick Click)"
        case .r3: return "R3 (Right Stick Click)"
        case .options: return "Options"
        case .share: return "Share"
        case .touchpad: return "Touchpad Click"
        }
    }

    var group: DS4Group {
        switch self {
        case .cross, .circle, .square, .triangle: return .face
        case .l1, .r1, .l2, .r2: return .shoulders
        case .dpadUp, .dpadDown, .dpadLeft, .dpadRight: return .dpad
        case .lsUp, .lsDown, .lsLeft, .lsRight: return .leftStick
        case .rsUp, .rsDown, .rsLeft, .rsRight: return .rightStick
        case .l3, .r3, .options, .share, .touchpad: return .center
        }
    }
}

enum DS4Group: String, CaseIterable, Identifiable {
    case face = "Face Buttons"
    case shoulders = "Shoulders & Triggers"
    case leftStick = "Left Stick"
    case dpad = "D-Pad"
    case rightStick = "Right Stick"
    case center = "Center & Stick Clicks"

    var id: String { rawValue }

    var inputs: [DS4Input] {
        DS4Input.allCases.filter { $0.group == self }
    }
}

// MARK: - Output Target

enum OutputBinding: Codable, Hashable, Equatable {
    case none
    case key(UInt16)
    case mouseLeft
    case mouseRight
    case mouseMiddle
    case scrollUp
    case scrollDown

    var displayName: String {
        switch self {
        case .none: return "Unmapped"
        case .key(let code): return KeyCodeNames.name(for: code)
        case .mouseLeft: return "Mouse Left"
        case .mouseRight: return "Mouse Right"
        case .mouseMiddle: return "Mouse Middle"
        case .scrollUp: return "Scroll Up"
        case .scrollDown: return "Scroll Down"
        }
    }

    var isMapped: Bool {
        if case .none = self { return false }
        return true
    }
}

enum RightStickMode: String, Codable, CaseIterable, Identifiable {
    case keyboard = "Keyboard Keys"
    case mouse = "Mouse Move"
    var id: String { rawValue }
}

// MARK: - Profile & Config

struct MapperProfile: Codable, Identifiable, Equatable {
    var id: UUID = UUID()
    var name: String
    var bindings: [String: OutputBinding]
    var rightStickMode: RightStickMode = .keyboard
    var deadzone: Double = 0.28
    var mouseSensitivity: Double = 14.0
    var invertMouseY: Bool = false

    func binding(for input: DS4Input) -> OutputBinding {
        bindings[input.rawValue] ?? .none
    }

    mutating func setBinding(_ binding: OutputBinding, for input: DS4Input) {
        if case .none = binding {
            bindings.removeValue(forKey: input.rawValue)
        } else {
            bindings[input.rawValue] = binding
        }
    }

    static func digimonPreset() -> MapperProfile {
        var map: [String: OutputBinding] = [:]
        // Left Stick -> WASD
        map[DS4Input.lsUp.rawValue] = .key(UInt16(kVK_ANSI_W))
        map[DS4Input.lsDown.rawValue] = .key(UInt16(kVK_ANSI_S))
        map[DS4Input.lsLeft.rawValue] = .key(UInt16(kVK_ANSI_A))
        map[DS4Input.lsRight.rawValue] = .key(UInt16(kVK_ANSI_D))

        // Face Buttons (Digimon World: Next Order PC defaults)
        map[DS4Input.cross.rawValue] = .key(UInt16(kVK_Return))      // Confirm
        map[DS4Input.circle.rawValue] = .key(UInt16(kVK_Delete))     // Cancel (Backspace)
        map[DS4Input.square.rawValue] = .key(UInt16(kVK_ANSI_C))     // Menu / Square
        map[DS4Input.triangle.rawValue] = .key(UInt16(kVK_ANSI_V))   // Field Guide / Digivolve mod

        // Shoulders & Triggers
        map[DS4Input.l1.rawValue] = .key(UInt16(kVK_ANSI_Q))         // Partner L / Prev Tab
        map[DS4Input.r1.rawValue] = .key(UInt16(kVK_ANSI_E))         // Partner R / Next Tab
        map[DS4Input.l2.rawValue] = .key(UInt16(kVK_Control))        // Guard / L2
        map[DS4Input.r2.rawValue] = .key(UInt16(kVK_Shift))          // 7x Run Mode (Mod!)

        // D-Pad -> Arrow keys (menu navigation / orders)
        map[DS4Input.dpadUp.rawValue] = .key(UInt16(kVK_UpArrow))
        map[DS4Input.dpadDown.rawValue] = .key(UInt16(kVK_DownArrow))
        map[DS4Input.dpadLeft.rawValue] = .key(UInt16(kVK_LeftArrow))
        map[DS4Input.dpadRight.rawValue] = .key(UInt16(kVK_RightArrow))

        // Right Stick -> Camera / T G F H (or switch to Mouse Move!)
        map[DS4Input.rsUp.rawValue] = .key(UInt16(kVK_ANSI_T))
        map[DS4Input.rsDown.rawValue] = .key(UInt16(kVK_ANSI_G))
        map[DS4Input.rsLeft.rawValue] = .key(UInt16(kVK_ANSI_F))
        map[DS4Input.rsRight.rawValue] = .key(UInt16(kVK_ANSI_H))

        // Center & Stick Clicks
        map[DS4Input.l3.rawValue] = .key(UInt16(kVK_Space))          // Jump / Fly Mod + Space
        map[DS4Input.r3.rawValue] = .key(UInt16(kVK_Tab))            // Map / Tab
        map[DS4Input.options.rawValue] = .key(UInt16(kVK_Escape))    // Pause / Esc
        map[DS4Input.share.rawValue] = .key(UInt16(kVK_ANSI_U))      // Zoom Out (Mod)
        map[DS4Input.touchpad.rawValue] = .key(UInt16(kVK_ANSI_O))   // Zoom In (Mod)

        return MapperProfile(
            name: "Digimon World: Next Order",
            bindings: map,
            rightStickMode: .keyboard,
            deadzone: 0.28,
            mouseSensitivity: 14.0,
            invertMouseY: false
        )
    }

    static func digimonCyberSleuthPreset() -> MapperProfile {
        var map: [String: OutputBinding] = [:]
        // Left Stick -> WASD
        map[DS4Input.lsUp.rawValue] = .key(UInt16(kVK_ANSI_W))
        map[DS4Input.lsDown.rawValue] = .key(UInt16(kVK_ANSI_S))
        map[DS4Input.lsLeft.rawValue] = .key(UInt16(kVK_ANSI_A))
        map[DS4Input.lsRight.rawValue] = .key(UInt16(kVK_ANSI_D))

        // Face Buttons (Digimon Story Cyber Sleuth: Complete Edition PC defaults)
        map[DS4Input.cross.rawValue] = .key(UInt16(kVK_Return))          // A: Confirm / Interact
        map[DS4Input.circle.rawValue] = .key(UInt16(kVK_Delete))         // B: Cancel / Back (Backspace)
        map[DS4Input.square.rawValue] = .key(UInt16(kVK_ANSI_C))         // X: Action / Sub-menu
        map[DS4Input.triangle.rawValue] = .key(UInt16(kVK_ANSI_V))       // Y: Digivice Menu / Save

        // Shoulders & Triggers (PS Vita port: LB=Q, RB=E; mirror triggers to Q/E)
        map[DS4Input.l1.rawValue] = .key(UInt16(kVK_ANSI_Q))             // LB: Prev Tab
        map[DS4Input.r1.rawValue] = .key(UInt16(kVK_ANSI_E))             // RB: Next Tab
        map[DS4Input.l2.rawValue] = .key(UInt16(kVK_ANSI_Q))             // LT -> LB mirror
        map[DS4Input.r2.rawValue] = .key(UInt16(kVK_ANSI_E))             // RT -> RB mirror

        // D-Pad -> Arrow Keys (menu navigation)
        map[DS4Input.dpadUp.rawValue] = .key(UInt16(kVK_UpArrow))
        map[DS4Input.dpadDown.rawValue] = .key(UInt16(kVK_DownArrow))
        map[DS4Input.dpadLeft.rawValue] = .key(UInt16(kVK_LeftArrow))
        map[DS4Input.dpadRight.rawValue] = .key(UInt16(kVK_RightArrow))

        // Right Stick -> Camera / Model Viewer (T G F H)
        map[DS4Input.rsUp.rawValue] = .key(UInt16(kVK_ANSI_T))
        map[DS4Input.rsDown.rawValue] = .key(UInt16(kVK_ANSI_G))
        map[DS4Input.rsLeft.rawValue] = .key(UInt16(kVK_ANSI_F))
        map[DS4Input.rsRight.rawValue] = .key(UInt16(kVK_ANSI_H))

        // Center & Stick Clicks
        map[DS4Input.l3.rawValue] = .key(UInt16(kVK_Space))              // Confirm alt
        map[DS4Input.r3.rawValue] = .key(UInt16(kVK_ANSI_N))             // Camera Reset
        map[DS4Input.options.rawValue] = .key(UInt16(kVK_RightControl))  // Start
        map[DS4Input.share.rawValue] = .key(UInt16(kVK_Control))         // Select / Options (Left Ctrl)
        map[DS4Input.touchpad.rawValue] = .key(UInt16(kVK_Control))      // Select / Options (Touchpad)

        return MapperProfile(
            name: "Digimon Story Cyber Sleuth",
            bindings: map,
            rightStickMode: .keyboard,
            deadzone: 0.28,
            mouseSensitivity: 14.0,
            invertMouseY: false
        )
    }

    static func senranKaguraPreset() -> MapperProfile {
        var map: [String: OutputBinding] = [:]
        // Left Stick -> WASD
        map[DS4Input.lsUp.rawValue] = .key(UInt16(kVK_ANSI_W))
        map[DS4Input.lsDown.rawValue] = .key(UInt16(kVK_ANSI_S))
        map[DS4Input.lsLeft.rawValue] = .key(UInt16(kVK_ANSI_A))
        map[DS4Input.lsRight.rawValue] = .key(UInt16(kVK_ANSI_D))

        // Face Buttons (verified SKBurstReNewal.exe DirectInput defaults)
        map[DS4Input.cross.rawValue] = .key(UInt16(kVK_ANSI_K))       // Jump / Confirm
        map[DS4Input.circle.rawValue] = .key(UInt16(kVK_ANSI_L))      // Dash / Cancel
        map[DS4Input.square.rawValue] = .key(UInt16(kVK_ANSI_I))      // Light Attack
        map[DS4Input.triangle.rawValue] = .key(UInt16(kVK_ANSI_O))    // Strong Attack

        // Shoulders & Triggers
        map[DS4Input.l1.rawValue] = .key(UInt16(kVK_ANSI_Q))          // Guard / LB
        map[DS4Input.r1.rawValue] = .key(UInt16(kVK_ANSI_R))          // Secret Ninja Art / RB
        map[DS4Input.l2.rawValue] = .key(UInt16(kVK_ANSI_1))          // Shinobi Transform / LT
        map[DS4Input.r2.rawValue] = .key(UInt16(kVK_ANSI_4))          // Parry / Frantic / RT

        // D-Pad -> Arrow Keys
        map[DS4Input.dpadUp.rawValue] = .key(UInt16(kVK_UpArrow))
        map[DS4Input.dpadDown.rawValue] = .key(UInt16(kVK_DownArrow))
        map[DS4Input.dpadLeft.rawValue] = .key(UInt16(kVK_LeftArrow))
        map[DS4Input.dpadRight.rawValue] = .key(UInt16(kVK_RightArrow))

        // Right Stick -> Camera (Numpad 8 / 5 / 4 / 6)
        map[DS4Input.rsUp.rawValue] = .key(UInt16(kVK_ANSI_Keypad8))
        map[DS4Input.rsDown.rawValue] = .key(UInt16(kVK_ANSI_Keypad5))
        map[DS4Input.rsLeft.rawValue] = .key(UInt16(kVK_ANSI_Keypad4))
        map[DS4Input.rsRight.rawValue] = .key(UInt16(kVK_ANSI_Keypad6))

        // Stick Clicks & Center
        map[DS4Input.l3.rawValue] = .key(UInt16(kVK_ANSI_X))          // Reset Camera / L Push
        map[DS4Input.r3.rawValue] = .key(UInt16(kVK_ANSI_Keypad2))    // Lock-On / R Push
        map[DS4Input.options.rawValue] = .key(UInt16(kVK_Tab))        // Start / Pause
        map[DS4Input.share.rawValue] = .key(UInt16(kVK_ANSI_H))       // Select
        map[DS4Input.touchpad.rawValue] = .key(UInt16(kVK_ANSI_H))    // Select (Touchpad)

        return MapperProfile(
            name: "Senran Kagura Burst Re:Newal",
            bindings: map,
            rightStickMode: .keyboard,
            deadzone: 0.28,
            mouseSensitivity: 14.0,
            invertMouseY: false
        )
    }

    static func mitsurugiPreset() -> MapperProfile {
        var map: [String: OutputBinding] = [:]
        // Left Stick -> Move (verified mitsurugi.exe STANDARD preset)
        map[DS4Input.lsUp.rawValue] = .key(UInt16(kVK_ANSI_W))
        map[DS4Input.lsDown.rawValue] = .key(UInt16(kVK_ANSI_S))
        map[DS4Input.lsLeft.rawValue] = .key(UInt16(kVK_ANSI_A))
        map[DS4Input.lsRight.rawValue] = .key(UInt16(kVK_ANSI_D))

        // Face Buttons (verified mitsurugi.exe STANDARD preset)
        map[DS4Input.cross.rawValue] = .key(UInt16(kVK_ANSI_K))          // A: Jump
        map[DS4Input.circle.rawValue] = .key(UInt16(kVK_ANSI_L))         // B: Holy Techniques
        map[DS4Input.square.rawValue] = .key(UInt16(kVK_ANSI_J))         // X: Hand-to-hand
        map[DS4Input.triangle.rawValue] = .key(UInt16(kVK_ANSI_I))       // Y: Zangeki (Sword)

        // Shoulders & Triggers (verified mitsurugi.exe STANDARD preset)
        map[DS4Input.l1.rawValue] = .key(UInt16(kVK_ANSI_N))             // SL: Switch / Lock-On
        map[DS4Input.r1.rawValue] = .key(UInt16(kVK_Space))              // SR: Release
        map[DS4Input.l2.rawValue] = .key(UInt16(kVK_Shift))              // TL: Guard / Evade (Left Shift)
        map[DS4Input.r2.rawValue] = .key(UInt16(kVK_RightShift))         // TR: Zanshin (Right Shift)

        // D-Pad -> WASD (menus in STANDARD preset navigate with WASD)
        map[DS4Input.dpadUp.rawValue] = .key(UInt16(kVK_ANSI_W))
        map[DS4Input.dpadDown.rawValue] = .key(UInt16(kVK_ANSI_S))
        map[DS4Input.dpadLeft.rawValue] = .key(UInt16(kVK_ANSI_A))
        map[DS4Input.dpadRight.rawValue] = .key(UInt16(kVK_ANSI_D))

        // Right Stick -> Camera (verified mitsurugi.exe STANDARD preset: Z/X/Q/E)
        map[DS4Input.rsUp.rawValue] = .key(UInt16(kVK_ANSI_Z))           // Camera Up
        map[DS4Input.rsDown.rawValue] = .key(UInt16(kVK_ANSI_X))         // Camera Down
        map[DS4Input.rsLeft.rawValue] = .key(UInt16(kVK_ANSI_Q))         // Camera Left
        map[DS4Input.rsRight.rawValue] = .key(UInt16(kVK_ANSI_E))        // Camera Right

        // Stick Clicks & Center
        map[DS4Input.l3.rawValue] = .key(UInt16(kVK_ANSI_O))             // Dash (L3)
        map[DS4Input.r3.rawValue] = .key(UInt16(kVK_ANSI_C))             // Camera Reset (R3)
        map[DS4Input.options.rawValue] = .key(UInt16(kVK_Return))        // Start / Pause / Menu Confirm
        map[DS4Input.share.rawValue] = .key(UInt16(kVK_Escape))          // Menu Cancel (Esc)
        map[DS4Input.touchpad.rawValue] = .key(UInt16(kVK_ANSI_M))       // Back (M)

        return MapperProfile(
            name: "Mitsurugi Kamui Hikae",
            bindings: map,
            rightStickMode: .keyboard,
            deadzone: 0.28,
            mouseSensitivity: 14.0,
            invertMouseY: false
        )
    }

    /// fplay, the PS1 and PSP emulator in the browser. Keys are EmulatorJS's defaults.
    static func fplayPreset() -> MapperProfile {
        var map: [String: OutputBinding] = [:]
        // Left Stick -> fplay's stick keys
        map[DS4Input.lsUp.rawValue] = .key(UInt16(kVK_ANSI_T))
        map[DS4Input.lsDown.rawValue] = .key(UInt16(kVK_ANSI_G))
        map[DS4Input.lsLeft.rawValue] = .key(UInt16(kVK_ANSI_F))
        map[DS4Input.lsRight.rawValue] = .key(UInt16(kVK_ANSI_H))

        // Face Buttons, each to the same button in the game
        map[DS4Input.cross.rawValue] = .key(UInt16(kVK_ANSI_X))
        map[DS4Input.circle.rawValue] = .key(UInt16(kVK_ANSI_Z))
        map[DS4Input.square.rawValue] = .key(UInt16(kVK_ANSI_S))
        map[DS4Input.triangle.rawValue] = .key(UInt16(kVK_ANSI_A))

        // Shoulders & Triggers
        map[DS4Input.l1.rawValue] = .key(UInt16(kVK_ANSI_Q))
        map[DS4Input.r1.rawValue] = .key(UInt16(kVK_ANSI_E))
        map[DS4Input.l2.rawValue] = .key(UInt16(kVK_Tab))
        map[DS4Input.r2.rawValue] = .key(UInt16(kVK_ANSI_R))

        // D-Pad
        map[DS4Input.dpadUp.rawValue] = .key(UInt16(kVK_UpArrow))
        map[DS4Input.dpadDown.rawValue] = .key(UInt16(kVK_DownArrow))
        map[DS4Input.dpadLeft.rawValue] = .key(UInt16(kVK_LeftArrow))
        map[DS4Input.dpadRight.rawValue] = .key(UInt16(kVK_RightArrow))

        // Right Stick
        map[DS4Input.rsUp.rawValue] = .key(UInt16(kVK_ANSI_I))
        map[DS4Input.rsDown.rawValue] = .key(UInt16(kVK_ANSI_K))
        map[DS4Input.rsLeft.rawValue] = .key(UInt16(kVK_ANSI_J))
        map[DS4Input.rsRight.rawValue] = .key(UInt16(kVK_ANSI_L))

        // Center. fplay has no keys for L3, R3 and the touchpad
        map[DS4Input.options.rawValue] = .key(UInt16(kVK_Return))  // Start
        map[DS4Input.share.rawValue] = .key(UInt16(kVK_ANSI_V))    // Select

        return MapperProfile(
            name: "fplay",
            bindings: map,
            rightStickMode: .keyboard,
            deadzone: 0.28,
            mouseSensitivity: 14.0,
            invertMouseY: false
        )
    }

    static func blankPreset(name: String = "Custom Profile") -> MapperProfile {
        MapperProfile(name: name, bindings: [:], rightStickMode: .keyboard)
    }
}

struct AppConfig: Codable {
    var profiles: [MapperProfile]
    var activeProfileID: UUID
    var onlyInGameApps: Bool = false

    static func defaultConfig() -> AppConfig {
        let digimon = MapperProfile.digimonPreset()
        let cyberSleuth = MapperProfile.digimonCyberSleuthPreset()
        let senran = MapperProfile.senranKaguraPreset()
        let mitsurugi = MapperProfile.mitsurugiPreset()
        let fplay = MapperProfile.fplayPreset()
        let custom = MapperProfile.blankPreset(name: "Custom")
        return AppConfig(profiles: [digimon, cyberSleuth, senran, mitsurugi, fplay, custom], activeProfileID: mitsurugi.id, onlyInGameApps: false)
    }
}

// MARK: - macOS Virtual KeyCode Display Names & Modifier Helpers

enum KeyCodeNames {
    static let map: [UInt16: String] = [
        UInt16(kVK_ANSI_A): "A", UInt16(kVK_ANSI_B): "B", UInt16(kVK_ANSI_C): "C",
        UInt16(kVK_ANSI_D): "D", UInt16(kVK_ANSI_E): "E", UInt16(kVK_ANSI_F): "F",
        UInt16(kVK_ANSI_G): "G", UInt16(kVK_ANSI_H): "H", UInt16(kVK_ANSI_I): "I",
        UInt16(kVK_ANSI_J): "J", UInt16(kVK_ANSI_K): "K", UInt16(kVK_ANSI_L): "L",
        UInt16(kVK_ANSI_M): "M", UInt16(kVK_ANSI_N): "N", UInt16(kVK_ANSI_O): "O",
        UInt16(kVK_ANSI_P): "P", UInt16(kVK_ANSI_Q): "Q", UInt16(kVK_ANSI_R): "R",
        UInt16(kVK_ANSI_S): "S", UInt16(kVK_ANSI_T): "T", UInt16(kVK_ANSI_U): "U",
        UInt16(kVK_ANSI_V): "V", UInt16(kVK_ANSI_W): "W", UInt16(kVK_ANSI_X): "X",
        UInt16(kVK_ANSI_Y): "Y", UInt16(kVK_ANSI_Z): "Z",

        UInt16(kVK_ANSI_0): "0", UInt16(kVK_ANSI_1): "1", UInt16(kVK_ANSI_2): "2",
        UInt16(kVK_ANSI_3): "3", UInt16(kVK_ANSI_4): "4", UInt16(kVK_ANSI_5): "5",
        UInt16(kVK_ANSI_6): "6", UInt16(kVK_ANSI_7): "7", UInt16(kVK_ANSI_8): "8",
        UInt16(kVK_ANSI_9): "9",

        UInt16(kVK_ANSI_Minus): "-", UInt16(kVK_ANSI_Equal): "=",
        UInt16(kVK_ANSI_LeftBracket): "[", UInt16(kVK_ANSI_RightBracket): "]",
        UInt16(kVK_ANSI_Backslash): "\\", UInt16(kVK_ANSI_Semicolon): ";",
        UInt16(kVK_ANSI_Quote): "'", UInt16(kVK_ANSI_Comma): ",",
        UInt16(kVK_ANSI_Period): ".", UInt16(kVK_ANSI_Slash): "/",
        UInt16(kVK_ANSI_Grave): "`",

        UInt16(kVK_Return): "Enter",
        UInt16(kVK_Tab): "Tab",
        UInt16(kVK_Space): "Space",
        UInt16(kVK_Delete): "Backspace",
        UInt16(kVK_ForwardDelete): "Delete",
        UInt16(kVK_Escape): "Esc",
        UInt16(kVK_CapsLock): "Caps Lock",

        UInt16(kVK_Shift): "Left Shift",
        UInt16(kVK_RightShift): "Right Shift",
        UInt16(kVK_Control): "Left Ctrl",
        UInt16(kVK_RightControl): "Right Ctrl",
        UInt16(kVK_Option): "Left Option",
        UInt16(kVK_RightOption): "Right Option",
        UInt16(kVK_Command): "Left Cmd",
        UInt16(kVK_RightCommand): "Right Cmd",

        UInt16(kVK_UpArrow): "↑ Up",
        UInt16(kVK_DownArrow): "↓ Down",
        UInt16(kVK_LeftArrow): "← Left",
        UInt16(kVK_RightArrow): "→ Right",
        UInt16(kVK_Home): "Home",
        UInt16(kVK_End): "End",
        UInt16(kVK_PageUp): "Page Up",
        UInt16(kVK_PageDown): "Page Down",

        UInt16(kVK_F1): "F1", UInt16(kVK_F2): "F2", UInt16(kVK_F3): "F3",
        UInt16(kVK_F4): "F4", UInt16(kVK_F5): "F5", UInt16(kVK_F6): "F6",
        UInt16(kVK_F7): "F7", UInt16(kVK_F8): "F8", UInt16(kVK_F9): "F9",
        UInt16(kVK_F10): "F10", UInt16(kVK_F11): "F11", UInt16(kVK_F12): "F12",

        UInt16(kVK_ANSI_Keypad0): "Num 0", UInt16(kVK_ANSI_Keypad1): "Num 1",
        UInt16(kVK_ANSI_Keypad2): "Num 2", UInt16(kVK_ANSI_Keypad3): "Num 3",
        UInt16(kVK_ANSI_Keypad4): "Num 4", UInt16(kVK_ANSI_Keypad5): "Num 5",
        UInt16(kVK_ANSI_Keypad6): "Num 6", UInt16(kVK_ANSI_Keypad7): "Num 7",
        UInt16(kVK_ANSI_Keypad8): "Num 8", UInt16(kVK_ANSI_Keypad9): "Num 9",
        UInt16(kVK_ANSI_KeypadEnter): "Num Enter",
        UInt16(kVK_ANSI_KeypadPlus): "Num +",
        UInt16(kVK_ANSI_KeypadMinus): "Num -",
        UInt16(kVK_ANSI_KeypadMultiply): "Num *",
        UInt16(kVK_ANSI_KeypadDivide): "Num /",
    ]

    static func name(for keyCode: UInt16) -> String {
        map[keyCode] ?? "Key \(keyCode)"
    }

    static func modifierFlag(for keyCode: UInt16) -> CGEventFlags? {
        switch Int(keyCode) {
        case kVK_Shift, kVK_RightShift: return .maskShift
        case kVK_Control, kVK_RightControl: return .maskControl
        case kVK_Option, kVK_RightOption: return .maskAlternate
        case kVK_Command, kVK_RightCommand: return .maskCommand
        default: return nil
        }
    }
}
