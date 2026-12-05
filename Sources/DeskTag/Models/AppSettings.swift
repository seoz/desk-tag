import Foundation
import ServiceManagement
import Carbon

enum OverlayPosition: String, Codable, CaseIterable, Identifiable {
    case topLeft = "topLeft"
    case topCenter = "topCenter"
    case topRight = "topRight"
    case center = "center"
    case bottomLeft = "bottomLeft"
    case bottomCenter = "bottomCenter"
    case bottomRight = "bottomRight"

    var id: String { rawValue }

    var label: String {
        switch self {
        case .topLeft: return "Top Left"
        case .topCenter: return "Top Center"
        case .topRight: return "Top Right"
        case .center: return "Center"
        case .bottomLeft: return "Bottom Left"
        case .bottomCenter: return "Bottom Center"
        case .bottomRight: return "Bottom Right"
        }
    }
}

enum OverlaySize: String, Codable, CaseIterable, Identifiable {
    case small
    case medium
    case large
    case extraLarge

    var id: String { rawValue }

    var label: String {
        switch self {
        case .small: return "Small"
        case .medium: return "Medium"
        case .large: return "Large"
        case .extraLarge: return "Extra Large"
        }
    }

    var titleFontSize: CGFloat {
        switch self {
        case .small: return 20
        case .medium: return 28
        case .large: return 38
        case .extraLarge: return 50
        }
    }

    var badgeFontSize: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 14
        case .large: return 17
        case .extraLarge: return 21
        }
    }

    var horizontalPadding: CGFloat {
        switch self {
        case .small: return 20
        case .medium: return 28
        case .large: return 36
        case .extraLarge: return 46
        }
    }

    var verticalPadding: CGFloat {
        switch self {
        case .small: return 12
        case .medium: return 16
        case .large: return 22
        case .extraLarge: return 28
        }
    }

    var cornerRadius: CGFloat {
        switch self {
        case .small: return 14
        case .medium: return 18
        case .large: return 22
        case .extraLarge: return 26
        }
    }
}

enum OverlayTheme: String, Codable, CaseIterable, Identifiable {
    case glass
    case dark
    case light
    case minimal

    var id: String { rawValue }

    var label: String {
        switch self {
        case .glass: return "System Glass"
        case .dark: return "Dark Frosted"
        case .light: return "Light Frosted"
        case .minimal: return "Minimal Pill"
        }
    }
}

enum AnimationSpeed: String, Codable, CaseIterable, Identifiable {
    case fast
    case normal
    case slow

    var id: String { rawValue }

    var label: String {
        switch self {
        case .fast: return "Fast"
        case .normal: return "Normal"
        case .slow: return "Slow"
        }
    }

    var fadeInDuration: Double {
        switch self {
        case .fast: return 0.03
        case .normal: return 0.07
        case .slow: return 0.18
        }
    }

    var fadeOutDuration: Double {
        switch self {
        case .fast: return 0.12
        case .normal: return 0.24
        case .slow: return 0.40
        }
    }
}

enum MultiMonitorMode: String, Codable, CaseIterable, Identifiable {
    case changedDisplay
    case activeDisplay
    case allDisplays

    var id: String { rawValue }

    var label: String {
        switch self {
        case .changedDisplay: return "Display That Switched"
        case .activeDisplay: return "Display With Mouse"
        case .allDisplays: return "All Displays"
        }
    }
}

enum MissionControlLabelPlacement: String, Codable, CaseIterable, Identifiable {
    case replaceLabel
    case onThumbnail

    var id: String { rawValue }

    var label: String {
        switch self {
        case .replaceLabel: return "Over \"Desktop N\" Label"
        case .onThumbnail: return "Centered on Thumbnail"
        }
    }
}

enum HotKeyPreset: String, Codable, CaseIterable, Identifiable {
    case controlOptionR
    case controlOptionD
    case commandShiftD
    case commandOptionR

    var id: String { rawValue }

    var label: String {
        switch self {
        case .controlOptionR: return "⌃⌥R"
        case .controlOptionD: return "⌃⌥D"
        case .commandShiftD: return "⌘⇧D"
        case .commandOptionR: return "⌘⌥R"
        }
    }

    var keyCode: UInt32 {
        switch self {
        case .controlOptionR, .commandOptionR:
            return UInt32(kVK_ANSI_R)
        case .controlOptionD, .commandShiftD:
            return UInt32(kVK_ANSI_D)
        }
    }

    var modifiers: UInt32 {
        switch self {
        case .controlOptionR, .controlOptionD:
            return UInt32(controlKey | optionKey)
        case .commandShiftD:
            return UInt32(cmdKey | shiftKey)
        case .commandOptionR:
            return UInt32(cmdKey | optionKey)
        }
    }
}

