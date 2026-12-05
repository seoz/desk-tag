import SwiftUI

struct PopoverView: View {
    @ObservedObject var monitor: SpaceMonitor
    @ObservedObject var store: SpaceStore
    @ObservedObject var settings: AppSettings

    let focusTrigger: Int
    let onPreviewHUD: () -> Void
    let onOpenSettings: () -> Void
    let onClosePopover: () -> Void
    let onQuit: () -> Void

    @FocusState private var isCurrentNameFocused: Bool

    var body: some View {
        VStack(spacing: 0) {
            // Header + Current Desktop Quick Rename
            currentDesktopSection
                .padding(14)

            Divider()

            // All Desktops List
            ScrollView {
                VStack(alignment: .leading, spacing: 14) {
                    ForEach(monitor.displays) { display in
                        VStack(alignment: .leading, spacing: 6) {
                            if monitor.displays.count > 1 {
                                HStack {
                                    Image(systemName: "display")
                                        .font(.caption)
                                        .foregroundColor(.secondary)
                                    Text(display.displayName)
                                        .font(.caption.weight(.semibold))
                                        .foregroundColor(.secondary)
                                    Spacer()
                                    Text("\(display.regularSpaces.count) desktops")
                                        .font(.caption2)
                                        .foregroundColor(.secondary.opacity(0.8))
                                }
                                .padding(.horizontal, 4)
                            }

                            ForEach(display.regularSpaces) { space in
                                DesktopRowView(
                                    space: space,
                                    isActiveGlobal: space.id == monitor.activeSpace?.id,
                                    store: store
                                )
                            }
                        }
                    }

                    if monitor.displays.isEmpty {
                        Text("No desktops detected.")
                            .font(.subheadline)
                            .foregroundColor(.secondary)
                            .frame(maxWidth: .infinity, alignment: .center)
                            .padding(.vertical, 20)
                    }
                }
                .padding(12)
            }
            .frame(maxHeight: 310)

            Divider()

            // Footer actions
            HStack(spacing: 10) {
                Button(action: onPreviewHUD) {
                    Label("Preview", systemImage: "sparkles")
                }
                .buttonStyle(.borderless)
                .help("Show overlay banner now")

                Spacer()

                Button(action: onOpenSettings) {
                    Label("Settings", systemImage: "gearshape")
                }
                .buttonStyle(.borderless)

                Button(action: onQuit) {
                    Image(systemName: "power")
                        .foregroundColor(.secondary)
                }
                .buttonStyle(.borderless)
                .help("Quit DeskTag")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
        }
        .frame(width: 340)
        .onAppear {
            if focusTrigger > 0 {
                focusCurrentField()
            }
        }
        .onChange(of: focusTrigger) { _ in
            focusCurrentField()
        }
    }

    @ViewBuilder
    private var currentDesktopSection: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text("CURRENT DESKTOP")
                    .font(.caption2.weight(.bold))
                    .foregroundColor(.secondary)
                Spacer()
                if settings.quickRenameHotKeyEnabled {
                    Text(settings.quickRenameHotKey.label)
                        .font(.caption2.monospaced())
                        .foregroundColor(.secondary)
                        .padding(.horizontal, 5)
                        .padding(.vertical, 2)
                        .background(Color.secondary.opacity(0.14))
                        .clipShape(RoundedRectangle(cornerRadius: 4, style: .continuous))
                }
            }

            if let active = monitor.activeSpace {
                let nameBinding = Binding<String>(
                    get: { store.rawName(for: active.id) },
                    set: { store.setName($0, for: active.id) }
                )

                HStack(spacing: 8) {
                    Text(active.isFullScreen ? "FS" : "\(active.index)")
                        .font(.system(size: 13, weight: .bold, design: .rounded))
                        .foregroundColor(store.color(for: active).swiftUIColor ?? .primary)
                        .frame(width: 26, height: 26)
                        .background(
                            (store.color(for: active).swiftUIColor ?? Color.accentColor)
                                .opacity(0.16)
                        )
                        .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))

                    TextField("Name this desktop...", text: nameBinding)
                        .textFieldStyle(.roundedBorder)
                        .focused($isCurrentNameFocused)
                        .onSubmit {
                            store.setName(store.rawName(for: active.id), for: active.id, trim: true)
                            onClosePopover()
                            onPreviewHUD()
                        }

                    ColorPickerMenu(
                        selected: store.color(for: active),
                        onSelect: { store.setColor($0, for: active.id) }
                    )
                }
            } else {
                Text("Switch to a desktop to name it")
                    .font(.subheadline)
                    .foregroundColor(.secondary)
            }
        }
    }

    private func focusCurrentField() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.08) {
            isCurrentNameFocused = true
        }
    }
}

private struct DesktopRowView: View {
    let space: SpaceInfo
    let isActiveGlobal: Bool
    @ObservedObject var store: SpaceStore

    var body: some View {
        let nameBinding = Binding<String>(
            get: { store.rawName(for: space.id) },
            set: { store.setName($0, for: space.id) }
        )

        HStack(spacing: 8) {
            // Desktop Number Badge
            ZStack {
                RoundedRectangle(cornerRadius: 6, style: .continuous)
                    .fill(badgeFill)
                    .frame(width: 24, height: 24)
                Text("\(space.index)")
                    .font(.system(size: 12, weight: .bold, design: .rounded))
                    .foregroundColor(badgeTextColor)
            }

            // Inline editable name
            TextField(space.defaultLabel, text: nameBinding)
                .textFieldStyle(.plain)
                .font(.system(size: 13, weight: space.isCurrentOnDisplay ? .semibold : .regular))
                .padding(.horizontal, 6)
                .padding(.vertical, 4)
                .background(
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.primary.opacity(0.05))
                )

            ColorPickerMenu(
                selected: store.color(for: space),
                onSelect: { store.setColor($0, for: space.id) }
            )

            if space.isCurrentOnDisplay {
                Circle()
                    .fill(isActiveGlobal ? Color.accentColor : Color.secondary.opacity(0.6))
                    .frame(width: 7, height: 7)
                    .help(isActiveGlobal ? "Active desktop" : "Current on this display")
            } else {
                Color.clear.frame(width: 7, height: 7)
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(space.isCurrentOnDisplay ? Color.accentColor.opacity(0.08) : Color.clear)
        )
    }

    private var badgeFill: Color {
        if let color = store.color(for: space).swiftUIColor {
            return color.opacity(0.22)
        }
        return space.isCurrentOnDisplay ? Color.accentColor.opacity(0.18) : Color.primary.opacity(0.08)
    }

    private var badgeTextColor: Color {
        if let color = store.color(for: space).swiftUIColor {
            return color
        }
        return space.isCurrentOnDisplay ? .accentColor : .primary
    }
}

struct ColorPickerMenu: View {
    let selected: SpaceColor
    let onSelect: (SpaceColor) -> Void

    var body: some View {
        Menu {
            ForEach(SpaceColor.allCases) { color in
                Button {
                    onSelect(color)
                } label: {
                    HStack {
                        Text(color.label)
                        if color == selected {
                            Image(systemName: "checkmark")
                        }
                    }
                }
            }
        } label: {
            ZStack {
                Circle()
                    .fill(selected.swiftUIColor ?? Color.secondary.opacity(0.22))
                    .frame(width: 14, height: 14)
                if selected == .none {
                    Circle()
                        .strokeBorder(Color.secondary.opacity(0.5), lineWidth: 1)
                        .frame(width: 14, height: 14)
                }
            }
            .frame(width: 22, height: 22)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .help("Tag color")
    }
}
