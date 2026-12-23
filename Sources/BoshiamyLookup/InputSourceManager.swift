import Carbon.HIToolbox
import Foundation

struct InputSourceOption: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let localizedName: String
}

/// Manages automatic macOS keyboard input source switching via Carbon TISInputSource APIs.
/// Requires no Accessibility permissions.
@MainActor
final class InputSourceManager {
    static let shared = InputSourceManager()

    private var savedPreviousSourceID: String?
    private var pendingSwitchTask: Task<Void, Never>?

    private init() {}

    /// Lists all enabled, selectable keyboard input sources on the user's Mac.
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

    /// Finds the best default Zhuyin (Bopomofo) input source ID enabled on this Mac.
    func defaultZhuyinInputSourceID() -> String? {
        let sources = enabledKeyboardInputSources()

        // 1. Prefer Apple's built-in Traditional Zhuyin
        if let appleZhuyin = sources.first(where: { $0.id == "com.apple.inputmethod.TCIM.Zhuyin" }) {
            return appleZhuyin.id
        }
        // 2. Popular Zhuyin variants (Eten Zhuyin, McBopomofo, Chewing, etc.)
        let keywords = ["zhuyin", "bopomofo", "chewing", "注音", "酷音"]
        if let matched = sources.first(where: { opt in
            let idLower = opt.id.lowercased()
            let nameLower = opt.localizedName.lowercased()
            return keywords.contains { idLower.contains($0) || nameLower.contains($0) }
        }) {
            return matched.id
        }
        return nil
    }

    /// Returns the currently active keyboard input source ID.
    func currentInputSourceID() -> String? {
        guard let source = TISCopyCurrentKeyboardInputSource()?.takeRetainedValue() else {
            return nil
        }
        return stringProperty(source, key: kTISPropertyInputSourceID)
    }

    /// Saves the current input source (before activating our panel) so we can restore it upon exit.
    func capturePreviousInputSourceIfNeeded() {
        guard savedPreviousSourceID == nil else { return }
        savedPreviousSourceID = currentInputSourceID()
    }

    /// Switches to the desired lookup input source (e.g. Zhuyin), handling macOS's CJK-to-CJK switching quirk.
    func switchToLookupInputSource(targetID: String) {
        pendingSwitchTask?.cancel()

        // Capture previous source if caller didn't already capture before activation
        capturePreviousInputSourceIfNeeded()

        guard !targetID.isEmpty else { return }

        // If already on target, nothing to switch
        if currentInputSourceID() == targetID {
            return
        }

        selectInputSourceReliably(targetID: targetID, verifyDelayNs: 45_000_000)
    }

    /// Restores the previously captured input source when leaving BoshiamyLookup.
    func restorePreviousInputSource() {
        pendingSwitchTask?.cancel()

        guard let previousID = savedPreviousSourceID else { return }
        savedPreviousSourceID = nil

        if currentInputSourceID() == previousID {
            return
        }

        selectInputSourceReliably(targetID: previousID, verifyDelayNs: 60_000_000)
    }

    func clearSavedInputSource() {
        pendingSwitchTask?.cancel()
        savedPreviousSourceID = nil
    }

    // MARK: - Reliable Switching (Handles macOS CJK-to-CJK TISSelectInputSource quirk)

    private func selectInputSourceReliably(targetID: String, verifyDelayNs: UInt64) {
        // Attempt direct selection first
        selectDirect(id: targetID)

        // Verify shortly after (handles both Focus/FirstResponder races and macOS CJK-to-CJK quirk)
        pendingSwitchTask = Task { [weak self] in
            try? await Task.sleep(nanoseconds: verifyDelayNs)
            guard !Task.isCancelled, let self else { return }

            if self.currentInputSourceID() == targetID {
                return
            }

            // macOS Ventura/Sonoma/Sequoia workaround for switching directly between two CJK IMEs:
            // briefly hop through an ASCII-capable keyboard layout, then select the target CJK IME.
            if let ascii = TISCopyCurrentASCIICapableKeyboardInputSource()?.takeRetainedValue() {
                TISSelectInputSource(ascii)
            }

            try? await Task.sleep(nanoseconds: 35_000_000)
            guard !Task.isCancelled else { return }

            self.selectDirect(id: targetID)
        }
    }

    @discardableResult
    private func selectDirect(id: String) -> Bool {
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

    private func stringProperty(_ source: TISInputSource, key: CFString) -> String? {
        guard let rawPtr = TISGetInputSourceProperty(source, key) else { return nil }
        return Unmanaged<CFString>.fromOpaque(rawPtr).takeUnretainedValue() as String
    }
}
