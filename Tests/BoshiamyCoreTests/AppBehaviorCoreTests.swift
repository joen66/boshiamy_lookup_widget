import CoreGraphics
import XCTest
@testable import BoshiamyCore

@MainActor
private final class MockInputSourceBridge: InputSourceSystemBridge {
    var sources: [InputSourceOption]
    var currentID: String?
    /// Simulates macOS CJK-to-CJK quirk where direct select between two non-ASCII IMEs is ignored
    var simulateCJKSwitchQuirk = false
    var selectLog: [String] = []
    var asciiHopCount = 0

    init(sources: [InputSourceOption], currentID: String?) {
        self.sources = sources
        self.currentID = currentID
    }

    func enabledKeyboardInputSources() -> [InputSourceOption] {
        sources
    }

    func currentInputSourceID() -> String? {
        currentID
    }

    @discardableResult
    func selectInputSource(id: String) -> Bool {
        selectLog.append(id)
        guard sources.contains(where: { $0.id == id }) else { return false }

        if simulateCJKSwitchQuirk {
            let currentIsASCII = currentID == "com.apple.keylayout.ABC"
            let targetIsASCII = id == "com.apple.keylayout.ABC"
            if !currentIsASCII && !targetIsASCII && currentID != id {
                // Simulate macOS ignoring direct CJK-to-CJK selection
                return true
            }
        }

        currentID = id
        return true
    }

    @discardableResult
    func selectASCIICapableInputSource() -> Bool {
        asciiHopCount += 1
        currentID = "com.apple.keylayout.ABC"
        return true
    }
}

final class AppBehaviorCoreTests: XCTestCase {

    // MARK: - HotKeyConfig

    func testHotKeyConfigFormattingPresetsAndCodable() throws {
        XCTAssertEqual(HotKeyConfig.defaultConfig.displayString, "⇧⌘B")
        XCTAssertTrue(HotKeyConfig.defaultConfig.hasPrimaryModifier)

        let allMods = HotKeyConfig(
            keyCode: HotKeyConfig.keyCodeSpace,
            carbonModifiers: HotKeyConfig.controlMask | HotKeyConfig.optionMask | HotKeyConfig.shiftMask | HotKeyConfig.cmdMask
        )
        XCTAssertEqual(allMods.displayString, "⌃⌥⇧⌘Space")

        let shiftOnly = HotKeyConfig(keyCode: 0, carbonModifiers: HotKeyConfig.shiftMask)
        XCTAssertFalse(shiftOnly.hasPrimaryModifier)
        XCTAssertEqual(shiftOnly.displayString, "⇧A")

        XCTAssertEqual(HotKeyConfig.presets.map(\.config.displayString), ["⇧⌘B", "⌥Space", "⌃⌥B", "⌥⌘L"])

        // Spot-check key display names across categories (letters, numbers, punctuation, function keys, fallback)
        XCTAssertEqual(HotKeyConfig.keyDisplayName(for: 29), "0")
        XCTAssertEqual(HotKeyConfig.keyDisplayName(for: 36), "↩")
        XCTAssertEqual(HotKeyConfig.keyDisplayName(for: 48), "⇥")
        XCTAssertEqual(HotKeyConfig.keyDisplayName(for: 122), "F1")
        XCTAssertEqual(HotKeyConfig.keyDisplayName(for: 111), "F12")
        XCTAssertEqual(HotKeyConfig.keyDisplayName(for: 999), "Key(999)")

        // Codable round-trip
        let data = try JSONEncoder().encode(allMods)
        let decoded = try JSONDecoder().decode(HotKeyConfig.self, from: data)
        XCTAssertEqual(decoded, allMods)
    }

    // MARK: - PanelLayoutCalculator (Normal Desktop vs Full-Screen)

