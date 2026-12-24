import CoreGraphics
import Foundation

/// Pure coordinate calculator for positioning the floating lookup panel cleanly
/// below the menu bar icon on normal desktops, or upper-center (Spotlight-style)
/// inside macOS Full-Screen Spaces where the menu bar is hidden.
public enum PanelLayoutCalculator {
    public struct Context: Sendable, Equatable {
        public let panelSize: CGSize
        public let screenFrame: CGRect
        public let screenVisibleFrame: CGRect
        public let statusButtonFrame: CGRect?
        public let isStatusWindowVisibleOnScreen: Bool
        public let triggeredByHotKey: Bool

        public init(
            panelSize: CGSize,
            screenFrame: CGRect,
            screenVisibleFrame: CGRect,
            statusButtonFrame: CGRect?,
            isStatusWindowVisibleOnScreen: Bool,
            triggeredByHotKey: Bool
        ) {
            self.panelSize = panelSize
            self.screenFrame = screenFrame
            self.screenVisibleFrame = screenVisibleFrame
            self.statusButtonFrame = statusButtonFrame
            self.isStatusWindowVisibleOnScreen = isStatusWindowVisibleOnScreen
            self.triggeredByHotKey = triggeredByHotKey
        }
    }

    public static func calculateFrame(for context: Context) -> CGRect {
        let menuBarHeight = context.screenFrame.maxY - context.screenVisibleFrame.maxY

        if let buttonRect = context.statusButtonFrame,
           context.isStatusWindowVisibleOnScreen,
           buttonRect.minY < context.screenFrame.maxY - 2,
           (!context.triggeredByHotKey || menuBarHeight >= 20) {
            let minX = context.screenVisibleFrame.minX + 8
            let maxX = max(minX, context.screenVisibleFrame.maxX - context.panelSize.width - 8)
            let desiredX = buttonRect.midX - context.panelSize.width / 2.0
            let clampedX = min(max(desiredX, minX), maxX)
            let y = max(context.screenVisibleFrame.minY + 8, buttonRect.minY - context.panelSize.height - 6)
            return CGRect(x: clampedX, y: y, width: context.panelSize.width, height: context.panelSize.height)
        }

        // Full-Screen Space or auto-hidden menu bar: Spotlight-style upper-center overlay
        let x = context.screenFrame.midX - context.panelSize.width / 2.0
        let topOffset = max(72.0, context.screenFrame.height * 0.14)
        let desiredY = context.screenFrame.maxY - topOffset - context.panelSize.height
        let clampedY = max(context.screenFrame.minY + 24, desiredY)
        return CGRect(x: x, y: clampedY, width: context.panelSize.width, height: context.panelSize.height)
    }
}
