import SwiftUI

@MainActor
private final class SettingsUIState: ObservableObject {
    @Published var pruneMessage: String? = nil
    @Published var confirmResetAll: Bool = false
    @Published var confirmResetDefaults: Bool = false
    @Published var accessibilityGranted: Bool = MissionControlOverlayController.isAccessibilityTrusted()

    func refreshAccessibility() {
        accessibilityGranted = MissionControlOverlayController.isAccessibilityTrusted()
    }
}

struct SettingsView: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var monitor: SpaceMonitor
    @ObservedObject var store: SpaceStore
    @ObservedObject var missionControl: MissionControlOverlayController
    let onPreviewHUD: () -> Void

    @StateObject private var uiState = SettingsUIState()

    var body: some View {
        TabView {
            OverlaySettingsTab(settings: settings, onPreviewHUD: onPreviewHUD)
                .tabItem {
                    Label("Overlay", systemImage: "sparkles.rectangle.stack")
                }

            MissionControlSettingsTab(settings: settings, missionControl: missionControl, uiState: uiState)
                .tabItem {
                    Label("Mission Control", systemImage: "squares.leading.rectangle")
                }

            DesktopsSettingsTab(monitor: monitor, store: store, uiState: uiState)
                .tabItem {
                    Label("Desktops", systemImage: "rectangle.on.rectangle")
                }

            MenuBarSettingsTab(settings: settings)
                .tabItem {
                    Label("Menu Bar", systemImage: "menubar.rectangle")
                }

            GeneralSettingsTab(settings: settings, uiState: uiState)
                .tabItem {
                    Label("General", systemImage: "gearshape")
                }
        }
        .frame(width: 560, height: 480)
    }
}

// MARK: - Overlay Tab

private struct OverlaySettingsTab: View {
    @ObservedObject var settings: AppSettings
    let onPreviewHUD: () -> Void

