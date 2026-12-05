import AppKit
import Combine
import SwiftUI

@MainActor
final class MenuBarController: NSObject {
    private let statusItem: NSStatusItem
    private let popover: NSPopover
    private let monitor: SpaceMonitor
    private let store: SpaceStore
    private let settings: AppSettings

    private let onPreviewHUD: () -> Void
    private let onOpenSettings: () -> Void
    private let onQuit: () -> Void

    private var cancellables = Set<AnyCancellable>()
    private var focusTrigger: Int = 0

    init(
        monitor: SpaceMonitor,
        store: SpaceStore,
        settings: AppSettings,
        onPreviewHUD: @escaping () -> Void,
        onOpenSettings: @escaping () -> Void,
        onQuit: @escaping () -> Void
    ) {
        self.monitor = monitor
        self.store = store
        self.settings = settings
        self.onPreviewHUD = onPreviewHUD
        self.onOpenSettings = onOpenSettings
        self.onQuit = onQuit

        self.statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        self.popover = NSPopover()
        super.init()

        popover.behavior = .transient
        popover.animates = true

        if let button = statusItem.button {
            button.target = self
            button.action = #selector(togglePopover(_:))
            button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            button.imagePosition = .imageLeading
        }

        bindUpdates()
        updateStatusItemAppearance()
    }

    private func bindUpdates() {
        monitor.$activeSpace
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItemAppearance() }
            .store(in: &cancellables)

        store.$metadataByKey
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItemAppearance() }
            .store(in: &cancellables)

        settings.$showNameInMenuBar
            .merge(with: settings.$showNumberInMenuBar)
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItemAppearance() }
            .store(in: &cancellables)

        settings.$menuBarMaxChars
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.updateStatusItemAppearance() }
            .store(in: &cancellables)
    }

    func updateStatusItemAppearance() {
        guard let button = statusItem.button else { return }

        let icon = NSImage(systemSymbolName: "rectangle.on.rectangle", accessibilityDescription: "DeskTag")
        icon?.isTemplate = true
        button.image = icon

        guard let space = monitor.activeSpace else {
            button.title = ""
            return
        }

        let customName = store.customName(for: space)
        var parts: [String] = []

        if settings.showNumberInMenuBar && !space.isFullScreen {
            parts.append("\(space.index)")
        }

        if settings.showNameInMenuBar {
            let label = customName ?? (settings.showNumberInMenuBar ? "" : space.defaultLabel)
            if !label.isEmpty {
                let maxChars = max(6, settings.menuBarMaxChars)
                let truncated = label.count > maxChars
                    ? String(label.prefix(maxChars - 1)) + "…"
                    : label
                parts.append(truncated)
            }
        }

        if parts.isEmpty {
            button.title = ""
        } else {
            button.title = " " + parts.joined(separator: " · ")
        }
    }

    @objc private func togglePopover(_ sender: AnyObject?) {
        if let event = NSApp.currentEvent, event.type == .rightMouseUp {
            showContextMenu()
            return
        }

        if popover.isShown {
            closePopover()
        } else {
            openPopover(focusRenameField: false)
        }
    }

    func openPopover(focusRenameField: Bool) {
        monitor.refresh(emitChange: false)
        if focusRenameField {
            focusTrigger += 1
        }
        rebuildPopoverContent()

        guard let button = statusItem.button else { return }
        NSApp.activate(ignoringOtherApps: true)
        popover.show(relativeTo: button.bounds, of: button, preferredEdge: .minY)
        popover.contentViewController?.view.window?.makeKey()
    }

    func closePopover() {
        popover.performClose(nil)
    }

    private func rebuildPopoverContent() {
        let rootView = PopoverView(
            monitor: monitor,
            store: store,
            settings: settings,
            focusTrigger: focusTrigger,
            onPreviewHUD: onPreviewHUD,
            onOpenSettings: { [weak self] in
                self?.closePopover()
                self?.onOpenSettings()
            },
            onClosePopover: { [weak self] in
                self?.closePopover()
            },
            onQuit: onQuit
        )
        popover.contentViewController = NSHostingController(rootView: rootView)
    }

    private func showContextMenu() {
        let menu = NSMenu()
        menu.addItem(withTitle: "Rename Current Desktop", action: #selector(contextRename), keyEquivalent: "")
        menu.addItem(withTitle: "Preview Overlay", action: #selector(contextPreview), keyEquivalent: "")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Settings…", action: #selector(contextSettings), keyEquivalent: ",")
        menu.addItem(.separator())
        menu.addItem(withTitle: "Quit DeskTag", action: #selector(contextQuit), keyEquivalent: "q")
        for item in menu.items {
            item.target = self
        }
        statusItem.menu = menu
        statusItem.button?.performClick(nil)
        statusItem.menu = nil
    }

    @objc private func contextRename() {
        openPopover(focusRenameField: true)
    }

    @objc private func contextPreview() {
        onPreviewHUD()
    }

    @objc private func contextSettings() {
        onOpenSettings()
    }

    @objc private func contextQuit() {
        onQuit()
    }
}
