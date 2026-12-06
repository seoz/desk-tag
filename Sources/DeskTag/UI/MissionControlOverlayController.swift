import AppKit
import ApplicationServices
import SwiftUI

struct MissionControlLabelPayload: Equatable {
    let spaceID: String
    let title: String
    let desktopNumber: Int?
    let accentColor: SpaceColor
    let isCurrent: Bool
    let isCompact: Bool
    let anchorCenterX: CGFloat
    let anchorY: CGFloat
    let maxWidth: CGFloat
}

private struct MissionControlLabelView: View {
    let payload: MissionControlLabelPayload
    let showNumber: Bool

    private var accentColor: Color? {
        payload.accentColor.swiftUIColor
    }

    var body: some View {
        HStack(spacing: 6) {
            if let accent = accentColor {
                Circle()
                    .fill(accent)
                    .frame(width: 6.5, height: 6.5)
                    .shadow(color: accent.opacity(0.6), radius: 3)
            } else if payload.isCurrent {
                Circle()
                    .fill(Color.accentColor)
                    .frame(width: 6, height: 6)
            }

            if showNumber, let num = payload.desktopNumber {
                Text("\(num)")
                    .font(.system(size: 11, weight: .semibold, design: .rounded))
                    .foregroundColor(accentColor?.opacity(0.95) ?? Color.white.opacity(0.58))
                    .monospacedDigit()
            }

            Text(payload.title)
                .font(.system(size: 12, weight: payload.isCurrent ? .semibold : .medium, design: .default))
                .foregroundColor(Color.white.opacity(0.96))
                .lineLimit(1)
                .truncationMode(.tail)
        }
        .padding(.horizontal, 12)
        .frame(minWidth: 96, maxWidth: payload.maxWidth, minHeight: 24, maxHeight: 24)
        .background(
            ZStack {
                VisualEffectView(
                    material: .popover,
                    blendingMode: .behindWindow,
                    appearanceName: .vibrantDark
                )
                // Soft smoked-glass tint so "Desktop N" underneath is cleanly obscured without looking harsh
                Color(white: 0.08).opacity(payload.isCurrent ? 0.56 : 0.48)
                if let accent = accentColor {
                    accent.opacity(0.16)
                } else if payload.isCurrent {
                    Color.accentColor.opacity(0.16)
                }
            }
        )
        .clipShape(Capsule())
        .overlay(
            Capsule()
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            (accentColor ?? (payload.isCurrent ? Color.accentColor : Color.white)).opacity(payload.isCurrent ? 0.65 : 0.34),
                            Color.white.opacity(0.09)
                        ],
                        startPoint: .top,
                        endPoint: .bottom
                    ),
                    lineWidth: payload.isCurrent ? 1.0 : 0.75
                )
        )
        .shadow(color: Color.black.opacity(0.24), radius: 7, x: 0, y: 2)
        .padding(10) // Room for soft diffused shadow without clipping
    }
}

@MainActor
final class MissionControlOverlayController: ObservableObject {
    @Published private(set) var lastStatus: String = "Waiting for Mission Control…"

    private let monitor: SpaceMonitor
    private let store: SpaceStore
    private let settings: AppSettings

    private var timer: Timer?
    private var isMissionControlActive = false
    private var panelsByKey: [String: NSPanel] = [:]
    private var hostingViewsByKey: [String: NSHostingView<MissionControlLabelView>] = [:]
    private var lastPayloadsByKey: [String: MissionControlLabelPayload] = [:]
    private var hasLoggedDumpThisSession = false

    init(monitor: SpaceMonitor, store: SpaceStore, settings: AppSettings) {
        self.monitor = monitor
        self.store = store
        self.settings = settings
    }

    static func isAccessibilityTrusted() -> Bool {
        AXIsProcessTrusted()
    }

    static func requestAccessibilityPermission() {
        let options = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        _ = AXIsProcessTrustedWithOptions(options)
    }

