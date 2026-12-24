import Foundation

/// Pure-Foundation representation of a global macOS hotkey using Carbon virtual keyCode & modifier bitmasks.
public struct HotKeyConfig: Codable, Equatable, Hashable, Sendable {
    // Standard Carbon modifier bitmasks (matches Carbon.HIToolbox cmdKey/shiftKey/optionKey/controlKey)
    public static let cmdMask: UInt32 = 0x0100
    public static let shiftMask: UInt32 = 0x0200
    public static let optionMask: UInt32 = 0x0800
    public static let controlMask: UInt32 = 0x1000

    // Common ANSI virtual key codes
    public static let keyCodeB: UInt32 = 11
    public static let keyCodeL: UInt32 = 37
    public static let keyCodeSpace: UInt32 = 49

    public var keyCode: UInt32
    public var carbonModifiers: UInt32

    public init(keyCode: UInt32, carbonModifiers: UInt32) {
        self.keyCode = keyCode
        self.carbonModifiers = carbonModifiers
    }

    public static let defaultConfig = HotKeyConfig(
        keyCode: keyCodeB,
        carbonModifiers: cmdMask | shiftMask
    )

    public static let presets: [(title: String, config: HotKeyConfig)] = [
        ("⇧⌘B（預設）", HotKeyConfig(keyCode: keyCodeB, carbonModifiers: cmdMask | shiftMask)),
        ("⌥Space", HotKeyConfig(keyCode: keyCodeSpace, carbonModifiers: optionMask)),
        ("⌃⌥B", HotKeyConfig(keyCode: keyCodeB, carbonModifiers: controlMask | optionMask)),
        ("⌥⌘L", HotKeyConfig(keyCode: keyCodeL, carbonModifiers: cmdMask | optionMask))
    ]

    public var hasPrimaryModifier: Bool {
        (carbonModifiers & (Self.cmdMask | Self.optionMask | Self.controlMask)) != 0
    }

    public var displayString: String {
        var parts = ""
        if carbonModifiers & Self.controlMask != 0 { parts += "⌃" }
        if carbonModifiers & Self.optionMask != 0 { parts += "⌥" }
        if carbonModifiers & Self.shiftMask != 0 { parts += "⇧" }
        if carbonModifiers & Self.cmdMask != 0 { parts += "⌘" }
        parts += Self.keyDisplayName(for: keyCode)
        return parts
    }

    public static func keyDisplayName(for keyCode: UInt32) -> String {
        switch keyCode {
        case 0: return "A"
        case 11: return "B"
        case 8: return "C"
        case 2: return "D"
        case 14: return "E"
        case 3: return "F"
        case 5: return "G"
        case 4: return "H"
        case 34: return "I"
        case 38: return "J"
        case 40: return "K"
        case 37: return "L"
        case 46: return "M"
        case 45: return "N"
        case 31: return "O"
        case 35: return "P"
        case 12: return "Q"
        case 15: return "R"
        case 1: return "S"
        case 17: return "T"
        case 32: return "U"
        case 9: return "V"
        case 13: return "W"
        case 7: return "X"
        case 16: return "Y"
        case 6: return "Z"
        case 29: return "0"
        case 18: return "1"
        case 19: return "2"
        case 20: return "3"
        case 21: return "4"
        case 23: return "5"
        case 22: return "6"
        case 26: return "7"
        case 28: return "8"
        case 25: return "9"
        case 49: return "Space"
        case 36: return "↩"
        case 48: return "⇥"
        case 27: return "-"
        case 24: return "="
        case 33: return "["
        case 30: return "]"
        case 41: return ";"
        case 39: return "'"
        case 43: return ","
        case 47: return "."
        case 44: return "/"
        case 42: return "\\"
        case 50: return "`"
        case 122: return "F1"
        case 120: return "F2"
        case 99: return "F3"
        case 118: return "F4"
        case 96: return "F5"
        case 97: return "F6"
        case 98: return "F7"
        case 100: return "F8"
        case 101: return "F9"
        case 109: return "F10"
        case 103: return "F11"
        case 111: return "F12"
        default: return "Key(\(keyCode))"
        }
    }
}
