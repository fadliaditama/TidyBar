import Carbon
import Foundation
import Observation
import ServiceManagement

enum ToggleIconStyle: String, CaseIterable, Identifiable {
    case chevron
    case circleChevron
    case dots
    case bars

    var id: String { rawValue }

    var label: String {
        switch self {
        case .chevron: return "Chevron"
        case .circleChevron: return "Circle Chevron"
        case .dots: return "Dots"
        case .bars: return "Filter Bars"
        }
    }

    var collapsedSymbol: String {
        switch self {
        case .chevron: return "chevron.left"
        case .circleChevron: return "chevron.left.circle"
        case .dots: return "ellipsis"
        case .bars: return "line.3.horizontal.decrease"
        }
    }

    var expandedSymbol: String {
        switch self {
        case .chevron: return "chevron.right"
        case .circleChevron: return "chevron.right.circle"
        case .dots: return "chevron.right"
        case .bars: return "chevron.right"
        }
    }
}

enum HotKeyPreset: String, CaseIterable, Identifiable {
    case controlOptionB
    case controlOptionH
    case commandShiftB
    case controlOptionSpace

    var id: String { rawValue }

    var label: String {
        switch self {
        case .controlOptionB: return "⌃⌥B"
        case .controlOptionH: return "⌃⌥H"
        case .commandShiftB: return "⌘⇧B"
        case .controlOptionSpace: return "⌃⌥Space"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .controlOptionB, .commandShiftB: return UInt32(kVK_ANSI_B)
        case .controlOptionH: return UInt32(kVK_ANSI_H)
        case .controlOptionSpace: return UInt32(kVK_Space)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .controlOptionB, .controlOptionH, .controlOptionSpace:
            return UInt32(controlKey | optionKey)
        case .commandShiftB:
            return UInt32(cmdKey | shiftKey)
        }
    }
}

@MainActor
@Observable
final class AppSettings {
    static let autoHideDelayOptions: [Int] = [5, 10, 15, 30, 60]

    private enum Keys {
        static let autoHideEnabled = "autoHideEnabled"
        static let autoHideDelaySeconds = "autoHideDelaySeconds"
        static let pauseAutoHideInMenuBar = "pauseAutoHideInMenuBar"
        static let hoverToExpandEnabled = "hoverToExpandEnabled"
        static let startCollapsed = "startCollapsed"
        static let mergeWithSystemChevron = "mergeWithSystemChevron"
        static let toggleIconStyle = "toggleIconStyle"
        static let hotKeyEnabled = "hotKeyEnabled"
        static let hotKeyPreset = "hotKeyPreset"
        static let hasOpenedOnce = "hasOpenedOnce"
    }

    private let defaults: UserDefaults

    var autoHideEnabled: Bool {
        didSet {
            defaults.set(autoHideEnabled, forKey: Keys.autoHideEnabled)
            onSettingsChanged?()
        }
    }

    var autoHideDelaySeconds: Int {
        didSet {
            defaults.set(autoHideDelaySeconds, forKey: Keys.autoHideDelaySeconds)
            onSettingsChanged?()
        }
    }

    var pauseAutoHideInMenuBar: Bool {
        didSet {
            defaults.set(pauseAutoHideInMenuBar, forKey: Keys.pauseAutoHideInMenuBar)
        }
    }

    var hoverToExpandEnabled: Bool {
        didSet {
            defaults.set(hoverToExpandEnabled, forKey: Keys.hoverToExpandEnabled)
            onSettingsChanged?()
        }
    }

    var startCollapsed: Bool {
        didSet {
            defaults.set(startCollapsed, forKey: Keys.startCollapsed)
        }
    }

    var mergeWithSystemChevron: Bool {
        didSet {
            defaults.set(mergeWithSystemChevron, forKey: Keys.mergeWithSystemChevron)
            onSettingsChanged?()
        }
    }

    var toggleIconStyle: ToggleIconStyle {
        didSet {
            defaults.set(toggleIconStyle.rawValue, forKey: Keys.toggleIconStyle)
            onSettingsChanged?()
        }
    }

    var hotKeyEnabled: Bool {
        didSet {
            defaults.set(hotKeyEnabled, forKey: Keys.hotKeyEnabled)
            onHotKeyChanged?()
        }
    }

    var hotKeyPreset: HotKeyPreset {
        didSet {
            defaults.set(hotKeyPreset.rawValue, forKey: Keys.hotKeyPreset)
            onHotKeyChanged?()
        }
    }

    var hasOpenedOnce: Bool {
        didSet {
            defaults.set(hasOpenedOnce, forKey: Keys.hasOpenedOnce)
        }
    }

    var launchAtLogin: Bool = false
    var launchAtLoginError: String?

    @ObservationIgnored var onSettingsChanged: (() -> Void)?
    @ObservationIgnored var onHotKeyChanged: (() -> Void)?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults

        if defaults.object(forKey: Keys.autoHideEnabled) == nil {
            self.autoHideEnabled = true
        } else {
            self.autoHideEnabled = defaults.bool(forKey: Keys.autoHideEnabled)
        }

        let storedDelay = defaults.integer(forKey: Keys.autoHideDelaySeconds)
        self.autoHideDelaySeconds = Self.autoHideDelayOptions.contains(storedDelay) ? storedDelay : 10

        if defaults.object(forKey: Keys.pauseAutoHideInMenuBar) == nil {
            self.pauseAutoHideInMenuBar = true
        } else {
            self.pauseAutoHideInMenuBar = defaults.bool(forKey: Keys.pauseAutoHideInMenuBar)
        }

        self.hoverToExpandEnabled = defaults.bool(forKey: Keys.hoverToExpandEnabled)

        if defaults.object(forKey: Keys.startCollapsed) == nil {
            self.startCollapsed = false
        } else {
            self.startCollapsed = defaults.bool(forKey: Keys.startCollapsed)
        }

        if defaults.object(forKey: Keys.mergeWithSystemChevron) == nil {
            self.mergeWithSystemChevron = true
        } else {
            self.mergeWithSystemChevron = defaults.bool(forKey: Keys.mergeWithSystemChevron)
        }

        if let rawStyle = defaults.string(forKey: Keys.toggleIconStyle),
           let parsedStyle = ToggleIconStyle(rawValue: rawStyle) {
            self.toggleIconStyle = parsedStyle
        } else {
            self.toggleIconStyle = .dots
        }

        if defaults.object(forKey: Keys.hotKeyEnabled) == nil {
            self.hotKeyEnabled = true
        } else {
            self.hotKeyEnabled = defaults.bool(forKey: Keys.hotKeyEnabled)
        }

        if let rawPreset = defaults.string(forKey: Keys.hotKeyPreset),
           let parsedPreset = HotKeyPreset(rawValue: rawPreset) {
            self.hotKeyPreset = parsedPreset
        } else {
            self.hotKeyPreset = .controlOptionB
        }

        self.hasOpenedOnce = defaults.bool(forKey: Keys.hasOpenedOnce)
        refreshLaunchAtLoginState()
    }

    func refreshLaunchAtLoginState() {
        launchAtLogin = SMAppService.mainApp.status == .enabled
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        do {
            if enabled {
                try SMAppService.mainApp.register()
            } else {
                try SMAppService.mainApp.unregister()
            }
            refreshLaunchAtLoginState()
        } catch {
            refreshLaunchAtLoginState()
            launchAtLoginError = "Move TidyBar.app to /Applications to enable Launch at Login (\(error.localizedDescription))."
        }
    }
}
