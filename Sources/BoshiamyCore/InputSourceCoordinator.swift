import Foundation

/// Represents an enabled macOS keyboard input source.
public struct InputSourceOption: Identifiable, Equatable, Hashable, Sendable {
    public let id: String
    public let localizedName: String

    public init(id: String, localizedName: String) {
        self.id = id
        self.localizedName = localizedName
    }
}

/// System abstraction for keyboard input source inspection and switching, enabling deterministic unit tests.
@MainActor
public protocol InputSourceSystemBridge: AnyObject {
    func enabledKeyboardInputSources() -> [InputSourceOption]
    func currentInputSourceID() -> String?
    @discardableResult func selectInputSource(id: String) -> Bool
    @discardableResult func selectASCIICapableInputSource() -> Bool
}

/// Pure selection & state-machine logic for switching to Zhuyin on panel open and restoring on close.
@MainActor
public final class InputSourceSwitchController {
    private let bridge: InputSourceSystemBridge
    private let verifyDelayNs: UInt64
    private let asciiHopDelayNs: UInt64

    public private(set) var savedPreviousSourceID: String?
    private var pendingSwitchTask: Task<Void, Never>?

    public init(
        bridge: InputSourceSystemBridge,
        verifyDelayNs: UInt64 = 45_000_000,
        asciiHopDelayNs: UInt64 = 35_000_000
    ) {
        self.bridge = bridge
        self.verifyDelayNs = verifyDelayNs
        self.asciiHopDelayNs = asciiHopDelayNs
    }

    public func enabledKeyboardInputSources() -> [InputSourceOption] {
        bridge.enabledKeyboardInputSources()
    }

    public func currentInputSourceID() -> String? {
        bridge.currentInputSourceID()
    }

    /// Selects the preferred Zhuyin input source from available sources.
    public static func defaultZhuyinInputSourceID(from sources: [InputSourceOption]) -> String? {
        if let appleZhuyin = sources.first(where: { $0.id == "com.apple.inputmethod.TCIM.Zhuyin" }) {
            return appleZhuyin.id
        }
        let keywords = ["zhuyin", "bopomofo", "chewing", "注音", "酷音"]
        return sources.first { opt in
            let idLower = opt.id.lowercased()
            let nameLower = opt.localizedName.lowercased()
            return keywords.contains { idLower.contains($0) || nameLower.contains($0) }
        }?.id
    }

    public func defaultZhuyinInputSourceID() -> String? {
        Self.defaultZhuyinInputSourceID(from: bridge.enabledKeyboardInputSources())
    }

    public func capturePreviousInputSourceIfNeeded() {
        guard savedPreviousSourceID == nil else { return }
        savedPreviousSourceID = bridge.currentInputSourceID()
    }

    public func switchToLookupInputSource(targetID: String) {
        pendingSwitchTask?.cancel()
        capturePreviousInputSourceIfNeeded()

        guard !targetID.isEmpty else { return }
        if bridge.currentInputSourceID() == targetID {
            return
        }
        selectReliably(targetID: targetID, verifyDelayNs: verifyDelayNs)
    }

    public func restorePreviousInputSource() {
        pendingSwitchTask?.cancel()

        guard let previousID = savedPreviousSourceID else { return }
        savedPreviousSourceID = nil

        if bridge.currentInputSourceID() == previousID {
            return
        }
        selectReliably(targetID: previousID, verifyDelayNs: max(verifyDelayNs, 60_000_000))
    }

    public func clearSavedInputSource() {
        pendingSwitchTask?.cancel()
        savedPreviousSourceID = nil
    }

    /// Awaits any in-flight verification/ASCII-hop task (useful for deterministic testing).
    public func waitForPendingSwitch() async {
        await pendingSwitchTask?.value
    }

    private func selectReliably(targetID: String, verifyDelayNs: UInt64) {
        bridge.selectInputSource(id: targetID)

        pendingSwitchTask = Task { [weak self] in
            if verifyDelayNs > 0 {
                try? await Task.sleep(nanoseconds: verifyDelayNs)
            }
            guard !Task.isCancelled, let self else { return }

            if self.bridge.currentInputSourceID() == targetID {
                return
            }

            // macOS CJK-to-CJK TISSelectInputSource fallback: hop briefly via ASCII layout
            self.bridge.selectASCIICapableInputSource()

            if self.asciiHopDelayNs > 0 {
                try? await Task.sleep(nanoseconds: self.asciiHopDelayNs)
            }
            guard !Task.isCancelled else { return }

            self.bridge.selectInputSource(id: targetID)
        }
    }
}
