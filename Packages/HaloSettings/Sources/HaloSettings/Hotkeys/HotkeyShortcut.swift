import Carbon.HIToolbox
import Foundation

/// Global hotkey actions defined in `docs/PLAN.md` Section 2-2.
public enum HotkeyAction: String, Codable, CaseIterable, Hashable, Sendable {
    /// 전체 켜기/끄기 (`⌃⌥A`)
    case toggleMaster
    /// 하이라이트 토글 (`⌃⌥H`)
    case toggleHighlight
    /// 스포트라이트 토글 (`⌃⌥S`)
    case toggleSpotlight
    /// 트레일 토글 (`⌃⌥T`)
    case toggleTrail
    /// 프리셋 녹화용 적용 (`⌃⌥1`)
    case presetRecording
    /// 프리셋 발표용(Zoom) 적용 (`⌃⌥2`)
    case presetPresentation
    /// 프리셋 꾸미기용 적용 (`⌃⌥3`)
    case presetDecorative

    /// Human-readable Korean action name matching `docs/PLAN.md`.
    public var displayName: String {
        switch self {
        case .toggleMaster:
            return "전체 켜기/끄기"
        case .toggleHighlight:
            return "하이라이트 토글"
        case .toggleSpotlight:
            return "스포트라이트 토글"
        case .toggleTrail:
            return "트레일 토글"
        case .presetRecording:
            return "프리셋: 녹화용"
        case .presetPresentation:
            return "프리셋: 발표용 (Zoom)"
        case .presetDecorative:
            return "프리셋: 꾸미기용"
        }
    }

    /// Default shortcut proposed in `docs/PLAN.md` Section 2-2.
    public var defaultShortcut: HotkeyShortcut {
        let ctrlOpt: HotkeyModifiers = [.control, .option]
        switch self {
        case .toggleMaster:
            return HotkeyShortcut(keyCode: UInt32(kVK_ANSI_A), modifiers: ctrlOpt)
        case .toggleHighlight:
            return HotkeyShortcut(keyCode: UInt32(kVK_ANSI_H), modifiers: ctrlOpt)
        case .toggleSpotlight:
            return HotkeyShortcut(keyCode: UInt32(kVK_ANSI_S), modifiers: ctrlOpt)
        case .toggleTrail:
            return HotkeyShortcut(keyCode: UInt32(kVK_ANSI_T), modifiers: ctrlOpt)
        case .presetRecording:
            return HotkeyShortcut(keyCode: UInt32(kVK_ANSI_1), modifiers: ctrlOpt)
        case .presetPresentation:
            return HotkeyShortcut(keyCode: UInt32(kVK_ANSI_2), modifiers: ctrlOpt)
        case .presetDecorative:
            return HotkeyShortcut(keyCode: UInt32(kVK_ANSI_3), modifiers: ctrlOpt)
        }
    }

    /// Stable numeric ID used for Carbon `EventHotKeyID.id`.
    public var carbonIdentifier: UInt32 {
        switch self {
        case .toggleMaster: return 1
        case .toggleHighlight: return 2
        case .toggleSpotlight: return 3
        case .toggleTrail: return 4
        case .presetRecording: return 5
        case .presetPresentation: return 6
        case .presetDecorative: return 7
        }
    }

    /// Looks up an action by its Carbon `EventHotKeyID.id`.
    public init?(carbonIdentifier: UInt32) {
        guard let matched = Self.allCases.first(where: { $0.carbonIdentifier == carbonIdentifier }) else {
            return nil
        }
        self = matched
    }
}

/// Modifier key flags for a global hotkey.
public struct HotkeyModifiers: OptionSet, Codable, Hashable, Sendable {
    public let rawValue: UInt32

    public init(rawValue: UInt32) {
        self.rawValue = rawValue
    }

    public static let control = HotkeyModifiers(rawValue: 1 << 0)
    public static let option  = HotkeyModifiers(rawValue: 1 << 1)
    public static let shift   = HotkeyModifiers(rawValue: 1 << 2)
    public static let command = HotkeyModifiers(rawValue: 1 << 3)

