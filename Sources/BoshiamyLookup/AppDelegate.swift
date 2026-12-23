import AppKit
import SwiftUI

/// Borderless floating NSPanel that can appear directly over macOS Full-Screen Spaces
/// (just like Spotlight / Raycast) without switching Spaces, while still supporting
/// full keyboard & CJK IME input.
final class FloatingLookupPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .statusBar
        collectionBehavior = [
            .canJoinAllSpaces,
            .fullScreenAuxiliary,
            .transient,
            .ignoresCycle
        ]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        animationBehavior = .utilityWindow
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let panelSize = NSSize(width: 372, height: 430)

    private var statusItem: NSStatusItem!
    private var panel: FloatingLookupPanel!
    private var viewModel: LookupViewModel!
    private var localKeyMonitor: Any?
    private var globalMouseMonitor: Any?
    private var isSuppressingAutoClose = false
    private var lastAutoCloseTimestamp: TimeInterval = 0

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Menu bar agent app: hide Dock icon
        NSApp.setActivationPolicy(.accessory)

        viewModel = LookupViewModel()

        // Configure Full-Screen-capable Floating Panel
        let panel = FloatingLookupPanel(contentRect: NSRect(origin: .zero, size: panelSize))
        panel.delegate = self

        let hostingController = NSHostingController(
            rootView: PopoverRootView(viewModel: viewModel)
        )
        hostingController.view.wantsLayer = true
        hostingController.view.layer?.backgroundColor = NSColor.clear.cgColor
        panel.contentViewController = hostingController
        self.panel = panel

        // Configure Status Bar Item
        let statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = AppIconRenderer.makeMenuBarIcon()
            button.imagePosition = .imageOnly
            button.toolTip = "無蝦米查碼 (\(viewModel.hotKeyConfig.displayString))"
            button.target = self
            button.action = #selector(handleStatusBarClick(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        }
        self.statusItem = statusItem

        // Wire callbacks
        viewModel.onHotKeyTriggered = { [weak self] in
            self?.togglePanel(triggeredByHotKey: true)
        }
        viewModel.onRequestClosePopover = { [weak self] in
            self?.closePanel(restorePreviousApp: true)
        }
        viewModel.onSetPopoverTransient = { [weak self] isTransient in
            guard let self else { return }
            self.isSuppressingAutoClose = !isTransient
            self.panel.level = isTransient ? .statusBar : .normal
        }

        // Keyboard shortcuts when panel is open (Esc to close, Cmd+, for Settings, Cmd+Q to quit)
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self else { return event }
            if event.keyCode == 53 && self.panel.isVisible { // Escape
                if self.viewModel.showSettings {
                    self.viewModel.showSettings = false
                } else {
                    self.closePanel(restorePreviousApp: true)
                }
                return nil
            }
            if event.modifierFlags.contains(.command) {
                if event.charactersIgnoringModifiers == "," && self.panel.isVisible {
                    self.viewModel.showSettings.toggle()
                    return nil
                }
                if event.charactersIgnoringModifiers == "q" {
                    NSApp.terminate(nil)
                    return nil
                }
            }
            return event
        }

        viewModel.bootstrap()
    }

    func applicationWillTerminate(_ notification: Notification) {
        InputSourceManager.shared.restorePreviousInputSource()
        GlobalHotKeyManager.shared.unregister()
        removeGlobalMouseMonitor()
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
        }
    }

    // MARK: - NSWindowDelegate

    func windowDidResignKey(_ notification: Notification) {
        guard !isSuppressingAutoClose, panel.isVisible else { return }
        lastAutoCloseTimestamp = Date().timeIntervalSinceReferenceDate
        closePanel(restorePreviousApp: false)
    }

    // MARK: - Status Bar Actions

    @objc private func handleStatusBarClick(_ sender: AnyObject?) {
        guard let event = NSApp.currentEvent else {
            togglePanel(triggeredByHotKey: false)
            return
        }

        if event.type == .rightMouseUp || event.modifierFlags.contains(.control) {
            showContextMenu()
        } else {
            // Avoid bounce-reopen if clicking the status bar icon just dismissed the panel via resignKey
            if Date().timeIntervalSinceReferenceDate - lastAutoCloseTimestamp < 0.22 {
                return
            }
            togglePanel(triggeredByHotKey: false)
        }
    }

    private func showContextMenu() {
        let menu = NSMenu()

        let openItem = NSMenuItem(
            title: "開啟查碼視窗（\(viewModel.hotKeyConfig.displayString)）",
            action: #selector(menuOpenPanel),
            keyEquivalent: ""
        )
        openItem.target = self
        menu.addItem(openItem)

        let importItem = NSMenuItem(
            title: "匯入本機 .cin 字碼表…",
            action: #selector(menuImportCin),
            keyEquivalent: ""
        )
        importItem.target = self
        menu.addItem(importItem)

        let settingsItem = NSMenuItem(
            title: "偏好設定…",
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settingsItem.target = self
        menu.addItem(settingsItem)

        menu.addItem(.separator())

        let quitItem = NSMenuItem(
            title: "結束無蝦米查碼",
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitItem.target = self
        menu.addItem(quitItem)

        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func menuOpenPanel() {
        viewModel.showSettings = false
        showPanel(triggeredByHotKey: false)
    }

    @objc private func menuImportCin() {
        showPanel(triggeredByHotKey: false)
        viewModel.openImportPanel()
    }

    @objc private func menuOpenSettings() {
        viewModel.showSettings = true
        showPanel(triggeredByHotKey: false)
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Floating Panel Control

    private func togglePanel(triggeredByHotKey: Bool) {
        if panel.isVisible {
            closePanel(restorePreviousApp: triggeredByHotKey)
        } else {
            if triggeredByHotKey {
                viewModel.showSettings = false
            }
            showPanel(triggeredByHotKey: triggeredByHotKey)
        }
    }

    private func showPanel(triggeredByHotKey: Bool) {
        statusItem.button?.toolTip = "無蝦米查碼 (\(viewModel.hotKeyConfig.displayString))"
        positionPanel(triggeredByHotKey: triggeredByHotKey)

        // Capture the user's current input method BEFORE activating BoshiamyLookup
        if viewModel.autoSwitchInputSource {
            InputSourceManager.shared.capturePreviousInputSourceIfNeeded()
        }

        // Ensure panel is above full-screen spaces and can receive CJK IME input
        panel.level = .statusBar
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        installGlobalMouseMonitor()
        viewModel.didOpenPopover()

        // Switch to preferred lookup input method (default: Zhuyin)
        if viewModel.autoSwitchInputSource && !viewModel.lookupInputSourceID.isEmpty {
            InputSourceManager.shared.switchToLookupInputSource(targetID: viewModel.lookupInputSourceID)
        }
    }

    private func closePanel(restorePreviousApp: Bool) {
        removeGlobalMouseMonitor()
        panel.orderOut(nil)
        if restorePreviousApp {
            // Cleanly hands keyboard focus right back to the full-screen or previous app
            NSApp.hide(nil)
        }
        if viewModel.autoSwitchInputSource {
            InputSourceManager.shared.restorePreviousInputSource()
        } else {
            InputSourceManager.shared.clearSavedInputSource()
        }
    }

    /// Positions the panel right under the status bar icon when the menu bar is visible,
    /// or cleanly at upper-center of the active screen when invoked inside a Full-Screen Space.
    private func positionPanel(triggeredByHotKey: Bool) {
        let mouseLocation = NSEvent.mouseLocation
        let activeScreen = NSScreen.screens.first { NSMouseInRect(mouseLocation, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first

        guard let screen = activeScreen else { return }

        if let button = statusItem.button,
           let buttonWindow = button.window {
            let buttonRect = buttonWindow.convertToScreen(button.frame)
            let menuBarHeight = screen.frame.maxY - screen.visibleFrame.maxY
            let isMenuBarVisibleOnScreen =
                buttonWindow.screen == screen &&
                buttonWindow.isVisible &&
                buttonWindow.occlusionState.contains(.visible) &&
                buttonRect.minY < screen.frame.maxY - 2 &&
                (!triggeredByHotKey || menuBarHeight >= 20)

            if isMenuBarVisibleOnScreen {
                let minX = screen.visibleFrame.minX + 8
                let maxX = screen.visibleFrame.maxX - panelSize.width - 8
                let desiredX = buttonRect.midX - panelSize.width / 2.0
                let clampedX = min(max(desiredX, minX), maxX)
                let y = buttonRect.minY - panelSize.height - 6
                panel.setFrame(NSRect(x: clampedX, y: y, width: panelSize.width, height: panelSize.height), display: true)
                return
            }
        }

        // Full-Screen Space or auto-hidden menu bar: Spotlight-style upper-center overlay
        let x = screen.frame.midX - panelSize.width / 2.0
        let topOffset = max(72.0, screen.frame.height * 0.14)
        let y = screen.frame.maxY - topOffset - panelSize.height
        panel.setFrame(NSRect(x: x, y: max(screen.frame.minY + 24, y), width: panelSize.width, height: panelSize.height), display: true)
    }

    // MARK: - Outside Click Dismissal

    private func installGlobalMouseMonitor() {
        removeGlobalMouseMonitor()
        globalMouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.panel.isVisible, !self.isSuppressingAutoClose else { return }
                let clickPoint = NSEvent.mouseLocation
                if self.panel.frame.contains(clickPoint) { return }
                if let button = self.statusItem.button,
                   let buttonWindow = button.window {
                    let buttonScreenRect = buttonWindow.convertToScreen(button.frame)
                    if buttonScreenRect.contains(clickPoint) { return }
                }
                self.closePanel(restorePreviousApp: false)
            }
        }
    }

    private func removeGlobalMouseMonitor() {
        if let monitor = globalMouseMonitor {
            NSEvent.removeMonitor(monitor)
            globalMouseMonitor = nil
        }
    }
}
