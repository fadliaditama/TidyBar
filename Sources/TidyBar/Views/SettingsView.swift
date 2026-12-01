import Observation
import SwiftUI

enum SettingsTab: Hashable {
    case general
    case guide
}

@MainActor
@Observable
final class SettingsUIState {
    var selectedTab: SettingsTab = .general
    var resetFeedbackVisible = false
}

struct SettingsView: View {
    @Bindable var settings: AppSettings
    @Bindable var uiState: SettingsUIState
    let controller: MenuBarController

    var body: some View {
        TabView(selection: $uiState.selectedTab) {
            generalTab
                .tabItem {
                    Label("General", systemImage: "slider.horizontal.3")
                }
                .tag(SettingsTab.general)

            guideTab
                .tabItem {
                    Label("How to Use", systemImage: "questionmark.circle")
                }
                .tag(SettingsTab.guide)
        }
        .frame(width: 470, height: 530)
        .onAppear {
            settings.refreshLaunchAtLoginState()
            controller.validateSeparatorOrder()
        }
    }

    // MARK: - General Tab

    private var generalTab: some View {
        Form {
            Section {
                MenuBarPreviewCard(
                    isCollapsed: controller.isCollapsed,
                    isMisplaced: controller.isSeparatorMisplaced,
                    iconStyle: settings.toggleIconStyle,
                    secondsUntilAutoHide: controller.secondsUntilAutoHide,
                    onToggle: { controller.toggle() },
                    onResetOrder: triggerResetOrder
                )
            }

            Section("Behavior") {
                Toggle("Auto-hide icons after expanding", isOn: $settings.autoHideEnabled)

                if settings.autoHideEnabled {
                    Picker("Hide after", selection: $settings.autoHideDelaySeconds) {
                        ForEach(AppSettings.autoHideDelayOptions, id: \.self) { seconds in
                            Text("\(seconds) seconds").tag(seconds)
                        }
                    }

                    Toggle("Wait while pointer is in menu bar", isOn: $settings.pauseAutoHideInMenuBar)
                }

                Toggle("Expand when hovering toggle icon", isOn: $settings.hoverToExpandEnabled)
                Toggle("Single button mode (hide TidyBar icon when macOS « is shown)", isOn: $settings.mergeWithSystemChevron)
                    .disabled(settings.hoverToExpandEnabled)
                Toggle("Hide icons automatically on launch", isOn: $settings.startCollapsed)
            }

            Section("Shortcut & Appearance") {
                Toggle("Global keyboard shortcut", isOn: $settings.hotKeyEnabled)

                if settings.hotKeyEnabled {
                    Picker("Toggle shortcut", selection: $settings.hotKeyPreset) {
                        ForEach(HotKeyPreset.allCases) { preset in
                            Text(preset.label).tag(preset)
                        }
                    }
                }

                Picker("Toggle icon", selection: $settings.toggleIconStyle) {
                    ForEach(ToggleIconStyle.allCases) { style in
                        Label(style.label, systemImage: style.collapsedSymbol)
                            .tag(style)
                    }
                }
            }

            Section("System") {
                Toggle(
                    "Launch TidyBar at login",
                    isOn: Binding(
                        get: { settings.launchAtLogin },
                        set: { settings.setLaunchAtLogin($0) }
                    )
                )

                if let error = settings.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }

                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Menu bar icon order")
                        Text("Restores the divider to the left of the toggle button.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    if uiState.resetFeedbackVisible {
                        Text("Reset")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Button("Reset Order", action: triggerResetOrder)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - How to Use Tab

    private var guideTab: some View {
        Form {
            Section("Organizing Your Menu Bar") {
                GuideRow(
                    step: "1",
                    title: "Hold Command (⌘) and drag icons",
                    detail: "While expanded, hold ⌘ on your keyboard and drag any menu bar icon to the left of the vertical divider (|) to mark it as hidden."
                )

                GuideRow(
                    step: "2",
                    title: "Keep essential icons on the right",
                    detail: "Icons placed between the vertical divider (|) and the TidyBar toggle remain visible at all times."
                )

                GuideRow(
                    step: "3",
                    title: "Click, hover, or press your shortcut",
                    detail: "Click the TidyBar icon (or press \(settings.hotKeyPreset.label)) to hide or reveal the left section. Right-click the icon anytime for quick options."
                )
            }

            Section("Troubleshooting") {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Notch & full menu bars")
                        .font(.subheadline.weight(.medium))
                    Text("macOS hides overflow icons behind the notch or active app menu when collapsed. If you accidentally dragged the divider to the right of the toggle icon, TidyBar pauses collapsing so you never lose access.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.vertical, 2)

                HStack {
                    Button("Reset Icon Order", action: triggerResetOrder)
                    Spacer()
                    Button("Quit TidyBar", role: .destructive) {
                        NSApp.terminate(nil)
                    }
                }
            }

            Section {
                HStack {
                    Text("TidyBar")
                        .fontWeight(.medium)
                    Spacer()
                    Text("Version 1.0.0")
                        .foregroundStyle(.secondary)
                }
                .font(.caption)
            }
        }
        .formStyle(.grouped)
    }

    private func triggerResetOrder() {
        controller.resetIconOrder()
        uiState.resetFeedbackVisible = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 2.0) {
            uiState.resetFeedbackVisible = false
        }
    }
}

private struct MenuBarPreviewCard: View {
    let isCollapsed: Bool
    let isMisplaced: Bool
    let iconStyle: ToggleIconStyle
    let secondsUntilAutoHide: Int?
    let onToggle: () -> Void
    let onResetOrder: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            if isMisplaced {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("The divider is to the right of the toggle icon. Reset the order to enable hiding.")
                        .font(.caption)
                    Spacer()
                    Button("Fix", action: onResetOrder)
                        .buttonStyle(.borderedProminent)
                        .controlSize(.small)
                }
                .padding(8)
                .background(.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 8))
            }

            // Mock macOS menu bar strip showing live hidden/visible state.
            HStack(spacing: 10) {
                if !isCollapsed {
                    HStack(spacing: 8) {
                        Image(systemName: "cloud")
                        Image(systemName: "bell")
                        Image(systemName: "music.note")
                    }
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 3)
                    .background(.quaternary.opacity(0.6), in: RoundedRectangle(cornerRadius: 5))
                    .transition(.opacity.combined(with: .scale(scale: 0.92, anchor: .trailing)))

                    Rectangle()
                        .fill(.secondary.opacity(0.6))
                        .frame(width: 1.5, height: 13)
                        .clipShape(Capsule())
                } else {
                    Text("Hidden")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(.quaternary.opacity(0.5), in: RoundedRectangle(cornerRadius: 4))
                }

                Spacer(minLength: 4)

                HStack(spacing: 10) {
                    Image(systemName: "wifi")
                    Image(systemName: "battery.75percent")
                }
                .font(.system(size: 11, weight: .medium))
                .foregroundStyle(.primary)

                Button(action: onToggle) {
                    Image(systemName: isCollapsed ? iconStyle.collapsedSymbol : iconStyle.expandedSymbol)
                        .font(.system(size: 11, weight: .semibold))
                        .frame(width: 24, height: 20)
                }
                .buttonStyle(.bordered)
                .controlSize(.small)
                .help(isCollapsed ? "Show hidden icons" : "Hide icons")
                .accessibilityLabel(isCollapsed ? "Show hidden icons" : "Hide icons")
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(Color(nsColor: .controlBackgroundColor), in: RoundedRectangle(cornerRadius: 8))
            .overlay(
                RoundedRectangle(cornerRadius: 8)
                    .strokeBorder(Color(nsColor: .separatorColor), lineWidth: 1)
            )
            .animation(.easeInOut(duration: 0.16), value: isCollapsed)

            HStack {
                Text(statusLabel)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Spacer()
                Button(isCollapsed ? "Show Icons" : "Hide Icons", action: onToggle)
                    .controlSize(.small)
                    .disabled(isMisplaced)
            }
        }
        .padding(.vertical, 4)
    }

    private var statusLabel: String {
        if isMisplaced {
            return "Paused until icon order is fixed"
        }
        if isCollapsed {
            return "Left icons are hidden"
        }
        if let seconds = secondsUntilAutoHide {
            return "Expanded (auto-hiding in \(seconds)s)"
        }
        return "Expanded (all icons visible)"
    }
}

private struct GuideRow: View {
    let step: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 10) {
            Text(step)
                .font(.caption.weight(.semibold))
                .frame(width: 20, height: 20)
                .background(Color.accentColor.opacity(0.16), in: Circle())
                .foregroundStyle(Color.accentColor)

            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .padding(.vertical, 2)
    }
}