    /// Primary command modifiers (`⌃`, `⌥`, `⌘`) required for global non-function key shortcuts.
    public static let primaryModifiers: HotkeyModifiers = [.control, .option, .command]

    /// `true` when at least one of `⌃`, `⌥`, or `⌘` is set (Shift alone is not sufficient for letter keys).
    public var containsPrimaryModifier: Bool {
        !isDisjoint(with: .primaryModifiers)
    }

    /// Equivalent Carbon `EventModifiers` bitmask for `RegisterEventHotKey`.
    public var carbonFlags: UInt32 {
        var flags: UInt32 = 0
        if contains(.control) { flags |= UInt32(controlKey) }
        if contains(.option)  { flags |= UInt32(optionKey) }
        if contains(.shift)   { flags |= UInt32(shiftKey) }
        if contains(.command) { flags |= UInt32(cmdKey) }
        return flags
    }

    /// Creates modifiers from a Carbon `EventModifiers` bitmask.
    public init(carbonFlags: UInt32) {
        var result: HotkeyModifiers = []
        if (carbonFlags & UInt32(controlKey)) != 0 { result.insert(.control) }
        if (carbonFlags & UInt32(optionKey))  != 0 { result.insert(.option) }
        if (carbonFlags & UInt32(shiftKey))   != 0 { result.insert(.shift) }
        if (carbonFlags & UInt32(cmdKey))     != 0 { result.insert(.command) }
        self = result
    }

    /// Standard macOS modifier symbols in canonical order (`⌃⌥⇧⌘`).
    public var symbolString: String {
        var symbols = ""
        if contains(.control) { symbols.append("⌃") }
        if contains(.option)  { symbols.append("⌥") }
        if contains(.shift)   { symbols.append("⇧") }
        if contains(.command) { symbols.append("⌘") }
        return symbols
    }
}

/// A keyboard shortcut represented by a Carbon virtual key code and modifier flags.
public struct HotkeyShortcut: Codable, Equatable, Hashable, Sendable, CustomStringConvertible {
    /// Carbon virtual key code (e.g. `UInt32(kVK_ANSI_A)`).
    public let keyCode: UInt32
    /// Modifier keys required for the shortcut.
    public let modifiers: HotkeyModifiers

    public init(keyCode: UInt32, modifiers: HotkeyModifiers) {
        self.keyCode = keyCode
        self.modifiers = modifiers
    }

    /// Whether `keyCode` represents a function key (`F1`...`F20`) that may be bound without modifiers.
    public var isFunctionKey: Bool {
        Self.functionKeyCodes.contains(keyCode)
    }

    /// Display string such as `"⌃⌥A"` or `"⌃⌥1"`.
    public var displayString: String {
        "\(modifiers.symbolString)\(Self.keyLabel(for: keyCode))"
    }

    public var description: String { displayString }

    private static let functionKeyCodes: Set<UInt32> = [
        UInt32(kVK_F1), UInt32(kVK_F2), UInt32(kVK_F3), UInt32(kVK_F4),
        UInt32(kVK_F5), UInt32(kVK_F6), UInt32(kVK_F7), UInt32(kVK_F8),
        UInt32(kVK_F9), UInt32(kVK_F10), UInt32(kVK_F11), UInt32(kVK_F12),
        UInt32(kVK_F13), UInt32(kVK_F14), UInt32(kVK_F15), UInt32(kVK_F16),
        UInt32(kVK_F17), UInt32(kVK_F18), UInt32(kVK_F19), UInt32(kVK_F20)
    ]

    /// Maps common ANSI virtual key codes to readable labels.
    public static func keyLabel(for keyCode: UInt32) -> String {
        keyCodeLabels[keyCode] ?? "Key(\(keyCode))"
    }