@MainActor
final class AppSettings: ObservableObject {
    private let defaults = UserDefaults.standard

    // MARK: - Overlay Settings
    @Published var overlayEnabled: Bool {
        didSet { defaults.set(overlayEnabled, forKey: Keys.overlayEnabled) }
    }

    @Published var overlayDuration: Double {
        didSet { defaults.set(overlayDuration, forKey: Keys.overlayDuration) }
    }

    @Published var overlayPosition: OverlayPosition {
        didSet { defaults.set(overlayPosition.rawValue, forKey: Keys.overlayPosition) }
    }

    @Published var overlaySize: OverlaySize {
        didSet { defaults.set(overlaySize.rawValue, forKey: Keys.overlaySize) }
    }

    @Published var overlayTheme: OverlayTheme {
        didSet { defaults.set(overlayTheme.rawValue, forKey: Keys.overlayTheme) }
    }

    @Published var overlayAnimationSpeed: AnimationSpeed {
        didSet { defaults.set(overlayAnimationSpeed.rawValue, forKey: Keys.overlayAnimationSpeed) }
    }

    @Published var showDesktopNumberInOverlay: Bool {
        didSet { defaults.set(showDesktopNumberInOverlay, forKey: Keys.showDesktopNumberInOverlay) }
    }

    @Published var showUnnamedDesktopsInOverlay: Bool {
        didSet { defaults.set(showUnnamedDesktopsInOverlay, forKey: Keys.showUnnamedDesktopsInOverlay) }
    }

    @Published var showFullScreenInOverlay: Bool {
        didSet { defaults.set(showFullScreenInOverlay, forKey: Keys.showFullScreenInOverlay) }
    }

    @Published var multiMonitorMode: MultiMonitorMode {
        didSet { defaults.set(multiMonitorMode.rawValue, forKey: Keys.multiMonitorMode) }
    }

    // MARK: - Menu Bar Settings
    @Published var showNameInMenuBar: Bool {
        didSet { defaults.set(showNameInMenuBar, forKey: Keys.showNameInMenuBar) }
    }

    @Published var showNumberInMenuBar: Bool {
        didSet { defaults.set(showNumberInMenuBar, forKey: Keys.showNumberInMenuBar) }
    }

    @Published var menuBarMaxChars: Int {
        didSet { defaults.set(menuBarMaxChars, forKey: Keys.menuBarMaxChars) }
    }

    // MARK: - General Settings
    @Published var quickRenameHotKeyEnabled: Bool {
        didSet { defaults.set(quickRenameHotKeyEnabled, forKey: Keys.quickRenameHotKeyEnabled) }
    }

    @Published var quickRenameHotKey: HotKeyPreset {
        didSet { defaults.set(quickRenameHotKey.rawValue, forKey: Keys.quickRenameHotKey) }
    }

    // MARK: - Mission Control Settings
    @Published var missionControlLabelsEnabled: Bool {
        didSet { defaults.set(missionControlLabelsEnabled, forKey: Keys.missionControlLabelsEnabled) }
    }

    @Published var missionControlPlacement: MissionControlLabelPlacement {
        didSet { defaults.set(missionControlPlacement.rawValue, forKey: Keys.missionControlPlacement) }
    }

    @Published var missionControlShowNumber: Bool {
        didSet { defaults.set(missionControlShowNumber, forKey: Keys.missionControlShowNumber) }
    }

    @Published var missionControlShowUnnamed: Bool {
        didSet { defaults.set(missionControlShowUnnamed, forKey: Keys.missionControlShowUnnamed) }
    }

    @Published var launchAtLogin: Bool = false
    @Published var launchAtLoginError: String? = nil

    private enum Keys {
        static let overlayEnabled = "DeskTag.overlayEnabled"
        static let overlayDuration = "DeskTag.overlayDuration"
        static let overlayPosition = "DeskTag.overlayPosition"
        static let overlaySize = "DeskTag.overlaySize"
        static let overlayTheme = "DeskTag.overlayTheme"
        static let overlayAnimationSpeed = "DeskTag.overlayAnimationSpeed"
        static let showDesktopNumberInOverlay = "DeskTag.showDesktopNumberInOverlay"
        static let showUnnamedDesktopsInOverlay = "DeskTag.showUnnamedDesktopsInOverlay"
        static let showFullScreenInOverlay = "DeskTag.showFullScreenInOverlay"
        static let multiMonitorMode = "DeskTag.multiMonitorMode"
        static let showNameInMenuBar = "DeskTag.showNameInMenuBar"
        static let showNumberInMenuBar = "DeskTag.showNumberInMenuBar"
        static let menuBarMaxChars = "DeskTag.menuBarMaxChars"
        static let quickRenameHotKeyEnabled = "DeskTag.quickRenameHotKeyEnabled"
        static let quickRenameHotKey = "DeskTag.quickRenameHotKey"
        static let missionControlLabelsEnabled = "DeskTag.missionControlLabelsEnabled"
        static let missionControlPlacement = "DeskTag.missionControlPlacement"
        static let missionControlShowNumber = "DeskTag.missionControlShowNumber"
        static let missionControlShowUnnamed = "DeskTag.missionControlShowUnnamed"
    }

