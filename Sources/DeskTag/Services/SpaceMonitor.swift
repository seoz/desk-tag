import AppKit
import CoreGraphics
import Foundation

// Private CoreGraphics Services (SkyLight) declarations used by macOS Space switchers.
private typealias CGSConnectionID = UInt32
private typealias CGSSpaceID = UInt64

@_silgen_name("CGSMainConnectionID")
private func CGSMainConnectionID() -> CGSConnectionID

@_silgen_name("CGSCopyManagedDisplaySpaces")
private func CGSCopyManagedDisplaySpaces(_ cid: CGSConnectionID) -> CFArray

@_silgen_name("CGSGetActiveSpace")
private func CGSGetActiveSpace(_ cid: CGSConnectionID) -> CGSSpaceID

@_silgen_name("CGSCopyActiveMenuBarDisplayIdentifier")
private func CGSCopyActiveMenuBarDisplayIdentifier(_ cid: CGSConnectionID) -> CFString?

@MainActor
final class SpaceMonitor: ObservableObject {
    @Published private(set) var displays: [DisplaySpaces] = []
    @Published private(set) var activeSpace: SpaceInfo?
    @Published private(set) var activeDisplayID: String?

    /// Fired whenever one or more displays switch to a different Space.
    var onSpacesChanged: ([(display: DisplaySpaces, space: SpaceInfo)]) -> Void = { _ in }

    private var previousCurrentSpaceByDisplay: [String: UInt64] = [:]
    private var lastGlobalActiveSpaceID: UInt64 = 0
    private var fastPollTimer: Timer?
    private var observers: [NSObjectProtocol] = []

    init() {
        lastGlobalActiveSpaceID = CGSGetActiveSpace(CGSMainConnectionID())
        refresh(emitChange: false)
        startObserving()
        startFastPoll()
    }

    deinit {
        fastPollTimer?.invalidate()
        for observer in observers {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
            NotificationCenter.default.removeObserver(observer)
        }
    }

