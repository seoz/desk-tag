import AppKit
import SwiftUI

struct VisualEffectView: NSViewRepresentable {
    let material: NSVisualEffectView.Material
    let blendingMode: NSVisualEffectView.BlendingMode
    let appearanceName: NSAppearance.Name?

    func makeNSView(context: Context) -> NSVisualEffectView {
        let view = NSVisualEffectView()
        view.material = material
        view.blendingMode = blendingMode
        view.state = .active
        if let appearanceName {
            view.appearance = NSAppearance(named: appearanceName)
        }
        return view
    }

    func updateNSView(_ nsView: NSVisualEffectView, context: Context) {
        nsView.material = material
        nsView.blendingMode = blendingMode
        nsView.state = .active
        if let appearanceName {
            nsView.appearance = NSAppearance(named: appearanceName)
        } else {
            nsView.appearance = nil
        }
    }
}

struct HUDPayload: Equatable {
    let title: String
    let desktopNumber: Int?
    let isFullScreen: Bool
    let accentColor: SpaceColor
    let displaySubtitle: String?
}

struct HUDView: View {
    let payload: HUDPayload
    let size: OverlaySize
    let theme: OverlayTheme
    let showNumber: Bool

    private var primaryTextColor: Color {
        switch theme {
        case .glass:
            return Color.primary
        case .dark, .minimal:
            return Color.white
        case .light:
            return Color.black.opacity(0.88)
        }
    }

    private var secondaryTextColor: Color {
        switch theme {
        case .glass:
            return Color.secondary
        case .dark, .minimal:
            return Color.white.opacity(0.72)
        case .light:
            return Color.black.opacity(0.55)
        }
    }

    private var badgeBackground: Color {
        if let accent = payload.accentColor.swiftUIColor {
            return accent.opacity(theme == .light ? 0.20 : 0.30)
        }
        switch theme {
        case .glass:
            return Color.primary.opacity(0.12)
        case .dark, .minimal:
            return Color.white.opacity(0.16)
        case .light:
            return Color.black.opacity(0.10)
        }
    }

    private var borderStrokeColor: Color {
        if let accent = payload.accentColor.swiftUIColor {
            return accent.opacity(0.55)
        }
        switch theme {
        case .glass:
            return Color.primary.opacity(0.14)
        case .dark:
            return Color.white.opacity(0.18)
        case .light:
            return Color.black.opacity(0.12)
        case .minimal:
            return Color.white.opacity(0.12)
        }
    }

    var body: some View {
        HStack(spacing: size == .small ? 10 : 14) {
            if let accent = payload.accentColor.swiftUIColor {
                RoundedRectangle(cornerRadius: 3, style: .continuous)
                    .fill(accent)
                    .frame(width: 5, height: size.titleFontSize * 1.15)
            }

            if showNumber, let num = payload.desktopNumber, !payload.isFullScreen {
                Text("\(num)")
                    .font(.system(size: size.badgeFontSize, weight: .bold, design: .rounded))
                    .foregroundColor(payload.accentColor.swiftUIColor ?? primaryTextColor)
                    .frame(minWidth: size.badgeFontSize * 1.8, minHeight: size.badgeFontSize * 1.8)
                    .padding(.horizontal, 4)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(badgeBackground)
                    )
            } else if payload.isFullScreen {
                Image(systemName: "arrow.up.left.and.arrow.down.right")
                    .font(.system(size: size.badgeFontSize, weight: .semibold))
                    .foregroundColor(secondaryTextColor)
            }

            VStack(alignment: .leading, spacing: 2) {
                Text(payload.title)
                    .font(.system(size: size.titleFontSize, weight: .semibold, design: .rounded))
                    .foregroundColor(primaryTextColor)
                    .lineLimit(1)

                if let subtitle = payload.displaySubtitle {
                    Text(subtitle)
                        .font(.system(size: max(11, size.badgeFontSize - 2), weight: .medium))
                        .foregroundColor(secondaryTextColor)
                        .lineLimit(1)
                }
            }
        }
        .padding(.horizontal, size.horizontalPadding)
        .padding(.vertical, size.verticalPadding)
        .background(backgroundView)
        .clipShape(RoundedRectangle(cornerRadius: theme == .minimal ? 999 : size.cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: theme == .minimal ? 999 : size.cornerRadius, style: .continuous)
                .strokeBorder(borderStrokeColor, lineWidth: 1)
        )
        .shadow(color: Color.black.opacity(0.22), radius: 22, x: 0, y: 10)
        .padding(32) // Room for shadow inside borderless NSPanel
    }

    @ViewBuilder
    private var backgroundView: some View {
        switch theme {
        case .glass:
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, appearanceName: nil)
        case .dark:
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, appearanceName: .vibrantDark)
                .overlay(Color.black.opacity(0.28))
        case .light:
            VisualEffectView(material: .hudWindow, blendingMode: .behindWindow, appearanceName: .vibrantLight)
                .overlay(Color.white.opacity(0.35))
        case .minimal:
            Color.black.opacity(0.80)
        }
    }
}
