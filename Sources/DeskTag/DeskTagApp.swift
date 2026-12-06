import AppKit
import Combine
import SwiftUI

@main
@MainActor
final class DeskTagApp: NSObject, NSApplicationDelegate {
    private let settings = AppSettings()
    private let store = SpaceStore()
    private let monitor = SpaceMonitor()
    private let hudController = HUDController()
    private let hotKeyManager = HotKeyManager()

    private var missionControlController: MissionControlOverlayController?
    private var switchPredictor: SpaceSwitchPredictor?
    private var menuBarController: MenuBarController?
    private var settingsWindow: NSWindow?
    private var cancellables = Set<AnyCancellable>()
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var distributedObservers: [NSObjectProtocol] = []
    private var appNapActivity: NSObjectProtocol?
    private var lastShownPredictionByDisplay: [String: (spaceID: String, timestamp: Date)] = [:]

    static func main() {
        let app = NSApplication.shared
        let delegate = DeskTagApp()
        app.delegate = delegate
        app.setActivationPolicy(.accessory)
        app.run()
    }

    func applicationDidFinishLaunching(_ notification: Notification) {
        // Prevent macOS App Nap from throttling Space monitoring and HUD timers after unlock,
        // while still allowing normal system idle sleep.
        appNapActivity = ProcessInfo.processInfo.beginActivity(
            options: [.userInitiatedAllowingIdleSystemSleep],
            reason: "Monitor macOS desktop switches and display switch HUD"
        )

        menuBarController = MenuBarController(
            monitor: monitor,
            store: store,
            settings: settings,
            onPreviewHUD: { [weak self] in self?.previewCurrentDesktopHUD() },
            onOpenSettings: { [weak self] in self?.openSettingsWindow() },
            onQuit: { NSApp.terminate(nil) }
        )

        missionControlController = MissionControlOverlayController(
            monitor: monitor,
            store: store,
            settings: settings
        )

        let predictor = SpaceSwitchPredictor(monitor: monitor)
        predictor.onPredictedSwitch = { [weak self] display, space in
            self?.handlePredictedSpaceSwitch(display: display, space: space)
        }
        predictor.start()
        switchPredictor = predictor

        monitor.onSpacesChanged = { [weak self] events in
            self?.missionControlController?.handleSpaceDidChange()
            self?.handleSpacesChanged(events)
        }

        bindHotKeySettings()
        bindMissionControlSettings()
        observeWakeAndUnlock()
        applyHotKeySetting()
        applyMissionControlSetting()
    }

    private func observeWakeAndUnlock() {
        let wsCenter = NSWorkspace.shared.notificationCenter
        let wakeNames: [Notification.Name] = [
            NSWorkspace.didWakeNotification,
            NSWorkspace.screensDidWakeNotification,
            NSWorkspace.sessionDidBecomeActiveNotification
        ]

        for name in wakeNames {
            let obs = wsCenter.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                MainActor.assumeIsolated {
                    self?.handleSystemWakeOrUnlock()
                }
            }
            lifecycleObservers.append(obs)
        }

