import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class MenuBarController: NSObject, NSMenuDelegate {
    private enum AutosaveName {
        static let generationKey = "statusItemGeneration"

        static func toggle(generation: Int) -> String { "TidyBar.toggle.g\(generation)" }
        static func separator(generation: Int) -> String { "TidyBar.separator.g\(generation)" }
    }

    private enum Layout {
        static let expandedSeparatorLength: CGFloat = 18
        static let toggleLength: CGFloat = 24
        static let hoverExpandDelay: TimeInterval = 0.16
        static let defaultStatusItemPadding: CGFloat = 16
        static let safetyMargin: CGFloat = 6
    }

    private let settings: AppSettings
    private let onOpenSettings: () -> Void

    @ObservationIgnored private var toggleItem: NSStatusItem?
    @ObservationIgnored private var separatorItem: NSStatusItem?
    @ObservationIgnored private var hoverTrackingArea: NSTrackingArea?
    @ObservationIgnored private var hoverWorkItem: DispatchWorkItem?
    @ObservationIgnored private var autoHideTimer: Timer?
    @ObservationIgnored private var windowObservers: [NSObjectProtocol] = []
    @ObservationIgnored private var screenObserver: NSObjectProtocol?
    @ObservationIgnored private var isContextMenuOpen = false
    @ObservationIgnored private var measuredSeparatorPadding: CGFloat = Layout.defaultStatusItemPadding
    @ObservationIgnored private var hasConfirmedHiddenInOverflow = false
    @ObservationIgnored private var statusItemGeneration: Int = 2

    private(set) var isCollapsed: Bool = false
    private(set) var isSeparatorMisplaced: Bool = false
    private(set) var secondsUntilAutoHide: Int?

    init(settings: AppSettings, onOpenSettings: @escaping () -> Void) {
        self.settings = settings
        self.onOpenSettings = onOpenSettings
        let savedGen = UserDefaults.standard.integer(forKey: AutosaveName.generationKey)
        self.statusItemGeneration = max(2, savedGen)
        UserDefaults.standard.set(self.statusItemGeneration, forKey: AutosaveName.generationKey)
        super.init()
        setupStatusItems()
        installScreenObserver()
        applyInitialState()
    }

    func tearDown() {
        stopAutoHideTimer()
        hoverWorkItem?.cancel()
        removeWindowObservers()
        if let screenObserver {
            NotificationCenter.default.removeObserver(screenObserver)
            self.screenObserver = nil
        }

        if let toggleItem {
            NSStatusBar.system.removeStatusItem(toggleItem)
            self.toggleItem = nil
        }
        if let separatorItem {
            NSStatusBar.system.removeStatusItem(separatorItem)
            self.separatorItem = nil
        }
    }

    func applySettings() {
        updateToggleVisibility()
        updateToggleAppearance()
        updateHoverTracking()

        if !isCollapsed {
            if settings.autoHideEnabled {
                restartAutoHideTimer()
            } else {
                stopAutoHideTimer()
            }
        }
    }

    func toggle() {
        if isCollapsed {
            expand()
        } else {
            collapse()
        }
    }

    func expand() {
        guard let separatorItem else { return }
        hoverWorkItem?.cancel()

        hasConfirmedHiddenInOverflow = false
        isCollapsed = false
        separatorItem.length = Layout.expandedSeparatorLength
        configureExpandedSeparatorButton(separatorItem.button)
        toggleItem?.length = Layout.toggleLength
        updateToggleAppearance()

        // Allow AppKit one pass to lay out the restored windows before measuring.
        DispatchQueue.main.async { [weak self] in
            self?.validateSeparatorOrder()
        }

        if settings.autoHideEnabled {
            restartAutoHideTimer()
        } else {
            stopAutoHideTimer()
        }
    }

    func collapse() {
        guard let separatorItem else { return }
        validateSeparatorOrder()
        updateMeasuredPadding()

        if isSeparatorMisplaced {
            onOpenSettings()
            return
        }

        hoverWorkItem?.cancel()
        stopAutoHideTimer()

        hasConfirmedHiddenInOverflow = false
        isCollapsed = true
        separatorItem.length = computedCollapsedSeparatorLength()
        if let button = separatorItem.button {
            // Keep a 1x1 transparent image so macOS 27 always treats the collapsed divider as an
            // overflowed status item and reliably shows its native "«" chevron in single-button mode.
            button.image = Self.makeTransparentPlaceholderImage()
            button.toolTip = nil
            button.appearsDisabled = true
        }
        updateToggleAppearance()

        // Confirm once WindowServer moves the wide spacer into overflow so that if the user
        // clicks macOS's native "«" overflow chevron, we can expand cleanly with zero blank gap.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self, self.isCollapsed else { return }
            if let window = self.separatorItem?.button?.window,
               !window.occlusionState.contains(.visible) {
                self.hasConfirmedHiddenInOverflow = true
                self.updateToggleVisibility()
            }
        }
    }

    private var isToggleHiddenForSystemChevron: Bool {
        isCollapsed
            && hasConfirmedHiddenInOverflow
            && settings.mergeWithSystemChevron
            && !settings.hoverToExpandEnabled
    }

    private func updateToggleVisibility() {
        guard let toggleItem else { return }
        if isToggleHiddenForSystemChevron {
            toggleItem.length = 0
            toggleItem.button?.image = nil
            toggleItem.button?.toolTip = "Click « to show hidden icons, or right-click here for TidyBar menu"
        } else {
            toggleItem.length = Layout.toggleLength
            updateToggleAppearance()
        }
    }

    /// macOS 26/27 ignores any NSStatusItem whose window frame width exceeds half the screen width
    /// (allowing items to its left to slide right past it). Keeping the total frame width just under
    /// half of the narrowest active screen ensures WindowServer accepts the spacer and hides all
    /// icons to the left of the divider.
    private func computedCollapsedSeparatorLength() -> CGFloat {
        let minScreenWidth = NSScreen.screens
            .map(\.frame.width)
            .filter { $0 > 0 }
            .min() ?? NSScreen.main?.frame.width ?? 1440

        let halfScreen = floor(minScreenWidth / 2.0)
        let padding = max(Layout.defaultStatusItemPadding, ceil(measuredSeparatorPadding))
        return max(300, halfScreen - padding - Layout.safetyMargin)
    }

    private func updateMeasuredPadding() {
        guard !isCollapsed,
              let windowWidth = separatorItem?.button?.window?.frame.width,
              windowWidth > Layout.expandedSeparatorLength else {
            return
        }
        let observed = windowWidth - Layout.expandedSeparatorLength
        if observed >= 0 && observed <= 64 {
            measuredSeparatorPadding = observed
        }
    }

    private func installScreenObserver() {
        screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                guard let self, self.isCollapsed, let separatorItem = self.separatorItem else { return }
                separatorItem.length = self.computedCollapsedSeparatorLength()
            }
        }
    }

    func resetIconOrder() {
        stopAutoHideTimer()
        hoverWorkItem?.cancel()
        removeWindowObservers()

        if let toggleItem {
            NSStatusBar.system.removeStatusItem(toggleItem)
            self.toggleItem = nil
        }
        if let separatorItem {
            NSStatusBar.system.removeStatusItem(separatorItem)
            self.separatorItem = nil
        }

        let defaults = UserDefaults.standard
        defaults.removeObject(forKey: "NSStatusItem Preferred Position \(AutosaveName.toggle(generation: statusItemGeneration))")
        defaults.removeObject(forKey: "NSStatusItem Preferred Position \(AutosaveName.separator(generation: statusItemGeneration))")
        defaults.removeObject(forKey: "NSStatusItem Visible \(AutosaveName.toggle(generation: statusItemGeneration))")
        defaults.removeObject(forKey: "NSStatusItem Visible \(AutosaveName.separator(generation: statusItemGeneration))")

        // macOS 27's MenuBarAgent caches item positions per autosaveName centrally.
        // Incrementing the generation gives both items fresh slots side-by-side.
        statusItemGeneration += 1
        defaults.set(statusItemGeneration, forKey: AutosaveName.generationKey)

        isCollapsed = false
        hasConfirmedHiddenInOverflow = false
        isSeparatorMisplaced = false
        setupStatusItems(staggered: true)

        DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { [weak self] in
            self?.validateSeparatorOrder()
        }
    }

    func validateSeparatorOrder() {
        guard !isCollapsed else { return }
        guard let toggleWindow = toggleItem?.button?.window,
              let separatorWindow = separatorItem?.button?.window else {
            return
        }

        // Only compare when both windows are on the same screen coordinate space.
        if toggleWindow.screen == separatorWindow.screen {
            let toggleX = toggleWindow.frame.origin.x
            let separatorX = separatorWindow.frame.origin.x
            if toggleX > 0 && separatorX > 0 {
                if separatorX > toggleX {
                    // Automatically keep the rightmost item as toggle (>) and leftmost as divider (|).
                    swapItemRoles()
                }
                isSeparatorMisplaced = false
            }
        }
    }

    private func swapItemRoles() {
        guard let currentToggle = toggleItem, let currentSeparator = separatorItem else { return }
        if let existingArea = hoverTrackingArea, let oldButton = currentToggle.button {
            oldButton.removeTrackingArea(existingArea)
            hoverTrackingArea = nil
        }

        toggleItem = currentSeparator
        separatorItem = currentToggle

        toggleItem?.length = Layout.toggleLength
        configureToggleButton(toggleItem?.button)
        separatorItem?.length = Layout.expandedSeparatorLength
        configureExpandedSeparatorButton(separatorItem?.button)

        updateToggleAppearance()
        updateHoverTracking()
        installWindowObservers()
    }

    // MARK: - Setup

    private func setupStatusItems(staggered: Bool = false) {
        let toggleKey = AutosaveName.toggle(generation: statusItemGeneration)
        let separatorKey = AutosaveName.separator(generation: statusItemGeneration)

        // Creating toggle first and separator second places separator to the left of toggle.
        let toggle = NSStatusBar.system.statusItem(withLength: Layout.toggleLength)
        toggle.autosaveName = toggleKey
        configureToggleButton(toggle.button)

        self.toggleItem = toggle
        updateToggleAppearance()
        updateHoverTracking()

        let createSeparator = { [weak self] in
            guard let self else { return }
            let separator = NSStatusBar.system.statusItem(withLength: Layout.expandedSeparatorLength)
            separator.autosaveName = separatorKey
            self.configureExpandedSeparatorButton(separator.button)
            self.separatorItem = separator
            self.installWindowObservers()
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.1) { [weak self] in
                self?.validateSeparatorOrder()
            }
        }

        if staggered {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.12) {
                createSeparator()
            }
        } else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
                createSeparator()
            }
        }
    }

    private func configureToggleButton(_ button: NSStatusBarButton?) {
        guard let button else { return }
        button.target = self
        button.action = #selector(handleToggleClick(_:))
        button.sendAction(on: [.leftMouseUp, .rightMouseUp])
        button.appearsDisabled = false
        button.setAccessibilityLabel("TidyBar menu bar toggle")
    }

    private func applyInitialState() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.35) { [weak self] in
            guard let self else { return }
            self.validateSeparatorOrder()
            if self.settings.startCollapsed && !self.isSeparatorMisplaced {
                self.collapse()
            }
        }
    }

    private func configureExpandedSeparatorButton(_ button: NSStatusBarButton?) {
        guard let button else { return }
        button.image = Self.makeSeparatorImage()
        button.appearsDisabled = false
        button.toolTip = "Hold ⌘ and drag menu bar icons to the left of this divider to hide them."
        button.setAccessibilityLabel("TidyBar hidden icons divider")
        button.target = self
        button.action = #selector(handleSeparatorClick(_:))
        button.sendAction(on: [.rightMouseUp])
    }

    private func updateToggleAppearance() {
        guard let button = toggleItem?.button else { return }
        if isToggleHiddenForSystemChevron {
            button.image = nil
            return
        }
        let symbolName = isCollapsed
            ? settings.toggleIconStyle.collapsedSymbol
            : settings.toggleIconStyle.expandedSymbol

        let config = NSImage.SymbolConfiguration(pointSize: 12, weight: .semibold)
        if let image = NSImage(systemSymbolName: symbolName, accessibilityDescription: "TidyBar")?.withSymbolConfiguration(config) {
            image.isTemplate = true
            button.image = image
        }
        button.toolTip = isCollapsed
            ? "Click to show hidden icons (Right-click for menu)"
            : "Click to hide icons (Right-click for menu)"
    }

    private static func makeTransparentPlaceholderImage() -> NSImage {
        let image = NSImage(size: NSSize(width: 1, height: 1))
        image.isTemplate = true
        return image
    }

    private static func makeSeparatorImage() -> NSImage {
        let size = NSSize(width: 10, height: 18)
        let image = NSImage(size: size, flipped: false) { rect in
            NSColor.labelColor.withAlphaComponent(0.55).setFill()
            let barRect = NSRect(
                x: (rect.width - 1.5) / 2.0,
                y: 3.0,
                width: 1.5,
                height: rect.height - 6.0
            )
            let path = NSBezierPath(roundedRect: barRect, xRadius: 0.75, yRadius: 0.75)
            path.fill()
            return true
        }
        image.isTemplate = true
        return image
    }

    // MARK: - Actions & Context Menu

    @objc private func handleToggleClick(_ sender: NSStatusBarButton) {
        guard let event = NSApp.currentEvent else {
            toggle()
            return
        }

        let isRightClick = event.type == .rightMouseUp
            || (event.type == .leftMouseUp && event.modifierFlags.contains(.control))

        if isRightClick {
            showContextMenu(from: toggleItem)
        } else {
            toggle()
        }
    }

    @objc private func handleSeparatorClick(_ sender: NSStatusBarButton) {
        showContextMenu(from: separatorItem)
    }

    private func showContextMenu(from item: NSStatusItem?) {
        guard let item, let button = item.button else { return }
        validateSeparatorOrder()

        let menu = NSMenu()
        menu.delegate = self

        if isSeparatorMisplaced {
            let warning = NSMenuItem(
                title: "Divider is on the wrong side of toggle",
                action: nil,
                keyEquivalent: ""
            )
            warning.isEnabled = false
            menu.addItem(warning)

            let fixItem = NSMenuItem(
                title: "Reset Icon Order",
                action: #selector(menuResetOrder),
                keyEquivalent: ""
            )
            fixItem.target = self
            menu.addItem(fixItem)
            menu.addItem(.separator())
        } else {
            let toggleTitle = isCollapsed ? "Show Hidden Icons" : "Hide Icons"
            let toggleMenuItem = NSMenuItem(
                title: toggleTitle,
                action: #selector(menuToggle),
                keyEquivalent: ""
            )
            toggleMenuItem.target = self
            menu.addItem(toggleMenuItem)

            if !isCollapsed, let seconds = secondsUntilAutoHide {
                let countdownItem = NSMenuItem(
                    title: "Auto-hiding in \(seconds)s",
                    action: nil,
                    keyEquivalent: ""
                )
                countdownItem.isEnabled = false
                menu.addItem(countdownItem)
            }
            menu.addItem(.separator())
        }

        let settingsMenuItem = NSMenuItem(
            title: "Settings...",
            action: #selector(menuOpenSettings),
            keyEquivalent: ","
        )
        settingsMenuItem.target = self
        menu.addItem(settingsMenuItem)

        let resetMenuItem = NSMenuItem(
            title: "Reset Icon Order",
            action: #selector(menuResetOrder),
            keyEquivalent: ""
        )
        resetMenuItem.target = self
        menu.addItem(resetMenuItem)

        menu.addItem(.separator())

        let quitMenuItem = NSMenuItem(
            title: "Quit TidyBar",
            action: #selector(menuQuit),
            keyEquivalent: "q"
        )
        quitMenuItem.target = self
        menu.addItem(quitMenuItem)

        item.menu = menu
        button.performClick(nil)
        item.menu = nil
    }

    func menuWillOpen(_ menu: NSMenu) {
        isContextMenuOpen = true
    }

    func menuDidClose(_ menu: NSMenu) {
        isContextMenuOpen = false
    }

    @objc private func menuToggle() {
        toggle()
    }

    @objc private func menuOpenSettings() {
        onOpenSettings()
    }

    @objc private func menuResetOrder() {
        resetIconOrder()
    }

    @objc private func menuQuit() {
        NSApp.terminate(nil)
    }

    // MARK: - Hover to Expand

    private func updateHoverTracking() {
        guard let button = toggleItem?.button else { return }

        if let existing = hoverTrackingArea {
            button.removeTrackingArea(existing)
            hoverTrackingArea = nil
        }

        guard settings.hoverToExpandEnabled else {
            hoverWorkItem?.cancel()
            return
        }

        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        button.addTrackingArea(area)
        hoverTrackingArea = area
    }

    @objc func mouseEntered(with event: NSEvent) {
        guard settings.hoverToExpandEnabled, isCollapsed else { return }
        hoverWorkItem?.cancel()

        let workItem = DispatchWorkItem { [weak self] in
            Task { @MainActor in
                guard let self, self.settings.hoverToExpandEnabled, self.isCollapsed else { return }
                self.expand()
            }
        }
        hoverWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + Layout.hoverExpandDelay, execute: workItem)
    }

    @objc func mouseExited(with event: NSEvent) {
        hoverWorkItem?.cancel()
    }

    // MARK: - Smart Auto-Hide Timer

    private func restartAutoHideTimer() {
        stopAutoHideTimer()
        guard settings.autoHideEnabled, !isCollapsed else { return }

        secondsUntilAutoHide = settings.autoHideDelaySeconds
        let timer = Timer(timeInterval: 1.0, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.handleAutoHideTick()
            }
        }
        RunLoop.main.add(timer, forMode: .common)
        autoHideTimer = timer
    }

    private func stopAutoHideTimer() {
        autoHideTimer?.invalidate()
        autoHideTimer = nil
        secondsUntilAutoHide = nil
    }

    private func handleAutoHideTick() {
        guard settings.autoHideEnabled, !isCollapsed else {
            stopAutoHideTimer()
            return
        }

        if isContextMenuOpen || isSettingsWindowVisible() {
            return
        }

        if settings.pauseAutoHideInMenuBar && isPointerNearMenuBar() {
            secondsUntilAutoHide = max(2, secondsUntilAutoHide ?? 2)
            return
        }

        guard let remaining = secondsUntilAutoHide else {
            stopAutoHideTimer()
            return
        }

        if remaining <= 1 {
            collapse()
        } else {
            secondsUntilAutoHide = remaining - 1
        }
    }

    private func isSettingsWindowVisible() -> Bool {
        NSApp.windows.contains { $0.isVisible && $0.title == "TidyBar Settings" }
    }

    private func isPointerNearMenuBar() -> Bool {
        let mouseLocation = NSEvent.mouseLocation
        for screen in NSScreen.screens {
            guard screen.frame.contains(mouseLocation) else { continue }
            let menuBarHeight = max(24.0, screen.frame.maxY - screen.visibleFrame.maxY)
            return mouseLocation.y >= (screen.frame.maxY - menuBarHeight - 10.0)
        }
        return false
    }

    // MARK: - Window Move Observation

    private func installWindowObservers() {
        removeWindowObservers()

        let center = NotificationCenter.default
        let windows = [toggleItem?.button?.window, separatorItem?.button?.window].compactMap { $0 }

        for window in windows {
            let token = center.addObserver(
                forName: NSWindow.didMoveNotification,
                object: window,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.validateSeparatorOrder()
                }
            }
            windowObservers.append(token)
        }

        if let separatorWindow = separatorItem?.button?.window {
            let occlusionToken = center.addObserver(
                forName: NSWindow.didChangeOcclusionStateNotification,
                object: separatorWindow,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in
                    self?.handleSeparatorOcclusionChanged()
                }
            }
            windowObservers.append(occlusionToken)
        }
    }

    private func handleSeparatorOcclusionChanged() {
        guard isCollapsed, let window = separatorItem?.button?.window else { return }
        let isVisible = window.occlusionState.contains(.visible)
        if !isVisible {
            hasConfirmedHiddenInOverflow = true
            updateToggleVisibility()
        } else if hasConfirmedHiddenInOverflow {
            // macOS 27's native "«" overflow toggle revealed our collapsed spacer.
            // Immediately expand so the wide blank spacer collapses back to a clean divider.
            expand()
        }
    }

    private func removeWindowObservers() {
        let center = NotificationCenter.default
        for token in windowObservers {
            center.removeObserver(token)
        }
        windowObservers.removeAll()
    }
}