    var body: some View {
        Form {
            Section {
                Toggle("Show desktop name when switching desktops", isOn: $settings.overlayEnabled)

                HStack {
                    Text("Display duration")
                    Slider(value: $settings.overlayDuration, in: 0.4...5.0, step: 0.1)
                    Text(String(format: "%.1fs", settings.overlayDuration))
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .frame(width: 38, alignment: .trailing)
                }
                .disabled(!settings.overlayEnabled)

                Picker("Screen position", selection: $settings.overlayPosition) {
                    ForEach(OverlayPosition.allCases) { pos in
                        Text(pos.label).tag(pos)
                    }
                }
                .disabled(!settings.overlayEnabled)

                Picker("Size", selection: $settings.overlaySize) {
                    ForEach(OverlaySize.allCases) { size in
                        Text(size.label).tag(size)
                    }
                }
                .disabled(!settings.overlayEnabled)

                Picker("Theme", selection: $settings.overlayTheme) {
                    ForEach(OverlayTheme.allCases) { theme in
                        Text(theme.label).tag(theme)
                    }
                }
                .disabled(!settings.overlayEnabled)

                Picker("Animation speed", selection: $settings.overlayAnimationSpeed) {
                    ForEach(AnimationSpeed.allCases) { speed in
                        Text(speed.label).tag(speed)
                    }
                }
                .disabled(!settings.overlayEnabled)
            } header: {
                Text("Appearance")
            }

            Section {
                Toggle("Show desktop number badge", isOn: $settings.showDesktopNumberInOverlay)
                Toggle("Show overlay for unnamed desktops", isOn: $settings.showUnnamedDesktopsInOverlay)
                Toggle("Show overlay for Full-Screen apps", isOn: $settings.showFullScreenInOverlay)

                Picker("Multi-monitor display", selection: $settings.multiMonitorMode) {
                    ForEach(MultiMonitorMode.allCases) { mode in
                        Text(mode.label).tag(mode)
                    }
                }
            } header: {
                Text("Behavior")
            }
            .disabled(!settings.overlayEnabled)

            Section {
                HStack {
                    Spacer()
                    Button {
                        onPreviewHUD()
                    } label: {
                        Label("Preview Overlay", systemImage: "sparkles")
                    }
                    .controlSize(.large)
                    Spacer()
                }
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - Mission Control Tab

private struct MissionControlSettingsTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var missionControl: MissionControlOverlayController
    @ObservedObject var uiState: SettingsUIState

    var body: some View {
        Form {
            Section {
                Toggle("Show custom desktop names in Mission Control", isOn: $settings.missionControlLabelsEnabled)

                Picker("Label placement", selection: $settings.missionControlPlacement) {
                    ForEach(MissionControlLabelPlacement.allCases) { placement in
                        Text(placement.label).tag(placement)
                    }
                }
                .disabled(!settings.missionControlLabelsEnabled)

                Toggle("Show desktop number badge", isOn: $settings.missionControlShowNumber)
                    .disabled(!settings.missionControlLabelsEnabled)

                Toggle("Show labels for unnamed desktops", isOn: $settings.missionControlShowUnnamed)
                    .disabled(!settings.missionControlLabelsEnabled)

                HStack {
                    Text("Status")
                        .foregroundColor(.secondary)
                    Spacer()
                    Text(missionControl.lastStatus)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }
            } header: {
                Text("Mission Control Labels")
            } footer: {
                Text("Floats click-through labels over the \"Desktop 1, Desktop 2…\" items when Mission Control is open. Works without disabling SIP.")
            }

            Section {
                HStack(spacing: 10) {
                    Image(systemName: uiState.accessibilityGranted ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                        .foregroundColor(uiState.accessibilityGranted ? .green : .orange)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(uiState.accessibilityGranted ? "Accessibility Permission Granted" : "Accessibility Permission Required")
                            .font(.subheadline.weight(.medium))
                        Text(uiState.accessibilityGranted
                             ? "DeskTag can read Mission Control desktop positions."
                             : "Required so DeskTag can detect where Mission Control thumbnails appear on screen.")
                            .font(.caption)
                            .foregroundColor(.secondary)
                    }
                    Spacer()
                }

                HStack {
                    if !uiState.accessibilityGranted {
                        Button("Request Permission") {
                            MissionControlOverlayController.requestAccessibilityPermission()
                            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) {
                                uiState.refreshAccessibility()
                            }
                        }

                        Button("Open System Settings") {
                            MissionControlOverlayController.openAccessibilitySettings()
                        }
                    }

                    Spacer()

                    Button("Re-check") {
                        uiState.refreshAccessibility()
                    }
                }
            } header: {
                Text("Permissions")
            }
        }
        .formStyle(.grouped)
        .onAppear {
            uiState.refreshAccessibility()
        }
        .onChange(of: settings.missionControlLabelsEnabled) { enabled in
            uiState.refreshAccessibility()
            if enabled && !uiState.accessibilityGranted {
                MissionControlOverlayController.requestAccessibilityPermission()
            }
        }
    }
}

// MARK: - Desktops Tab

private struct DesktopsSettingsTab: View {
    @ObservedObject var monitor: SpaceMonitor
    @ObservedObject var store: SpaceStore
    @ObservedObject var uiState: SettingsUIState

    var body: some View {
        VStack(spacing: 0) {
            List {
                ForEach(monitor.displays) { display in
                    Section {
                        ForEach(display.regularSpaces) { space in
                            SettingsDesktopRow(space: space, store: store)
                        }
                    } header: {
                        HStack {
                            Text(display.displayName)
                            Spacer()
                            Text("\(display.regularSpaces.count) desktops")
                                .foregroundColor(.secondary)
                        }
                    }
                }
            }
            .listStyle(.inset)

            Divider()

            HStack {
                if let pruneMessage = uiState.pruneMessage {
                    Text(pruneMessage)
                        .font(.caption)
                        .foregroundColor(.secondary)
                }

                Spacer()

                Button("Refresh") {
                    monitor.refresh(emitChange: false)
                }

                Button("Clean Unused") {
                    let removed = store.pruneUnused(activeKeys: monitor.allSpaceKeys)
                    uiState.pruneMessage = removed == 0
                        ? "No unused desktop names found."
                        : "Removed \(removed) unused desktop name(s)."
                }

                Button("Reset All", role: .destructive) {
                    uiState.confirmResetAll = true
                }
            }
            .padding(12)
        }
        .onAppear {
            monitor.refresh(emitChange: false)
        }
        .alert("Reset all desktop names?", isPresented: $uiState.confirmResetAll) {
            Button("Cancel", role: .cancel) {}
            Button("Reset All", role: .destructive) {
                store.resetAll()
                uiState.pruneMessage = "Cleared all desktop names."
            }
        } message: {
            Text("This removes all custom names and color tags for every desktop.")
        }
    }
}

private struct SettingsDesktopRow: View {
    let space: SpaceInfo
    @ObservedObject var store: SpaceStore

    var body: some View {
        let nameBinding = Binding<String>(
            get: { store.rawName(for: space.id) },
            set: { store.setName($0, for: space.id) }
        )

        HStack(spacing: 10) {
            Text("\(space.index)")
                .font(.system(size: 12, weight: .bold, design: .rounded))
                .foregroundColor(store.color(for: space).swiftUIColor ?? .primary)
                .frame(width: 26, height: 26)
                .background(
                    (store.color(for: space).swiftUIColor ?? Color.secondary)
                        .opacity(0.16)
                )
                .clipShape(RoundedRectangle(cornerRadius: 6, style: .continuous))

            TextField(space.defaultLabel, text: nameBinding)
                .textFieldStyle(.roundedBorder)

            ColorPickerMenu(
                selected: store.color(for: space),
                onSelect: { store.setColor($0, for: space.id) }
            )

            if space.isCurrentOnDisplay {
                Text("Current")
                    .font(.caption2.weight(.semibold))
                    .foregroundColor(.accentColor)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(Color.accentColor.opacity(0.14))
                    .clipShape(Capsule())
            }

            if store.customName(for: space) != nil || store.color(for: space) != .none {
                Button {
                    store.clearMetadata(for: space.id)
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Clear name and color")
            }
        }
        .padding(.vertical, 2)
    }
}

// MARK: - Menu Bar Tab

private struct MenuBarSettingsTab: View {
    @ObservedObject var settings: AppSettings

    var body: some View {
        Form {
            Section {
                Toggle("Show current desktop name in menu bar", isOn: $settings.showNameInMenuBar)
                Toggle("Show desktop number in menu bar", isOn: $settings.showNumberInMenuBar)

                HStack {
                    Text("Maximum name length")
                    Slider(
                        value: Binding(
                            get: { Double(settings.menuBarMaxChars) },
                            set: { settings.menuBarMaxChars = Int($0) }
                        ),
                        in: 8...36,
                        step: 1
                    )
                    Text("\(settings.menuBarMaxChars) chars")
                        .monospacedDigit()
                        .foregroundColor(.secondary)
                        .frame(width: 64, alignment: .trailing)
                }
                .disabled(!settings.showNameInMenuBar)
            } header: {
                Text("Menu Bar Display")
            } footer: {
                Text("Click the DeskTag icon in the menu bar anytime to view or rename any desktop.")
            }
        }
        .formStyle(.grouped)
    }
}

// MARK: - General Tab

private struct GeneralSettingsTab: View {
    @ObservedObject var settings: AppSettings
    @ObservedObject var uiState: SettingsUIState

    var body: some View {
        Form {
            Section {
                Toggle("Launch DeskTag at Login", isOn: Binding(
                    get: { settings.launchAtLogin },
                    set: { settings.setLaunchAtLogin($0) }
                ))

                if let error = settings.launchAtLoginError {
                    Text(error)
                        .font(.caption)
                        .foregroundColor(.orange)
                }
            } header: {
                Text("Startup")
            }

            Section {
                Toggle("Enable Quick Rename shortcut", isOn: $settings.quickRenameHotKeyEnabled)

                Picker("Shortcut", selection: $settings.quickRenameHotKey) {
                    ForEach(HotKeyPreset.allCases) { preset in
                        Text(preset.label).tag(preset)
                    }
                }
                .disabled(!settings.quickRenameHotKeyEnabled)
            } header: {
                Text("Keyboard Shortcut")
            } footer: {
                Text("Pressing this shortcut opens the DeskTag popover with the current desktop's name field focused for instant renaming.")
            }

            Section {
                HStack {
                    Text("DeskTag 1.0.0")
                        .foregroundColor(.secondary)
                    Spacer()
                    Button("Reset Settings to Defaults") {
                        uiState.confirmResetDefaults = true
                    }
                }
            }
        }
        .formStyle(.grouped)
        .onAppear {
            settings.refreshLaunchAtLoginStatus()
        }
        .alert("Reset all settings to defaults?", isPresented: $uiState.confirmResetDefaults) {
            Button("Cancel", role: .cancel) {}
            Button("Reset", role: .destructive) {
                settings.resetDefaults()
            }
        } message: {
            Text("Your saved desktop names will be kept.")
        }
    }
}