    private static let keyCodeLabels: [UInt32: String] = [
        UInt32(kVK_ANSI_A): "A", UInt32(kVK_ANSI_B): "B", UInt32(kVK_ANSI_C): "C",
        UInt32(kVK_ANSI_D): "D", UInt32(kVK_ANSI_E): "E", UInt32(kVK_ANSI_F): "F",
        UInt32(kVK_ANSI_G): "G", UInt32(kVK_ANSI_H): "H", UInt32(kVK_ANSI_I): "I",
        UInt32(kVK_ANSI_J): "J", UInt32(kVK_ANSI_K): "K", UInt32(kVK_ANSI_L): "L",
        UInt32(kVK_ANSI_M): "M", UInt32(kVK_ANSI_N): "N", UInt32(kVK_ANSI_O): "O",
        UInt32(kVK_ANSI_P): "P", UInt32(kVK_ANSI_Q): "Q", UInt32(kVK_ANSI_R): "R",
        UInt32(kVK_ANSI_S): "S", UInt32(kVK_ANSI_T): "T", UInt32(kVK_ANSI_U): "U",
        UInt32(kVK_ANSI_V): "V", UInt32(kVK_ANSI_W): "W", UInt32(kVK_ANSI_X): "X",
        UInt32(kVK_ANSI_Y): "Y", UInt32(kVK_ANSI_Z): "Z",
        UInt32(kVK_ANSI_0): "0", UInt32(kVK_ANSI_1): "1", UInt32(kVK_ANSI_2): "2",
        UInt32(kVK_ANSI_3): "3", UInt32(kVK_ANSI_4): "4", UInt32(kVK_ANSI_5): "5",
        UInt32(kVK_ANSI_6): "6", UInt32(kVK_ANSI_7): "7", UInt32(kVK_ANSI_8): "8",
        UInt32(kVK_ANSI_9): "9",
        UInt32(kVK_Space): "Space",
        UInt32(kVK_Return): "↩",
        UInt32(kVK_Escape): "⎋",
        UInt32(kVK_Tab): "⇥",
        UInt32(kVK_Delete): "⌫",
        UInt32(kVK_LeftArrow): "←",
        UInt32(kVK_RightArrow): "→",
        UInt32(kVK_UpArrow): "↑",
        UInt32(kVK_DownArrow): "↓",
        UInt32(kVK_F1): "F1", UInt32(kVK_F2): "F2", UInt32(kVK_F3): "F3", UInt32(kVK_F4): "F4",
        UInt32(kVK_F5): "F5", UInt32(kVK_F6): "F6", UInt32(kVK_F7): "F7", UInt32(kVK_F8): "F8",
        UInt32(kVK_F9): "F9", UInt32(kVK_F10): "F10", UInt32(kVK_F11): "F11", UInt32(kVK_F12): "F12",
        UInt32(kVK_F13): "F13", UInt32(kVK_F14): "F14", UInt32(kVK_F15): "F15", UInt32(kVK_F16): "F16",
        UInt32(kVK_F17): "F17", UInt32(kVK_F18): "F18", UInt32(kVK_F19): "F19", UInt32(kVK_F20): "F20"
    ]
}

/// Serializable mapping from `HotkeyAction` to optional `HotkeyShortcut`.
///
/// Missing entries represent unbound (disabled) actions.
public struct HotkeyBindings: Equatable, Hashable, Sendable {
    public var storage: [HotkeyAction: HotkeyShortcut]

    public init(_ storage: [HotkeyAction: HotkeyShortcut] = [:]) {
        self.storage = storage
    }

    /// Default bindings proposed in `docs/PLAN.md` Section 2-2.
    public static let `default`: HotkeyBindings = {
        var map: [HotkeyAction: HotkeyShortcut] = [:]
        for action in HotkeyAction.allCases {
            map[action] = action.defaultShortcut
        }
        return HotkeyBindings(map)
    }()

    public subscript(action: HotkeyAction) -> HotkeyShortcut? {
        get { storage[action] }
        set { storage[action] = newValue }
    }
}

extension HotkeyBindings: Codable {
    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let rawMap = try container.decode([String: LossyDecodable<HotkeyShortcut>].self)
        var parsed: [HotkeyAction: HotkeyShortcut] = [:]
        for (key, wrappedShortcut) in rawMap {
            if let action = HotkeyAction(rawValue: key), let shortcut = wrappedShortcut.value {
                parsed[action] = shortcut
            }
        }
        self.storage = parsed
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        var rawMap: [String: HotkeyShortcut] = [:]
        for (action, shortcut) in storage {
            rawMap[action.rawValue] = shortcut
        }
        try container.encode(rawMap)
    }
}