    private func startFastPoll() {
        // CGSGetActiveSpace updates immediately when a Space switch begins,
        // ~300-400ms before NSWorkspace.activeSpaceDidChangeNotification fires.
        let timer = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.checkActiveSpaceFast()
            }
        }
        timer.tolerance = 0.015
        RunLoop.main.add(timer, forMode: .common)
        fastPollTimer = timer
    }

    func handleWakeOrUnlock() {
        if fastPollTimer == nil || !(fastPollTimer?.isValid ?? false) {
            startFastPoll()
        }
        refresh(emitChange: false)
    }

    private func checkActiveSpaceFast() {
        let current = CGSGetActiveSpace(CGSMainConnectionID())
        if current != 0 && current != lastGlobalActiveSpaceID {
            lastGlobalActiveSpaceID = current
            refresh(emitChange: true)
        }
    }

    private func startObserving() {
        let wsCenter = NSWorkspace.shared.notificationCenter

        let spaceObserver = wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.refresh(emitChange: true)
            }
        }
        observers.append(spaceObserver)

        let wakeObserver = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh(emitChange: false)
            }
        }
        observers.append(wakeObserver)

        let screenObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor in
                self?.refresh(emitChange: false)
            }
        }
        observers.append(screenObserver)
    }

    func refresh(emitChange: Bool) {
        let cid = CGSMainConnectionID()
        let rawDisplays = CGSCopyManagedDisplaySpaces(cid) as? [[String: Any]] ?? []
        let activeMenuBarDisplay = CGSCopyActiveMenuBarDisplayIdentifier(cid) as String?
        let globalActiveSpaceID = CGSGetActiveSpace(cid)
        if globalActiveSpaceID != 0 {
            lastGlobalActiveSpaceID = globalActiveSpaceID
        }

        let screenLookup = Self.buildScreenLookup()
        let mainDisplayUUID = NSScreen.main.flatMap { Self.displayUUID(for: $0) }

        var parsedDisplays: [DisplaySpaces] = []
        var changedEvents: [(display: DisplaySpaces, space: SpaceInfo)] = []
        var newCurrentMap: [String: UInt64] = [:]

        for (displayIdx, dict) in rawDisplays.enumerated() {
            let displayID = dict["Display Identifier"] as? String ?? "Display-\(displayIdx + 1)"
            let currentSpaceDict = dict["Current Space"] as? [String: Any]
            let currentSpaceID = Self.extractSpaceID(from: currentSpaceDict) ?? 0
            let rawSpaces = dict["Spaces"] as? [[String: Any]] ?? []

            var regularCounter = 0
            var parsedSpaces: [SpaceInfo] = []

            for spaceDict in rawSpaces {
                guard let managedID = Self.extractSpaceID(from: spaceDict) else { continue }
                let uuid = spaceDict["uuid"] as? String ?? ""
                let spaceType = spaceDict["type"] as? Int ?? 0
                let isFullScreen = (spaceType != 0)

                if !isFullScreen {
                    regularCounter += 1
                }

                // Space 1 on macOS often has an empty uuid string; fall back to stable managedSpaceID.
                let stableKey = uuid.isEmpty ? "id:\(managedID)" : "uuid:\(uuid)"

                let info = SpaceInfo(
                    id: stableKey,
                    managedSpaceID: managedID,
                    uuid: uuid,
                    displayID: displayID,
                    index: isFullScreen ? regularCounter : regularCounter,
                    isFullScreen: isFullScreen,
                    isCurrentOnDisplay: (managedID == currentSpaceID)
                )
                parsedSpaces.append(info)
            }

            let screen = screenLookup[displayID]
            let displayName = screen?.localizedName ?? "Display \(displayIdx + 1)"
            let isMain = (displayID == mainDisplayUUID) || (displayIdx == 0 && mainDisplayUUID == nil)

            let displaySpaces = DisplaySpaces(
                id: displayID,
                displayName: displayName,
                isMain: isMain,
                currentSpaceID: currentSpaceID,
                spaces: parsedSpaces
            )
            parsedDisplays.append(displaySpaces)
            newCurrentMap[displayID] = currentSpaceID

            if emitChange,
               let prevID = previousCurrentSpaceByDisplay[displayID],
               prevID != currentSpaceID,
               let newSpace = displaySpaces.currentSpace {
                changedEvents.append((display: displaySpaces, space: newSpace))
            }
        }

        // Preserve previous display entries across transient display disconnects during sleep/unlock
        // so the very first Space switch after a monitor wakes still has a valid prevID.
        for (displayID, spaceID) in newCurrentMap {
            previousCurrentSpaceByDisplay[displayID] = spaceID
        }
        displays = parsedDisplays

        // Determine active display and active space
        let resolvedActiveDisplayID = activeMenuBarDisplay
            ?? parsedDisplays.first(where: { $0.currentSpaceID == globalActiveSpaceID })?.id
            ?? parsedDisplays.first(where: { $0.isMain })?.id
            ?? parsedDisplays.first?.id

        activeDisplayID = resolvedActiveDisplayID

        if let activeDisp = parsedDisplays.first(where: { $0.id == resolvedActiveDisplayID }),
           let current = activeDisp.currentSpace {
            activeSpace = current
        } else {
            activeSpace = parsedDisplays.flatMap(\.spaces).first { $0.managedSpaceID == globalActiveSpaceID }
                ?? parsedDisplays.first?.currentSpace
        }

        if emitChange && !changedEvents.isEmpty {
            onSpacesChanged(changedEvents)
        }
    }

    var allSpaceKeys: Set<String> {
        Set(displays.flatMap { $0.spaces.map(\.id) })
    }

    func screen(for displayID: String) -> NSScreen? {
        let lookup = Self.buildScreenLookup()
        return lookup[displayID] ?? NSScreen.main ?? NSScreen.screens.first
    }

    func screenWithMouse() -> NSScreen? {
        let mouseLoc = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(mouseLoc, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private static func extractSpaceID(from dict: [String: Any]?) -> UInt64? {
        guard let dict else { return nil }
        if let id64 = dict["id64"] as? UInt64 { return id64 }
        if let id64 = dict["id64"] as? Int { return UInt64(id64) }
        if let num = dict["id64"] as? NSNumber { return num.uint64Value }
        if let managed = dict["ManagedSpaceID"] as? UInt64 { return managed }
        if let managed = dict["ManagedSpaceID"] as? Int { return UInt64(managed) }
        if let num = dict["ManagedSpaceID"] as? NSNumber { return num.uint64Value }
        return nil
    }

    private static func buildScreenLookup() -> [String: NSScreen] {
        var result: [String: NSScreen] = [:]
        for screen in NSScreen.screens {
            if let uuid = displayUUID(for: screen) {
                result[uuid] = screen
            }
        }
        return result
    }

    static func displayUUID(for screen: NSScreen) -> String? {
        guard let screenNumber = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber else {
            return nil
        }
        let cgDisplayID = CGDirectDisplayID(screenNumber.uint32Value)
        guard let cfUUID = CGDisplayCreateUUIDFromDisplayID(cgDisplayID)?.takeRetainedValue() else {
            return nil
        }
        return CFUUIDCreateString(nil, cfUUID) as String?
    }
}