        let screenObs = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleScreenParametersChanged()
            }
        }
        lifecycleObservers.append(screenObs)

        let unlockObs = DistributedNotificationCenter.default().addObserver(
            forName: Notification.Name("com.apple.screenIsUnlocked"),
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.handleSystemWakeOrUnlock()
            }
        }
        distributedObservers.append(unlockObs)
    }

    private func handleSystemWakeOrUnlock() {
        lastShownPredictionByDisplay.removeAll()
        hudController.hideAll()
        monitor.handleWakeOrUnlock()
        switchPredictor?.reinstallEventTap()
        menuBarController?.updateStatusItemAppearance()

        // External displays on Mac mini often finish re-enumerating 0.5–1.5s after unlock;
        // re-sync Space state and EventTap once displays settle.
        for delay in [0.5, 1.5] {
            DispatchQueue.main.asyncAfter(deadline: .now() + delay) { [weak self] in
                guard let self else { return }
                self.monitor.handleWakeOrUnlock()
                self.switchPredictor?.ensureEventTapActive()
                self.menuBarController?.updateStatusItemAppearance()
            }
        }
    }

    private func handleScreenParametersChanged() {
        hudController.hideAll()
        monitor.refresh(emitChange: false)
        switchPredictor?.ensureEventTapActive()
        menuBarController?.updateStatusItemAppearance()
    }

    private func bindHotKeySettings() {
        settings.$quickRenameHotKeyEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applyHotKeySetting() }
            .store(in: &cancellables)

        settings.$quickRenameHotKey
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applyHotKeySetting() }
            .store(in: &cancellables)
    }

    private func applyHotKeySetting() {
        if settings.quickRenameHotKeyEnabled {
            hotKeyManager.register(preset: settings.quickRenameHotKey) { [weak self] in
                self?.menuBarController?.openPopover(focusRenameField: true)
            }
        } else {
            hotKeyManager.unregister()
        }
    }

    private func bindMissionControlSettings() {
        settings.$missionControlLabelsEnabled
            .receive(on: RunLoop.main)
            .sink { [weak self] _ in self?.applyMissionControlSetting() }
            .store(in: &cancellables)
    }

    private func applyMissionControlSetting() {
        if settings.missionControlLabelsEnabled {
            missionControlController?.start()
        } else {
            missionControlController?.stop()
        }
    }

    private func handlePredictedSpaceSwitch(display: DisplaySpaces, space: SpaceInfo) {
        guard settings.overlayEnabled else { return }
        lastShownPredictionByDisplay[display.id] = (space.id, Date())
        showHUDIfEligible(display: display, space: space)
    }

    private func handleSpacesChanged(_ events: [(display: DisplaySpaces, space: SpaceInfo)]) {
        guard settings.overlayEnabled else { return }

        for (display, space) in events {
            switchPredictor?.clearPrediction(for: display.id)

            // If we already showed the HUD at animation start for this exact space, don't double-flash.
            if let predicted = lastShownPredictionByDisplay[display.id],
               predicted.spaceID == space.id,
               Date().timeIntervalSince(predicted.timestamp) < 1.5 {
                lastShownPredictionByDisplay.removeValue(forKey: display.id)
                continue
            }

            showHUDIfEligible(display: display, space: space)
        }
    }

    private func showHUDIfEligible(display: DisplaySpaces, space: SpaceInfo) {
        if space.isFullScreen && !settings.showFullScreenInOverlay {
            return
        }

        let customName = store.customName(for: space)
        if customName == nil && !settings.showUnnamedDesktopsInOverlay {
            return
        }

        let payload = HUDPayload(
            title: customName ?? space.defaultLabel,
            desktopNumber: space.isFullScreen ? nil : space.index,
            isFullScreen: space.isFullScreen,
            accentColor: store.color(for: space),
            displaySubtitle: nil
        )

        let targetScreens = resolveScreens(for: display.id)
        hudController.show(payload: payload, on: targetScreens, settings: settings)
    }

    private func previewCurrentDesktopHUD() {
        monitor.refresh(emitChange: false)
        guard let active = monitor.activeSpace else {
            let fallback = HUDPayload(
                title: "Desktop 1",
                desktopNumber: 1,
                isFullScreen: false,
                accentColor: .blue,
                displaySubtitle: nil
            )
            let screens = resolveScreens(for: nil)
            hudController.show(payload: fallback, on: screens, settings: settings)
            return
        }

        let payload = HUDPayload(
            title: store.displayName(for: active),
            desktopNumber: active.isFullScreen ? nil : active.index,
            isFullScreen: active.isFullScreen,
            accentColor: store.color(for: active),
            displaySubtitle: nil
        )
        let screens = resolveScreens(for: active.displayID)
        hudController.show(payload: payload, on: screens, settings: settings)
    }

    private func resolveScreens(for changedDisplayID: String?) -> [NSScreen] {
        switch settings.multiMonitorMode {
        case .changedDisplay:
            if let id = changedDisplayID, let screen = monitor.screen(for: id) {
                return [screen]
            }
            return [monitor.screenWithMouse() ?? NSScreen.main].compactMap { $0 }
        case .activeDisplay:
            return [monitor.screenWithMouse() ?? NSScreen.main].compactMap { $0 }
        case .allDisplays:
            return NSScreen.screens
        }
    }

    private func openSettingsWindow() {
        if let existing = settingsWindow {
            NSApp.activate(ignoringOtherApps: true)
            existing.makeKeyAndOrderFront(nil)
            return
        }

        guard let missionControlController else { return }

        let rootView = SettingsView(
            settings: settings,
            monitor: monitor,
            store: store,
            missionControl: missionControlController,
            onPreviewHUD: { [weak self] in self?.previewCurrentDesktopHUD() }
        )

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 560, height: 480),
            styleMask: [.titled, .closable, .miniaturizable],
            backing: .buffered,
            defer: false
        )
        window.title = "DeskTag Settings"
        window.isReleasedWhenClosed = false
        window.center()
        window.contentView = NSHostingView(rootView: rootView)

        settingsWindow = window
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }
}