    func testPanelLayoutAnchorsBelowStatusBarAndClampsHorizontally() {
        let panelSize = CGSize(width: 372, height: 430)
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        let visibleFrame = CGRect(x: 0, y: 0, width: 1512, height: 944) // 38pt menu bar

        // Normal middle-right status icon
        let normal = PanelLayoutCalculator.calculateFrame(for: .init(
            panelSize: panelSize,
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame,
            statusButtonFrame: CGRect(x: 1100, y: 948, width: 28, height: 24),
            isStatusWindowVisibleOnScreen: true,
            triggeredByHotKey: true
        ))
        XCTAssertEqual(normal.origin.x, 1114 - 186, accuracy: 0.1)
        XCTAssertEqual(normal.origin.y, 948 - 430 - 6, accuracy: 0.1)

        // Status icon near far right edge -> must clamp inside visibleFrame.maxX - 8
        let rightEdge = PanelLayoutCalculator.calculateFrame(for: .init(
            panelSize: panelSize,
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame,
            statusButtonFrame: CGRect(x: 1480, y: 948, width: 28, height: 24),
            isStatusWindowVisibleOnScreen: true,
            triggeredByHotKey: false
        ))
        XCTAssertEqual(rightEdge.maxX, 1512 - 8, accuracy: 0.1)

        // Status icon near far left edge -> must clamp inside visibleFrame.minX + 8
        let leftEdge = PanelLayoutCalculator.calculateFrame(for: .init(
            panelSize: panelSize,
            screenFrame: screenFrame,
            screenVisibleFrame: visibleFrame,
            statusButtonFrame: CGRect(x: 4, y: 948, width: 28, height: 24),
            isStatusWindowVisibleOnScreen: true,
            triggeredByHotKey: false
        ))
        XCTAssertEqual(leftEdge.minX, 8, accuracy: 0.1)
    }

    func testPanelLayoutCentersSpotlightStyleInFullScreen() {
        let panelSize = CGSize(width: 372, height: 430)
        let screenFrame = CGRect(x: 0, y: 0, width: 1512, height: 982)
        // Full-Screen Space: menu bar is hidden (visibleFrame == screenFrame)
        let fullScreen = PanelLayoutCalculator.calculateFrame(for: .init(
            panelSize: panelSize,
            screenFrame: screenFrame,
            screenVisibleFrame: screenFrame,
            statusButtonFrame: CGRect(x: 1200, y: 982, width: 28, height: 24),
            isStatusWindowVisibleOnScreen: true,
            triggeredByHotKey: true
        ))
        XCTAssertEqual(fullScreen.midX, screenFrame.midX, accuracy: 0.1)
        XCTAssertLessThan(fullScreen.maxY, screenFrame.maxY - 70)

        // Secondary display where status bar window is not visible on this screen
        let secondaryScreen = CGRect(x: 1512, y: 0, width: 1920, height: 1080)
        let secondary = PanelLayoutCalculator.calculateFrame(for: .init(
            panelSize: panelSize,
            screenFrame: secondaryScreen,
            screenVisibleFrame: secondaryScreen,
            statusButtonFrame: nil,
            isStatusWindowVisibleOnScreen: false,
            triggeredByHotKey: true
        ))
        XCTAssertEqual(secondary.midX, secondaryScreen.midX, accuracy: 0.1)
    }

    // MARK: - InputSourceSwitchController (Zhuyin Auto-Switch & Restore)

    @MainActor
    func testDefaultZhuyinDetectionPriority() {
        let withApple = [
            InputSourceOption(id: "com.apple.keylayout.ABC", localizedName: "ABC"),
            InputSourceOption(id: "org.openvanilla.inputmethod.McBopomofo", localizedName: "小麥注音"),
            InputSourceOption(id: "com.apple.inputmethod.TCIM.Zhuyin", localizedName: "Zhuyin – Traditional")
        ]
        XCTAssertEqual(
            InputSourceSwitchController.defaultZhuyinInputSourceID(from: withApple),
            "com.apple.inputmethod.TCIM.Zhuyin"
        )

        let thirdPartyOnly = [
            InputSourceOption(id: "com.apple.keylayout.ABC", localizedName: "ABC"),
            InputSourceOption(id: "org.openvanilla.inputmethod.McBopomofo", localizedName: "小麥注音")
        ]
        XCTAssertEqual(
            InputSourceSwitchController.defaultZhuyinInputSourceID(from: thirdPartyOnly),
            "org.openvanilla.inputmethod.McBopomofo"
        )

        let noZhuyin = [
            InputSourceOption(id: "com.apple.keylayout.ABC", localizedName: "ABC"),
            InputSourceOption(id: "org.openvanilla.inputmethod.OpenVanilla", localizedName: "OpenVanilla")
        ]
        XCTAssertNil(InputSourceSwitchController.defaultZhuyinInputSourceID(from: noZhuyin))
    }

