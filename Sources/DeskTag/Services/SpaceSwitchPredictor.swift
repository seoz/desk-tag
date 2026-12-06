import AppKit
import ApplicationServices
import Carbon
import Foundation

/// Predicts Space switches at millisecond 0 (right as the desktop slide animation starts)
/// using a passive listen-only CGEventTap at the head of the session event stream.
/// This intercepts Control+Arrow / Control+Number BEFORE Dock consumes them,
/// as well as 3/4-finger trackpad fluid swipe gestures (CGEventType 29).
@MainActor
final class SpaceSwitchPredictor {
    var onPredictedSwitch: ((DisplaySpaces, SpaceInfo) -> Void)?

    private let monitor: SpaceMonitor
    private var eventTap: CFMachPort?
    private var runLoopSource: CFRunLoopSource?
    private var retryTimer: Timer?

    // Tracks rapid consecutive presses (e.g. Ctrl+Right pressed 3 times quickly)
    private var predictedSpaceByDisplay: [String: (spaceID: String, timestamp: Date)] = [:]

    // Tracks active trackpad fluid swipe so we only trigger once per swipe gesture
    private var swipeTriggeredInCurrentGesture = false
    private var accumulatedSwipeX: Double = 0

    private static weak var activeInstance: SpaceSwitchPredictor?

    init(monitor: SpaceMonitor) {
        self.monitor = monitor
    }

    func start() {
        Self.activeInstance = self
        if !installEventTap() {
            scheduleRetryTimer()
        }
    }

    /// Tears down and recreates the session CGEventTap.
    /// Necessary after macOS screen lock/unlock, which can silently invalidate session event taps.
    func reinstallEventTap() {
        stop()
        start()
    }

    /// Verifies the CGEventTap is still installed and enabled, recreating it if macOS disabled it.
    func ensureEventTapActive() {
        if let tap = eventTap {
            if !CGEvent.tapIsEnabled(tap: tap) {
                CGEvent.tapEnable(tap: tap, enable: true)
            }
            if !CGEvent.tapIsEnabled(tap: tap) {
                reinstallEventTap()
            }
        } else {
            start()
        }
    }