    init() {
        self.overlayEnabled = defaults.object(forKey: Keys.overlayEnabled) as? Bool ?? true
        self.overlayDuration = defaults.object(forKey: Keys.overlayDuration) as? Double ?? 1.4
        self.overlayPosition = OverlayPosition(rawValue: defaults.string(forKey: Keys.overlayPosition) ?? "") ?? .center
        self.overlaySize = OverlaySize(rawValue: defaults.string(forKey: Keys.overlaySize) ?? "") ?? .medium
        self.overlayTheme = OverlayTheme(rawValue: defaults.string(forKey: Keys.overlayTheme) ?? "") ?? .glass
        self.overlayAnimationSpeed = AnimationSpeed(rawValue: defaults.string(forKey: Keys.overlayAnimationSpeed) ?? "") ?? .normal
        self.showDesktopNumberInOverlay = defaults.object(forKey: Keys.showDesktopNumberInOverlay) as? Bool ?? true
        self.showUnnamedDesktopsInOverlay = defaults.object(forKey: Keys.showUnnamedDesktopsInOverlay) as? Bool ?? true
        self.showFullScreenInOverlay = defaults.object(forKey: Keys.showFullScreenInOverlay) as? Bool ?? false
        self.multiMonitorMode = MultiMonitorMode(rawValue: defaults.string(forKey: Keys.multiMonitorMode) ?? "") ?? .changedDisplay

        self.showNameInMenuBar = defaults.object(forKey: Keys.showNameInMenuBar) as? Bool ?? true
        self.showNumberInMenuBar = defaults.object(forKey: Keys.showNumberInMenuBar) as? Bool ?? true
        let savedMax = defaults.integer(forKey: Keys.menuBarMaxChars)
        self.menuBarMaxChars = savedMax > 0 ? savedMax : 20

        self.quickRenameHotKeyEnabled = defaults.object(forKey: Keys.quickRenameHotKeyEnabled) as? Bool ?? true
        self.quickRenameHotKey = HotKeyPreset(rawValue: defaults.string(forKey: Keys.quickRenameHotKey) ?? "") ?? .controlOptionR

        self.missionControlLabelsEnabled = defaults.object(forKey: Keys.missionControlLabelsEnabled) as? Bool ?? false
        self.missionControlPlacement = MissionControlLabelPlacement(rawValue: defaults.string(forKey: Keys.missionControlPlacement) ?? "") ?? .replaceLabel
        self.missionControlShowNumber = defaults.object(forKey: Keys.missionControlShowNumber) as? Bool ?? true
        self.missionControlShowUnnamed = defaults.object(forKey: Keys.missionControlShowUnnamed) as? Bool ?? false

        refreshLaunchAtLoginStatus()
    }

    func refreshLaunchAtLoginStatus() {
        if #available(macOS 13.0, *) {
            launchAtLogin = (SMAppService.mainApp.status == .enabled)
        }
    }

    func setLaunchAtLogin(_ enabled: Bool) {
        launchAtLoginError = nil
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                launchAtLogin = (SMAppService.mainApp.status == .enabled)
            } catch {
                launchAtLoginError = "Move DeskTag.app to /Applications to enable Launch at Login (\(error.localizedDescription))."
                refreshLaunchAtLoginStatus()
            }
        }
    }

    func resetDefaults() {
        overlayEnabled = true
        overlayDuration = 1.4
        overlayPosition = .center
        overlaySize = .medium
        overlayTheme = .glass
        overlayAnimationSpeed = .normal
        showDesktopNumberInOverlay = true
        showUnnamedDesktopsInOverlay = true
        showFullScreenInOverlay = false
        multiMonitorMode = .changedDisplay
        showNameInMenuBar = true
        showNumberInMenuBar = true
        menuBarMaxChars = 20
        quickRenameHotKeyEnabled = true
        quickRenameHotKey = .controlOptionR
        missionControlLabelsEnabled = false
        missionControlPlacement = .replaceLabel
        missionControlShowNumber = true
        missionControlShowUnnamed = false
    }
}