    @MainActor
    func testInputSourceSwitchAndRestoreWithCJKQuirkFallback() async {
        let sources = [
            InputSourceOption(id: "com.apple.keylayout.ABC", localizedName: "ABC"),
            InputSourceOption(id: "com.apple.inputmethod.TCIM.Zhuyin", localizedName: "Zhuyin – Traditional"),
            InputSourceOption(id: "org.openvanilla.inputmethod.OpenVanilla", localizedName: "OpenVanilla")
        ]
        let bridge = MockInputSourceBridge(sources: sources, currentID: "org.openvanilla.inputmethod.OpenVanilla")
        bridge.simulateCJKSwitchQuirk = true

        let controller = InputSourceSwitchController(bridge: bridge, verifyDelayNs: 0, asciiHopDelayNs: 0)
        XCTAssertEqual(controller.enabledKeyboardInputSources().count, 3)
        XCTAssertEqual(controller.defaultZhuyinInputSourceID(), "com.apple.inputmethod.TCIM.Zhuyin")

        // Open panel: capture OpenVanilla -> switch to Zhuyin (triggers ASCII hop due to CJK quirk!)
        controller.capturePreviousInputSourceIfNeeded()
        XCTAssertEqual(controller.savedPreviousSourceID, "org.openvanilla.inputmethod.OpenVanilla")

        controller.switchToLookupInputSource(targetID: "com.apple.inputmethod.TCIM.Zhuyin")
        await controller.waitForPendingSwitch()

        XCTAssertEqual(bridge.currentID, "com.apple.inputmethod.TCIM.Zhuyin")
        XCTAssertEqual(bridge.asciiHopCount, 1)

        // Calling capture again while already open must NOT overwrite saved OpenVanilla
        controller.capturePreviousInputSourceIfNeeded()
        XCTAssertEqual(controller.savedPreviousSourceID, "org.openvanilla.inputmethod.OpenVanilla")

        // Close panel: restore back to OpenVanilla (triggers ASCII hop again!)
        controller.restorePreviousInputSource()
        await controller.waitForPendingSwitch()

        XCTAssertEqual(bridge.currentID, "org.openvanilla.inputmethod.OpenVanilla")
        XCTAssertNil(controller.savedPreviousSourceID)
        XCTAssertEqual(bridge.asciiHopCount, 2)
    }

    @MainActor
    func testInputSourceNoOpWhenAlreadyOnTargetAndClearSaved() async {
        let sources = [
            InputSourceOption(id: "com.apple.inputmethod.TCIM.Zhuyin", localizedName: "Zhuyin – Traditional"),
            InputSourceOption(id: "com.apple.keylayout.ABC", localizedName: "ABC")
        ]
        let bridge = MockInputSourceBridge(sources: sources, currentID: "com.apple.inputmethod.TCIM.Zhuyin")
        let controller = InputSourceSwitchController(bridge: bridge, verifyDelayNs: 0, asciiHopDelayNs: 0)

        controller.switchToLookupInputSource(targetID: "com.apple.inputmethod.TCIM.Zhuyin")
        XCTAssertTrue(bridge.selectLog.isEmpty)

        controller.clearSavedInputSource()
        XCTAssertNil(controller.savedPreviousSourceID)
        controller.restorePreviousInputSource()
        XCTAssertTrue(bridge.selectLog.isEmpty)
    }

    // MARK: - LookupHistory

    func testLookupHistoryDeduplicationFilteringAndCap() {
        var history: [String] = []
        // Ignores empty/whitespace and overlong strings (>6 chars)
        history = LookupHistory.record("   ", into: history)
        history = LookupHistory.record("一二三四五六七", into: history)
        XCTAssertEqual(history, [])

        // Adds trimmed items most-recent-first
        history = LookupHistory.record(" 無 ", into: history)
        history = LookupHistory.record("蝦", into: history)
        history = LookupHistory.record("無", into: history) // moves to front
        XCTAssertEqual(history, ["無", "蝦"])

        // Enforces maxItems cap
        for i in 1...15 {
            history = LookupHistory.record("字\(i)", into: history, maxItems: 12)
        }
        XCTAssertEqual(history.count, 12)
        XCTAssertEqual(history.first, "字15")
        XCTAssertEqual(history.last, "字4")
    }
}