    private func scheduleRetryTimer() {
        retryTimer?.invalidate()
        retryTimer = Timer.scheduledTimer(withTimeInterval: 2.0, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.installEventTap() {
                    self.retryTimer?.invalidate()
                    self.retryTimer = nil
                }
            }
        }
    }

    func stop() {
        retryTimer?.invalidate()
        retryTimer = nil
        if let source = runLoopSource {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), source, .commonModes)
            runLoopSource = nil
        }
        if let tap = eventTap {
            CGEvent.tapEnable(tap: tap, enable: false)
            eventTap = nil
        }
        predictedSpaceByDisplay.removeAll()
    }

    func clearPrediction(for displayID: String) {
        predictedSpaceByDisplay.removeValue(forKey: displayID)
    }

    @discardableResult
    private func installEventTap() -> Bool {
        guard eventTap == nil else { return true }
        guard AXIsProcessTrusted() else { return false }

        // Listen to keyDown (10) AND gesture / dock swipe (29)
        let keyDownMask: CGEventMask = (1 << CGEventType.keyDown.rawValue)
        let gestureMask: CGEventMask = (1 << 29)
        let mask = keyDownMask | gestureMask

        let callback: CGEventTapCallBack = { _, type, event, _ in
            if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput {
                MainActor.assumeIsolated {
                    if let tap = SpaceSwitchPredictor.activeInstance?.eventTap {
                        CGEvent.tapEnable(tap: tap, enable: true)
                    }
                }
                return Unmanaged.passUnretained(event)
            }

            if type == .keyDown {
                let flags = event.flags
                let keyCode = Int(event.getIntegerValueField(.keyboardEventKeycode))
                MainActor.assumeIsolated {
                    SpaceSwitchPredictor.activeInstance?.handleCGKeyDown(keyCode: keyCode, flags: flags)
                }
            } else if type.rawValue == 29 {
                // Fluid trackpad gesture (Dock Swipe / Navigation Swipe)
                let subtype = event.getIntegerValueField(CGEventField(rawValue: 55)!)
                let phase = event.getIntegerValueField(CGEventField(rawValue: 132)!)
                let deltaX = event.getDoubleValueField(CGEventField(rawValue: 124)!)
                MainActor.assumeIsolated {
                    SpaceSwitchPredictor.activeInstance?.handleGesture(subtype: subtype, phase: phase, deltaX: deltaX)
                }
            }

            return Unmanaged.passUnretained(event)
        }

        guard let tap = CGEvent.tapCreate(
            tap: .cgSessionEventTap,
            place: .headInsertEventTap,
            options: .listenOnly,
            eventsOfInterest: mask,
            callback: callback,
            userInfo: nil
        ) else {
            return false
        }

        let source = CFMachPortCreateRunLoopSource(kCFAllocatorDefault, tap, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), source, .commonModes)
        CGEvent.tapEnable(tap: tap, enable: true)

        self.eventTap = tap
        self.runLoopSource = source
        return true
    }

    private func handleCGKeyDown(keyCode: Int, flags: CGEventFlags) {
        // Check Control is pressed and Command/Option/Shift are not
        let hasControl = flags.contains(.maskControl)
        let hasOthers = flags.contains(.maskCommand) || flags.contains(.maskAlternate) || flags.contains(.maskShift)
        guard hasControl && !hasOthers else { return }

        if keyCode == kVK_LeftArrow {
            predictRelativeMove(delta: -1)
        } else if keyCode == kVK_RightArrow {
            predictRelativeMove(delta: +1)
        } else if let targetNumber = desktopNumber(forKeyCode: keyCode) {
            predictDirectJump(toIndex: targetNumber)
        }
    }

    private func handleGesture(subtype: Int64, phase: Int64, deltaX: Double) {
        // Subtype 23 = DockSwipe (3/4-finger Spaces swipe), Subtype 6 = NavigationSwipe
        guard subtype == 23 || subtype == 6 else { return }

        // Phase: 1 = Began, 2 = Changed, 4 = Ended, 8 = Cancelled
        if phase == 1 {
            swipeTriggeredInCurrentGesture = false
            accumulatedSwipeX = 0
            return
        }

        if phase == 4 || phase == 8 {
            swipeTriggeredInCurrentGesture = false
            accumulatedSwipeX = 0
            return
        }

        guard !swipeTriggeredInCurrentGesture else { return }

        if abs(deltaX) > 0.001 {
            accumulatedSwipeX += deltaX
            // Trigger as soon as the user commits to a horizontal swipe direction
            if abs(accumulatedSwipeX) >= 0.08 {
                swipeTriggeredInCurrentGesture = true
                // Negative deltaX on trackpad dock swipe moves right (+1), positive moves left (-1)
                let delta = accumulatedSwipeX < 0 ? 1 : -1
                predictRelativeMove(delta: delta)
            }
        }
    }

    private func predictRelativeMove(delta: Int) {
        guard let display = targetDisplay() else { return }
        let spaces = display.spaces
        guard !spaces.isEmpty else { return }

        let baseSpace = currentOrRecentlyPredictedSpace(in: display)
        guard let baseSpace,
              let currentPos = spaces.firstIndex(where: { $0.id == baseSpace.id }) else {
            return
        }

        let targetPos = currentPos + delta
        guard targetPos >= 0 && targetPos < spaces.count else { return }

        let targetSpace = spaces[targetPos]
        predictedSpaceByDisplay[display.id] = (targetSpace.id, Date())
        onPredictedSwitch?(display, targetSpace)
    }

    private func predictDirectJump(toIndex index: Int) {
        guard let display = targetDisplay() else { return }
        guard let targetSpace = display.regularSpaces.first(where: { $0.index == index }) else {
            return
        }
        let current = currentOrRecentlyPredictedSpace(in: display)
        guard current?.id != targetSpace.id else { return }

        predictedSpaceByDisplay[display.id] = (targetSpace.id, Date())
        onPredictedSwitch?(display, targetSpace)
    }

    private func targetDisplay() -> DisplaySpaces? {
        if let mouseScreen = monitor.screenWithMouse(),
           let uuid = SpaceMonitor.displayUUID(for: mouseScreen),
           let display = monitor.displays.first(where: { $0.id == uuid }) {
            return display
        }
        if let activeID = monitor.activeDisplayID,
           let display = monitor.displays.first(where: { $0.id == activeID }) {
            return display
        }
        return monitor.displays.first
    }

    private func currentOrRecentlyPredictedSpace(in display: DisplaySpaces) -> SpaceInfo? {
        if let recent = predictedSpaceByDisplay[display.id],
           Date().timeIntervalSince(recent.timestamp) < 0.85,
           let space = display.spaces.first(where: { $0.id == recent.spaceID }) {
            return space
        }
        return display.currentSpace
    }

    private func desktopNumber(forKeyCode keyCode: Int) -> Int? {
        switch keyCode {
        case kVK_ANSI_1: return 1
        case kVK_ANSI_2: return 2
        case kVK_ANSI_3: return 3
        case kVK_ANSI_4: return 4
        case kVK_ANSI_5: return 5
        case kVK_ANSI_6: return 6
        case kVK_ANSI_7: return 7
        case kVK_ANSI_8: return 8
        case kVK_ANSI_9: return 9
        default: return nil
        }
    }
}