    static func openAccessibilitySettings() {
        if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility") {
            NSWorkspace.shared.open(url)
        }
    }

    func start() {
        stop()
        guard settings.missionControlLabelsEnabled else { return }
        lastStatus = Self.isAccessibilityTrusted()
            ? "Active — open Mission Control to test"
            : "Accessibility permission not granted"
        scheduleTimer(interval: 0.20)
    }

    func stop() {
        timer?.invalidate()
        timer = nil
        isMissionControlActive = false
        hasLoggedDumpThisSession = false
        hideAllPanels()
        lastStatus = "Disabled"
    }

    func handleSpaceDidChange() {
        if isMissionControlActive {
            hideAllPanels()
            isMissionControlActive = false
            hasLoggedDumpThisSession = false
            scheduleTimer(interval: 0.20)
        }
    }

    private func scheduleTimer(interval: TimeInterval) {
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: interval, repeats: true) { [weak self] _ in
            Task { @MainActor in
                self?.tick()
            }
        }
    }

    private func tick() {
        guard settings.missionControlLabelsEnabled else {
            if !panelsByKey.isEmpty { hideAllPanels() }
            return
        }

        guard Self.isAccessibilityTrusted() else {
            lastStatus = "Accessibility permission not granted"
            if !panelsByKey.isEmpty { hideAllPanels() }
            return
        }

        let detectedItems = scanMissionControlSpaces()
        if detectedItems.isEmpty {
            if isMissionControlActive {
                isMissionControlActive = false
                hasLoggedDumpThisSession = false
                hideAllPanels()
                scheduleTimer(interval: 0.20)
            }
            return
        }

        if !isMissionControlActive {
            isMissionControlActive = true
            scheduleTimer(interval: 0.06)
        }

        // Always refresh Space order while Mission Control is open so reordering,
        // adding, or removing desktops immediately moves their DeskTag labels.
        monitor.refresh(emitChange: false)

        let shownCount = updatePanels(for: detectedItems)
        lastStatus = "Mission Control active: \(detectedItems.count) desktop(s) found, \(shownCount) label(s) shown"
    }

    // MARK: - Accessibility Tree Scanning

    private struct DetectedSpaceItem {
        let title: String
        let axRectAppKit: NSRect
        let spacesBarRectAppKit: NSRect?
        let displayID: String?
        let parsedIndex: Int?
    }

    private func scanMissionControlSpaces() -> [DetectedSpaceItem] {
        // Check both Dock and WindowManager (newer macOS versions split/migrate Mission Control AX nodes).
        let candidateBundleIDs = ["com.apple.dock", "com.apple.WindowManager"]
        let primaryHeight = primaryScreenHeight()
        var results: [DetectedSpaceItem] = []

        for bundleID in candidateBundleIDs {
            let apps = NSRunningApplication.runningApplications(withBundleIdentifier: bundleID)
            for app in apps {
                let appElement = AXUIElementCreateApplication(app.processIdentifier)
                let roots = topLevelContainers(of: appElement)
                for root in roots {
                    if isLikelyMissionControlRoot(root) {
                        if !hasLoggedDumpThisSession {
                            hasLoggedDumpThisSession = true
                            writeDebugDump(bundleID: bundleID, root: root)
                        }
                        collectSpaceElements(
                            from: root,
                            depth: 0,
                            insideSpacesList: false,
                            spacesBarRect: nil,
                            primaryHeight: primaryHeight,
                            into: &results
                        )
                    }
                }
            }
        }

        // Deduplicate items with nearly identical frames (in case both Dock and WindowManager report the same element)
        return deduplicateItems(results)
    }

    private func topLevelContainers(of appElement: AXUIElement) -> [AXUIElement] {
        var containers: [AXUIElement] = []
        if let children = axChildren(of: appElement) {
            containers.append(contentsOf: children)
        }
        if let windows = axElementArrayAttribute(appElement, kAXWindowsAttribute as CFString) {
            containers.append(contentsOf: windows)
        }
        return containers
    }

    private func isLikelyMissionControlRoot(_ element: AXUIElement) -> Bool {
        let id = axStringAttribute(element, kAXIdentifierAttribute as CFString) ?? ""
        let subrole = axStringAttribute(element, kAXSubroleAttribute as CFString) ?? ""
        let desc = axStringAttribute(element, kAXDescriptionAttribute as CFString) ?? ""
        let title = axStringAttribute(element, kAXTitleAttribute as CFString) ?? ""
        let role = axStringAttribute(element, kAXRoleAttribute as CFString) ?? ""

        // Fast-path skip for the normal Dock icon bar when Mission Control is closed
        if role == kAXListRole as String && id.isEmpty && subrole.isEmpty {
            return false
        }

        if id == "mc" || id.hasPrefix("mc.") || subrole == "AXExposeGroup" {
            return true
        }
        if desc.localizedCaseInsensitiveContains("Mission Control") || title.localizedCaseInsensitiveContains("Mission Control") {
            return true
        }
        // Check one level down for "mc" / "mc.display" / "mc.spaces"
        if let children = axChildren(of: element) {
            for child in children {
                let cid = axStringAttribute(child, kAXIdentifierAttribute as CFString) ?? ""
                let csub = axStringAttribute(child, kAXSubroleAttribute as CFString) ?? ""
                if cid == "mc" || cid.hasPrefix("mc.") || csub == "AXExposeGroup" {
                    return true
                }
            }
        }
        return false
    }

    private func collectSpaceElements(
        from element: AXUIElement,
        depth: Int,
        insideSpacesList: Bool,
        spacesBarRect: NSRect?,
        primaryHeight: CGFloat,
        into results: inout [DetectedSpaceItem]
    ) {
        guard depth <= 9 else { return }

        let identifier = axStringAttribute(element, kAXIdentifierAttribute as CFString) ?? ""
        let role = axStringAttribute(element, kAXRoleAttribute as CFString) ?? ""
        let title = axStringAttribute(element, kAXTitleAttribute as CFString)
            ?? axStringAttribute(element, kAXDescriptionAttribute as CFString)
            ?? axStringAttribute(element, kAXHelpAttribute as CFString)
            ?? ""

        // Skip the "+" add-space button
        if identifier.contains("mc.spaces.add") || title.localizedCaseInsensitiveContains("add desktop") {
            return
        }

        // Capture the true Spaces Bar container frame (mc.spaces / mc.spaces.list)
        var currentBarRect = spacesBarRect
        if identifier == "mc.spaces" || identifier == "mc.spaces.list" || identifier.hasSuffix(".spaces.list") {
            if let barFrame = axFrameInAppKit(of: element, primaryHeight: primaryHeight), barFrame.width > 100, barFrame.height >= 20 {
                currentBarRect = barFrame
            }
        }

        let isSpacesListContainer = identifier == "mc.spaces.list" || identifier.hasSuffix(".spaces.list")
        if isSpacesListContainer {
            if let children = axChildren(of: element) {
                for child in children {
                    collectSpaceElements(
                        from: child,
                        depth: depth + 1,
                        insideSpacesList: true,
                        spacesBarRect: currentBarRect,
                        primaryHeight: primaryHeight,
                        into: &results
                    )
                }
            }
            return
        }

        let parsedIndex = parseDesktopNumber(from: title)
        let isInteractiveOrCell = (
            role == kAXButtonRole as String ||
            role == kAXRadioButtonRole as String ||
            role == kAXGroupRole as String ||
            role == "AXStaticText"
        )

        let isSpaceItem: Bool
        if insideSpacesList && isInteractiveOrCell {
            // Direct item inside mc.spaces.list (skip nested tiny close "x" buttons)
            isSpaceItem = !identifier.contains("close") && !title.localizedCaseInsensitiveContains("remove")
        } else if parsedIndex != nil && isInteractiveOrCell {
            isSpaceItem = true
        } else {
            isSpaceItem = false
        }

        if isSpaceItem,
           let frame = axFrameInAppKit(of: element, primaryHeight: primaryHeight),
           frame.width >= 35,
           frame.height >= 14,
           frame.width <= 420,
           frame.height <= 260 {
            let center = NSPoint(x: frame.midX, y: frame.midY)
            let screen = NSScreen.screens.first { $0.frame.contains(center) } ?? NSScreen.main
            let displayID = screen.flatMap { SpaceMonitor.displayUUID(for: $0) }

            results.append(DetectedSpaceItem(
                title: title,
                axRectAppKit: frame,
                spacesBarRectAppKit: currentBarRect,
                displayID: displayID,
                parsedIndex: parsedIndex
            ))
            return
        }

        if let children = axChildren(of: element) {
            for child in children {
                collectSpaceElements(
                    from: child,
                    depth: depth + 1,
                    insideSpacesList: insideSpacesList,
                    spacesBarRect: currentBarRect,
                    primaryHeight: primaryHeight,
                    into: &results
                )
            }
        }
    }

    private func deduplicateItems(_ items: [DetectedSpaceItem]) -> [DetectedSpaceItem] {
        var unique: [DetectedSpaceItem] = []
        for item in items {
            let alreadyExists = unique.contains { existing in
                existing.title == item.title &&
                abs(existing.axRectAppKit.midX - item.axRectAppKit.midX) < 6 &&
                abs(existing.axRectAppKit.midY - item.axRectAppKit.midY) < 6
            }
            if !alreadyExists {
                unique.append(item)
            }
        }
        return unique
    }

    private func parseDesktopNumber(from title: String) -> Int? {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        // Matches "Desktop 1", "Desktop 2", "Space 1", etc.
        let parts = trimmed.split(separator: " ")
        if parts.count >= 2,
           (parts[0].caseInsensitiveCompare("Desktop") == .orderedSame ||
            parts[0].caseInsensitiveCompare("Space") == .orderedSame),
           let num = Int(parts[1]), num > 0 {
            return num
        }
        return nil
    }

    // MARK: - Panel Layout & Rendering

    @discardableResult
    private func updatePanels(for detectedItems: [DetectedSpaceItem]) -> Int {
        var groupedByDisplay: [String: [DetectedSpaceItem]] = [:]
        for item in detectedItems {
            let key = item.displayID ?? monitor.displays.first?.id ?? "default"
            groupedByDisplay[key, default: []].append(item)
        }

        var activeKeys = Set<String>()

        for (displayID, items) in groupedByDisplay {
            guard let display = monitor.displays.first(where: { $0.id == displayID }) ?? monitor.displays.first else {
                continue
            }

            let sortedItems = items.sorted { $0.axRectAppKit.minX < $1.axRectAppKit.minX }
            let regularSpaces = display.regularSpaces

            for (orderIdx, item) in sortedItems.enumerated() {
                let matchedSpace: SpaceInfo?
                if let parsedNum = item.parsedIndex {
                    matchedSpace = regularSpaces.first { $0.index == parsedNum }
                } else if orderIdx < regularSpaces.count {
                    matchedSpace = regularSpaces[orderIdx]
                } else {
                    matchedSpace = nil
                }

                guard let space = matchedSpace else { continue }

                let customName = store.customName(for: space)
                let color = store.color(for: space)
                let hasCustomization = (customName != nil || color != .none)

                if !hasCustomization && !settings.missionControlShowUnnamed {
                    continue
                }

                let labelText = customName ?? space.defaultLabel
                let isCompact = (item.spacesBarRectAppKit?.height ?? item.axRectAppKit.height) <= 55
                let anchor = calculateAnchor(
                    for: item.axRectAppKit,
                    spacesBarRect: item.spacesBarRectAppKit,
                    isCompact: isCompact,
                    placement: settings.missionControlPlacement
                )

                let payload = MissionControlLabelPayload(
                    spaceID: space.id,
                    title: labelText,
                    desktopNumber: settings.missionControlShowNumber ? space.index : nil,
                    accentColor: color,
                    isCurrent: space.isCurrentOnDisplay,
                    isCompact: isCompact,
                    anchorCenterX: anchor.centerX,
                    anchorY: anchor.y,
                    maxWidth: anchor.maxWidth
                )

                let panelKey = "\(displayID)::\(space.id)"
                activeKeys.insert(panelKey)
                showOrUpdatePanel(key: panelKey, payload: payload)
            }
        }

        let staleKeys = Set(panelsByKey.keys).subtracting(activeKeys)
        for key in staleKeys {
            panelsByKey[key]?.orderOut(nil)
            panelsByKey.removeValue(forKey: key)
            hostingViewsByKey.removeValue(forKey: key)
            lastPayloadsByKey.removeValue(forKey: key)
        }

        return activeKeys.count
    }

    private func calculateAnchor(
        for cellRect: NSRect,
        spacesBarRect: NSRect?,
        isCompact: Bool,
        placement: MissionControlLabelPlacement
    ) -> (centerX: CGFloat, y: CGFloat, maxWidth: CGFloat) {
        let pillHeight: CGFloat = 24
        let maxWidth = max(cellRect.width - 14, 130)

        // WindowManager reports AXPosition.x as the visual center X of each Desktop thumbnail
        // (verified: midpoint of Desktop 4 & 5 AXPosition.x == screen midX).
        let centerX: CGFloat = cellRect.width >= 150 ? cellRect.minX : cellRect.midX
        let y: CGFloat

        if let barRect = spacesBarRect {
            if isCompact {
                y = round(barRect.midY - pillHeight / 2)
            } else {
                switch placement {
                case .replaceLabel:
                    y = round(barRect.minY + 5)
                case .onThumbnail:
                    let thumbnailBottom = barRect.minY + 28
                    let thumbnailHeight = max(40, barRect.maxY - thumbnailBottom)
                    y = round(thumbnailBottom + (thumbnailHeight - pillHeight) / 2)
                }
            }
        } else {
            if isCompact {
                y = round(cellRect.midY - pillHeight / 2)
            } else {
                switch placement {
                case .replaceLabel:
                    y = round(cellRect.minY + 5)
                case .onThumbnail:
                    y = round(cellRect.midY - pillHeight / 2 + 8)
                }
            }
        }

        return (centerX: round(centerX), y: y, maxWidth: maxWidth)
    }

    private func showOrUpdatePanel(key: String, payload: MissionControlLabelPayload) {
        if lastPayloadsByKey[key] == payload, let existing = panelsByKey[key], existing.isVisible {
            return
        }

        let panel: NSPanel
        if let existing = panelsByKey[key] {
            panel = existing
        } else {
            panel = makeLabelPanel()
            panelsByKey[key] = panel
        }

        let rootView = MissionControlLabelView(
            payload: payload,
            showNumber: settings.missionControlShowNumber
        )
        let hostingView: NSHostingView<MissionControlLabelView>
        if let existingHosting = hostingViewsByKey[key] {
            existingHosting.rootView = rootView
            hostingView = existingHosting
        } else {
            let newHosting = NSHostingView(rootView: rootView)
            hostingViewsByKey[key] = newHosting
            panel.contentView = newHosting
            hostingView = newHosting
        }

        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let panelWidth = ceil(max(116, fitting.width))
        let panelHeight = ceil(max(44, fitting.height))

        // Account for the 10pt shadow padding around the 24pt pill
        let frame = NSRect(
            x: round(payload.anchorCenterX - panelWidth / 2),
            y: round(payload.anchorY - 10),
            width: panelWidth,
            height: panelHeight
        )

        panel.setFrame(frame, display: true)
        panel.orderFrontRegardless()
        lastPayloadsByKey[key] = payload
    }

    private func makeLabelPanel() -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(x: 0, y: 0, width: 120, height: 24),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.assistiveTechHighWindow)))
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        panel.backgroundColor = .clear
        panel.isOpaque = false
        panel.hasShadow = false
        panel.ignoresMouseEvents = true
        panel.hidesOnDeactivate = false
        return panel
    }

    private func hideAllPanels() {
        for (_, panel) in panelsByKey {
            panel.orderOut(nil)
        }
        panelsByKey.removeAll()
        hostingViewsByKey.removeAll()
        lastPayloadsByKey.removeAll()
    }

    // MARK: - Debug Dump

    private func writeDebugDump(bundleID: String, root: AXUIElement) {
        var lines: [String] = ["=== Mission Control AX Dump (\(bundleID)) ==="]
        dumpElement(root, depth: 0, into: &lines)
        let text = lines.joined(separator: "\n") + "\n"
        try? text.write(toFile: "/tmp/desktag_mc_debug.log", atomically: true, encoding: .utf8)
    }

    private func dumpElement(_ element: AXUIElement, depth: Int, into lines: inout [String]) {
        guard depth <= 7, lines.count < 250 else { return }
        let indent = String(repeating: "  ", count: depth)
        let role = axStringAttribute(element, kAXRoleAttribute as CFString) ?? "?"
        let subrole = axStringAttribute(element, kAXSubroleAttribute as CFString) ?? ""
        let id = axStringAttribute(element, kAXIdentifierAttribute as CFString) ?? ""
        let title = axStringAttribute(element, kAXTitleAttribute as CFString) ?? ""
        let desc = axStringAttribute(element, kAXDescriptionAttribute as CFString) ?? ""
        let frameStr: String
        if let f = axFrameInAppKit(of: element, primaryHeight: primaryScreenHeight()) {
            frameStr = "(\(Int(f.minX)),\(Int(f.minY)) \(Int(f.width))x\(Int(f.height)))"
        } else {
            frameStr = ""
        }
        lines.append("\(indent)\(role) sub=\(subrole) id=\(id) title=\"\(title)\" desc=\"\(desc)\" \(frameStr)")
        if let children = axChildren(of: element) {
            for child in children {
                dumpElement(child, depth: depth + 1, into: &lines)
            }
        }
    }

    // MARK: - AX Helpers

    private func axChildren(of element: AXUIElement) -> [AXUIElement]? {
        axElementArrayAttribute(element, kAXChildrenAttribute as CFString)
    }

    private func axElementArrayAttribute(_ element: AXUIElement, _ attribute: CFString) -> [AXUIElement]? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard err == .success, let array = value as? [AXUIElement] else { return nil }
        return array
    }

    private func axStringAttribute(_ element: AXUIElement, _ attribute: CFString) -> String? {
        var value: CFTypeRef?
        let err = AXUIElementCopyAttributeValue(element, attribute, &value)
        guard err == .success else { return nil }
        return value as? String
    }

    private func axFrameInAppKit(of element: AXUIElement, primaryHeight: CGFloat) -> NSRect? {
        var posRef: CFTypeRef?
        var sizeRef: CFTypeRef?
        guard AXUIElementCopyAttributeValue(element, kAXPositionAttribute as CFString, &posRef) == .success,
              AXUIElementCopyAttributeValue(element, kAXSizeAttribute as CFString, &sizeRef) == .success,
              let posVal = posRef,
              let sizeVal = sizeRef,
              CFGetTypeID(posVal) == AXValueGetTypeID(),
              CFGetTypeID(sizeVal) == AXValueGetTypeID() else {
            return nil
        }

        var point = CGPoint.zero
        var size = CGSize.zero
        guard AXValueGetValue(posVal as! AXValue, .cgPoint, &point),
              AXValueGetValue(sizeVal as! AXValue, .cgSize, &size) else {
            return nil
        }

        let appKitY = primaryHeight - (point.y + size.height)
        return NSRect(x: point.x, y: appKitY, width: size.width, height: size.height)
    }

    private func primaryScreenHeight() -> CGFloat {
        if let primary = NSScreen.screens.first(where: { $0.frame.origin == .zero }) {
            return primary.frame.height
        }
        return NSScreen.screens.first?.frame.height ?? 0
    }
}
