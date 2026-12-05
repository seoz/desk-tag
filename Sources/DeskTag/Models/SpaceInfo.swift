import Foundation
import SwiftUI

enum SpaceColor: String, Codable, CaseIterable, Identifiable {
    case none
    case blue
    case purple
    case pink
    case red
    case orange
    case yellow
    case green
    case teal
    case indigo

    var id: String { rawValue }

    var label: String {
        switch self {
        case .none: return "None"
        case .blue: return "Blue"
        case .purple: return "Purple"
        case .pink: return "Pink"
        case .red: return "Red"
        case .orange: return "Orange"
        case .yellow: return "Yellow"
        case .green: return "Green"
        case .teal: return "Teal"
        case .indigo: return "Indigo"
        }
    }

    var swiftUIColor: Color? {
        switch self {
        case .none: return nil
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        case .teal: return .teal
        case .indigo: return .indigo
        }
    }
}

struct SpaceMetadata: Codable, Equatable {
    var name: String = ""
    var color: SpaceColor = .none

    var trimmedName: String {
        name.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    var isEmpty: Bool {
        trimmedName.isEmpty && color == .none
    }
}

struct SpaceInfo: Identifiable, Equatable {
    let id: String              // Stable persistence key ("uuid:..." or "id:...")
    let managedSpaceID: UInt64  // macOS ManagedSpaceID / id64
    let uuid: String
    let displayID: String
    let index: Int              // 1-based desktop index on this display
    let isFullScreen: Bool
    let isCurrentOnDisplay: Bool

    var defaultLabel: String {
        isFullScreen ? "Full Screen" : "Desktop \(index)"
    }
}

struct DisplaySpaces: Identifiable, Equatable {
    let id: String              // Display Identifier UUID
    let displayName: String
    let isMain: Bool
    let currentSpaceID: UInt64
    let spaces: [SpaceInfo]

    var currentSpace: SpaceInfo? {
        spaces.first { $0.managedSpaceID == currentSpaceID }
    }

    var regularSpaces: [SpaceInfo] {
        spaces.filter { !$0.isFullScreen }
    }
}
