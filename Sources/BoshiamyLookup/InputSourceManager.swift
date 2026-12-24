import BoshiamyCore
import Carbon.HIToolbox
import Foundation

/// Live macOS Carbon TISInputSource bridge.
@MainActor
private final class CarbonInputSourceBridge: InputSourceSystemBridge {
    func enabledKeyboardInputSources() -> [InputSourceOption] {
        let filter: [String: Any] = [
            kTISPropertyInputSourceCategory as String: kTISCategoryKeyboardInputSource as Any,
            kTISPropertyInputSourceIsSelectCapable as String: true,
            kTISPropertyInputSourceIsEnabled as String: true
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?
            .takeRetainedValue() as? [TISInputSource] else {
            return []
        }

        var options: [InputSourceOption] = []
        var seen = Set<String>()
        for source in list {
            guard let id = stringProperty(source, key: kTISPropertyInputSourceID),
                  seen.insert(id).inserted else {
                continue
            }
            let name = stringProperty(source, key: kTISPropertyLocalizedName) ?? id
            options.append(InputSourceOption(id: id, localizedName: name))
        }
        return options
    }

    func currentInputSourceID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return nil
        }
        return stringProperty(source, key: kTISPropertyInputSourceID)
    }

    @discardableResult
    func selectInputSource(id: String) -> Bool {
        let filter: [String: Any] = [
            kTISPropertyInputSourceID as String: id
        ]
        guard let list = TISCreateInputSourceList(filter as CFDictionary, false)?
            .takeRetainedValue() as? [TISInputSource],
              let target = list.first else {
            return false
        }
        return TISSelectInputSource(target) == noErr
    }

    @discardableResult
    func selectASCIICapableInputSource() -> Bool {
        guard let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() else {
            return false
        }
        return TISSelectInputSource(ascii) == noErr
    }

    private func stringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let rawPtr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(rawPtr).takeUnretainedValue() as String
    }
}

/// App singleton delegating all state-machine logic to testable `BoshiamyCore.InputSourceSwitchController`.
@MainActor
enum InputSourceManager {
    static let shared = InputSourceSwitchController(bridge: CarbonInputSourceBridge())
}
