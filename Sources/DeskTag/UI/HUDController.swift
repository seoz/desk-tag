import AppKit
import SwiftUI

@MainActor
final class HUDController {
    private final class HUDPanelEntry {
        let panel: NSPanel
        var hostingView: NSHostingView<HUDView>?
        var dismissWorkItem: DispatchWorkItem?

        init(panel: NSPanel) {
            self.panel = panel
        }
    }

    private var panelsByScreenKey: [String: HUDPanelEntry] = [:]

    func show(
        payload: HUDPayload,
        on screens: [NSScreen],
        settings: AppSettings
    ) {
        let uniqueScreens = deduplicated(screens)
        for screen in uniqueScreens {
            showSingle(payload: payload, on: screen, settings: settings)
        }
    }

    func hideAll() {
        for (_, entry) in panelsByScreenKey {
            entry.dismissWorkItem?.cancel()
            entry.panel.orderOut(nil)
        }
        panelsByScreenKey.removeAll()
    }

    private func showSingle(
        payload: HUDPayload,
        on screen: NSScreen,
        settings: AppSettings
    ) {
        let key = screenKey(for: screen)
        let entry: HUDPanelEntry

        if let existing = panelsByScreenKey[key] {
            entry = existing
            entry.dismissWorkItem?.cancel()
        } else {
            let panel = makePanel()
            entry = HUDPanelEntry(panel: panel)
            panelsByScreenKey[key] = entry
        }

        let hudView = HUDView(
            payload: payload,
            size: settings.overlaySize,
            theme: settings.overlayTheme,
            showNumber: settings.showDesktopNumberInOverlay
        )

        let hostingView: NSHostingView<HUDView>
        if let existingHosting = entry.hostingView {
            existingHosting.rootView = hudView
            hostingView = existingHosting
        } else {
            let newHosting = NSHostingView(rootView: hudView)
            entry.hostingView = newHosting
            entry.panel.contentView = newHosting
            hostingView = newHosting
        }

        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let panelSize = NSSize(
            width: max(180, ceil(fittingSize.width)),
            height: max(90, ceil(fittingSize.height))
        )

        let origin = calculateOrigin(
            panelSize: panelSize,
            screenFrame: screen.visibleFrame,
            position: settings.overlayPosition
        )
        entry.panel.setFrame(NSRect(origin: origin, size: panelSize), display: true)

        let wasVisible = entry.panel.isVisible && entry.panel.alphaValue > 0.05
        if !wasVisible {
            let fadeIn = settings.overlayAnimationSpeed.fadeInDuration
            if fadeIn <= 0.04 {
                entry.panel.alphaValue = 1
                entry.panel.orderFrontRegardless()
            } else {
                entry.panel.alphaValue = 0
                entry.panel.orderFrontRegardless()
                NSAnimationContext.runAnimationGroup { ctx in
                    ctx.duration = fadeIn
                    ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
                    entry.panel.animator().alphaValue = 1
                }
            }
        } else {
            entry.panel.orderFrontRegardless()
            entry.panel.alphaValue = 1
        }

        let fadeOutDuration = settings.overlayAnimationSpeed.fadeOutDuration
        let workItem = DispatchWorkItem { [weak panel = entry.panel] in
            guard let panel else { return }
            NSAnimationContext.runAnimationGroup({ ctx in
                ctx.duration = fadeOutDuration
                ctx.timingFunction = CAMediaTimingFunction(name: .easeIn)
                panel.animator().alphaValue = 0
            }, completionHandler: {
                Task { @MainActor in
                    if panel.alphaValue <= 0.01 {
                        panel.orderOut(nil)
                    }
                }
            })
        }

        entry.dismissWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + settings.overlayDuration, execute: workItem)
    }

    private func makePanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 320, height: 120),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = .statusBar
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        return panel
    }

    private func calculateOrigin(
        panelSize: NSSize,
        screenFrame: NSRect,
        position: OverlayPosition
    ) -> NSPoint {
        let margin: CGFloat = 28
        let x: CGFloat
        let y: CGFloat

        switch position {
        case .topLeft:
            x = screenFrame.minX + margin
            y = screenFrame.maxY - panelSize.height - margin
        case .topCenter:
            x = screenFrame.midX - panelSize.width / 2
            y = screenFrame.maxY - panelSize.height - margin
        case .topRight:
            x = screenFrame.maxX - panelSize.width - margin
            y = screenFrame.maxY - panelSize.height - margin
        case .center:
            x = screenFrame.midX - panelSize.width / 2
            y = screenFrame.midY - panelSize.height / 2
        case .bottomLeft:
            x = screenFrame.minX + margin
            y = screenFrame.minY + margin
        case .bottomCenter:
            x = screenFrame.midX - panelSize.width / 2
            y = screenFrame.minY + margin
        case .bottomRight:
            x = screenFrame.maxX - panelSize.width - margin
            y = screenFrame.minY + margin
        }

        return NSPoint(x: round(x), y: round(y))
    }

    private func screenKey(for screen: NSScreen) -> String {
        if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
            return "\(num.uint32Value)"
        }
        return "\(ObjectIdentifier(screen).hashValue)"
    }

    private func deduplicated(_ screens: [NSScreen]) -> [NSScreen] {
        var seen = Set<String>()
        var result: [NSScreen] = []
        for screen in screens {
            let key = screenKey(for: screen)
            if seen.insert(key).inserted {
                result.append(screen)
            }
        }
        return result
    }
}
