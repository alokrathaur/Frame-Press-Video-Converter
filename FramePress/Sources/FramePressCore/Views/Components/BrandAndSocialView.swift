import AppKit
import SwiftUI

public enum BrandResources {
    public static let brandName = "PrimeState Gaming"
    public static let logoFileName = "primestate_logo"
    public static let logoFileExtension = "jpg"

    /// Locates the bundled PrimeState Gaming logo file on disk (app bundle, SwiftPM dev tree, or CWD).
    public static func locateLogoURL() -> URL? {
        let fm = FileManager.default
        var candidates: [URL] = []

        // 1. Standard .app bundle Contents/Resources
        if let resourceURL = Bundle.main.resourceURL {
            candidates.append(resourceURL.appendingPathComponent("\(logoFileName).\(logoFileExtension)"))
            candidates.append(resourceURL.appendingPathComponent("Brand/\(logoFileName).\(logoFileExtension)"))
        }

        // 2. Relative to executable (SwiftPM / swift test / swift run)
        if let execDir = Bundle.main.executableURL?.deletingLastPathComponent() {
            candidates.append(execDir.appendingPathComponent("\(logoFileName).\(logoFileExtension)"))
            var dir = execDir
            for _ in 0..<7 {
                candidates.append(
                    dir.appendingPathComponent("FramePress/Resources/Brand/\(logoFileName).\(logoFileExtension)")
                )
                dir = dir.deletingLastPathComponent()
            }
        }

        // 3. Current working directory
        let cwd = URL(fileURLWithPath: fm.currentDirectoryPath, isDirectory: true)
        candidates.append(cwd.appendingPathComponent("FramePress/Resources/Brand/\(logoFileName).\(logoFileExtension)"))

        for candidate in candidates where fm.fileExists(atPath: candidate.path) {
            return candidate
        }
        return nil
    }

    @MainActor
    public static func loadLogoImage() -> NSImage? {
        if let assetImage = NSImage(named: "PrimeStateLogo") {
            return assetImage
        }
        guard let url = locateLogoURL() else { return nil }
        return NSImage(contentsOf: url)
    }
}

public enum SocialPlatform: String, CaseIterable, Identifiable, Sendable {
    case youtube
    case instagram
    case kick
    case facebook
    case whatsapp

    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .youtube: return "YouTube"
        case .instagram: return "Instagram"
        case .kick: return "Kick"
        case .facebook: return "Facebook"
        case .whatsapp: return "WhatsApp Channel"
        }
    }

    public var subtitle: String {
        switch self {
        case .youtube: return "@PrimeStateGaming"
        case .instagram: return "@primestategaming"
        case .kick: return "primestategaming"
        case .facebook: return "PrimeStateGaming"
        case .whatsapp: return "Follow us"
        }
    }

    public var urlString: String {
        switch self {
        case .youtube: return "https://www.youtube.com/@PrimeStateGaming"
        case .instagram: return "https://instagram.com/primestategaming"
        case .kick: return "https://kick.com/primestategaming"
        case .facebook: return "https://facebook.com/PrimeStateGaming"
        case .whatsapp: return "https://whatsapp.com/channel/0029VbDygaTDzgT8BnXqpz34"
        }
    }

    public var url: URL {
        URL(string: urlString)!
    }

    public var helpText: String {
        switch self {
        case .whatsapp:
            return "WhatsApp Channel – Follow us"
        default:
            return "Follow \(BrandResources.brandName) on \(title) (\(subtitle))"
        }
    }

    public var brandColor: Color {
        switch self {
        case .youtube: return Color(red: 1.0, green: 0.08, blue: 0.20)
        case .instagram: return Color(red: 0.90, green: 0.25, blue: 0.48)
        case .kick: return Color(red: 0.33, green: 0.99, blue: 0.09)
        case .facebook: return Color(red: 0.09, green: 0.47, blue: 0.95)
        case .whatsapp: return Color(red: 0.15, green: 0.83, blue: 0.40)
        }
    }

    public var brandShapeStyle: AnyShapeStyle {
        switch self {
        case .instagram:
            return AnyShapeStyle(
                LinearGradient(
                    colors: [
                        Color(red: 0.99, green: 0.69, blue: 0.27),
                        Color(red: 0.96, green: 0.21, blue: 0.44),
                        Color(red: 0.56, green: 0.22, blue: 0.88)
                    ],
                    startPoint: .bottomLeading,
                    endPoint: .topTrailing
                )
            )
        default:
            return AnyShapeStyle(brandColor)
        }
    }
}

/// Displays the PrimeState Gaming logo banner with a crisp neon border treatment.
public struct PrimeStateLogoView: View {
    public var cornerRadius: CGFloat
    private let logoImage: NSImage?

    public init(cornerRadius: CGFloat = 10) {
        self.cornerRadius = cornerRadius
        self.logoImage = BrandResources.loadLogoImage()
    }

    public var body: some View {
        Group {
            if let logoImage {
                Image(nsImage: logoImage)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
            } else {
                ZStack {
                    LinearGradient(
                        colors: [
                            Color(red: 0.05, green: 0.08, blue: 0.18),
                            Color(red: 0.18, green: 0.05, blue: 0.22)
                        ],
                        startPoint: .topLeading,
                        endPoint: .bottomTrailing
                    )
                    VStack(spacing: 4) {
                        Text("PRIMESTATE")
                            .font(.system(.headline, design: .rounded).weight(.black))
                            .foregroundStyle(.white)
                        Text("GAMING")
                            .font(.system(.caption2, design: .rounded).weight(.bold))
                            .tracking(3)
                            .foregroundStyle(StudioTheme.accent)
                    }
                }
                .aspectRatio(16.0 / 9.0, contentMode: .fit)
            }
        }
        .clipShape(RoundedRectangle(cornerRadius: cornerRadius, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
                .strokeBorder(
                    LinearGradient(
                        colors: [
                            Color(red: 0.22, green: 0.78, blue: 0.98).opacity(0.60),
                            Color(red: 0.88, green: 0.22, blue: 0.88).opacity(0.55)
                        ],
                        startPoint: .leading,
                        endPoint: .trailing
                    ),
                    lineWidth: 1
                )
        )
    }
}

/// Custom vector brand icons for each supported social platform.
public struct SocialPlatformIcon: View {
    public let platform: SocialPlatform
    public var size: CGFloat = 16

    public init(platform: SocialPlatform, size: CGFloat = 16) {
        self.platform = platform
        self.size = size
    }

    public var body: some View {
        Group {
            switch platform {
            case .youtube:
                YouTubeGlyphShape()
                    .fill(style: FillStyle(eoFill: true))
                    .frame(width: size, height: size * 0.74)
            case .instagram:
                InstagramGlyphView(size: size)
            case .kick:
                KickGlyphShape()
                    .fill()
                    .frame(width: size * 0.84, height: size * 0.92)
            case .facebook:
                FacebookGlyphShape()
                    .fill()
                    .frame(width: size * 0.54, height: size * 0.96)
            case .whatsapp:
                WhatsAppGlyphShape()
                    .fill(style: FillStyle(eoFill: true))
                    .frame(width: size, height: size)
            }
        }
        .frame(width: size, height: size)
    }
}

private struct YouTubeGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        var path = Path()
        let corner = min(rect.width, rect.height) * 0.28
        path.addRoundedRect(in: rect, cornerSize: CGSize(width: corner, height: corner))

        // Inner play triangle (cut out via even-odd fill)
        let triW = rect.width * 0.28
        let triH = rect.height * 0.42
        let centerX = rect.midX + rect.width * 0.03
        let centerY = rect.midY
        path.move(to: CGPoint(x: centerX - triW * 0.5, y: centerY - triH * 0.5))
        path.addLine(to: CGPoint(x: centerX + triW * 0.55, y: centerY))
        path.addLine(to: CGPoint(x: centerX - triW * 0.5, y: centerY + triH * 0.5))
        path.closeSubpath()
        return path
    }
}

private struct InstagramGlyphView: View {
    let size: CGFloat

    var body: some View {
        let strokeWidth = max(1.3, size * 0.115)
        ZStack {
            RoundedRectangle(cornerRadius: size * 0.28, style: .continuous)
                .strokeBorder(lineWidth: strokeWidth)
            Circle()
                .strokeBorder(lineWidth: strokeWidth)
                .frame(width: size * 0.48, height: size * 0.48)
            Circle()
                .frame(width: size * 0.14, height: size * 0.14)
                .offset(x: size * 0.25, y: -size * 0.25)
        }
        .frame(width: size * 0.92, height: size * 0.92)
    }
}

private struct KickGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        // Geometric 3x3-grid-inspired Kick "K" silhouette
        var p = Path()
        p.move(to: CGPoint(x: 0, y: 0))
        p.addLine(to: CGPoint(x: w * 0.36, y: 0))
        p.addLine(to: CGPoint(x: w * 0.36, y: h * 0.25))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.25))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.12))
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.12))
        p.addLine(to: CGPoint(x: w * 0.68, y: 0))
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: h * 0.34))
        p.addLine(to: CGPoint(x: w * 0.82, y: h * 0.34))
        p.addLine(to: CGPoint(x: w * 0.82, y: h * 0.44))
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.44))
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.82, y: h * 0.56))
        p.addLine(to: CGPoint(x: w * 0.82, y: h * 0.66))
        p.addLine(to: CGPoint(x: w, y: h * 0.66))
        p.addLine(to: CGPoint(x: w, y: h))
        p.addLine(to: CGPoint(x: w * 0.68, y: h))
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.88))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.88))
        p.addLine(to: CGPoint(x: w * 0.55, y: h * 0.75))
        p.addLine(to: CGPoint(x: w * 0.36, y: h * 0.75))
        p.addLine(to: CGPoint(x: w * 0.36, y: h))
        p.addLine(to: CGPoint(x: 0, y: h))
        p.closeSubpath()
        return p
    }
}

private struct FacebookGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()
        p.move(to: CGPoint(x: w * 0.68, y: h))
        p.addLine(to: CGPoint(x: w * 0.32, y: h))
        p.addLine(to: CGPoint(x: w * 0.32, y: h * 0.55))
        p.addLine(to: CGPoint(x: 0, y: h * 0.55))
        p.addLine(to: CGPoint(x: 0, y: h * 0.37))
        p.addLine(to: CGPoint(x: w * 0.32, y: h * 0.37))
        p.addLine(to: CGPoint(x: w * 0.32, y: h * 0.24))
        p.addQuadCurve(
            to: CGPoint(x: w * 0.72, y: 0),
            control: CGPoint(x: w * 0.32, y: 0)
        )
        p.addLine(to: CGPoint(x: w, y: 0))
        p.addLine(to: CGPoint(x: w, y: h * 0.17))
        p.addLine(to: CGPoint(x: w * 0.78, y: h * 0.17))
        p.addQuadCurve(
            to: CGPoint(x: w * 0.68, y: h * 0.27),
            control: CGPoint(x: w * 0.68, y: h * 0.17)
        )
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.37))
        p.addLine(to: CGPoint(x: w * 0.98, y: h * 0.37))
        p.addLine(to: CGPoint(x: w * 0.93, y: h * 0.55))
        p.addLine(to: CGPoint(x: w * 0.68, y: h * 0.55))
        p.closeSubpath()
        return p
    }
}

private struct WhatsAppGlyphShape: Shape {
    func path(in rect: CGRect) -> Path {
        let w = rect.width
        let h = rect.height
        var p = Path()

        // Outer speech bubble circle with bottom-left tail
        let cx = w * 0.52
        let cy = h * 0.48
        let r = min(w, h) * 0.44
        p.addArc(
            center: CGPoint(x: cx, y: cy),
            radius: r,
            startAngle: .degrees(145),
            endAngle: .degrees(115),
            clockwise: false
        )
        p.addLine(to: CGPoint(x: w * 0.06, y: h * 0.94))
        p.closeSubpath()

        // Inner receiver/handset cutout (even-odd fill)
        p.move(to: CGPoint(x: w * 0.34, y: h * 0.27))
        p.addQuadCurve(
            to: CGPoint(x: w * 0.43, y: h * 0.31),
            control: CGPoint(x: w * 0.40, y: h * 0.27)
        )
        p.addLine(to: CGPoint(x: w * 0.46, y: h * 0.39))
        p.addQuadCurve(
            to: CGPoint(x: w * 0.43, y: h * 0.45),
            control: CGPoint(x: w * 0.47, y: h * 0.42)
        )
        p.addQuadCurve(
            to: CGPoint(x: w * 0.57, y: h * 0.58),
            control: CGPoint(x: w * 0.48, y: h * 0.53)
        )
        p.addQuadCurve(
            to: CGPoint(x: w * 0.63, y: h * 0.55),
            control: CGPoint(x: w * 0.60, y: h * 0.54)
        )
        p.addLine(to: CGPoint(x: w * 0.71, y: h * 0.59))
        p.addQuadCurve(
            to: CGPoint(x: w * 0.74, y: h * 0.67),
            control: CGPoint(x: w * 0.75, y: h * 0.61)
        )
        p.addQuadCurve(
            to: CGPoint(x: w * 0.56, y: h * 0.71),
            control: CGPoint(x: w * 0.69, y: h * 0.74)
        )
        p.addQuadCurve(
            to: CGPoint(x: w * 0.31, y: h * 0.44),
            control: CGPoint(x: w * 0.39, y: h * 0.64)
        )
        p.addQuadCurve(
            to: CGPoint(x: w * 0.34, y: h * 0.27),
            control: CGPoint(x: w * 0.29, y: h * 0.34)
        )
        p.closeSubpath()

        return p
    }
}

/// Compact circular/squircle icon button for a social handle.
public struct SocialIconButton: View {
    public let platform: SocialPlatform
    public var buttonSize: CGFloat = 30
    public var iconSize: CGFloat = 14
    @State private var isHovered = false

    public init(platform: SocialPlatform, buttonSize: CGFloat = 30, iconSize: CGFloat = 14) {
        self.platform = platform
        self.buttonSize = buttonSize
        self.iconSize = iconSize
    }

    public var body: some View {
        Button {
            NSWorkspace.shared.open(platform.url)
        } label: {
            ZStack {
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .fill(platform.brandColor.opacity(isHovered ? 0.24 : 0.12))
                RoundedRectangle(cornerRadius: 8, style: .continuous)
                    .strokeBorder(
                        platform.brandColor.opacity(isHovered ? 0.80 : 0.28),
                        lineWidth: 1
                    )
                SocialPlatformIcon(platform: platform, size: iconSize)
                    .foregroundStyle(platform.brandShapeStyle)
            }
            .frame(width: buttonSize, height: buttonSize)
            .scaleEffect(isHovered ? 1.06 : 1.0)
            .animation(.easeOut(duration: 0.14), value: isHovered)
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(platform.helpText)
        .accessibilityLabel(platform.helpText)
    }
}

/// Sidebar footer featuring the PrimeState Gaming logo and social follow icons.
public struct SidebarBrandSocialPanel: View {
    public var onSelectSettings: (() -> Void)?

    public init(onSelectSettings: (() -> Void)? = nil) {
        self.onSelectSettings = onSelectSettings
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            Button {
                if let onSelectSettings {
                    onSelectSettings()
                } else {
                    NSWorkspace.shared.open(SocialPlatform.youtube.url)
                }
            } label: {
                PrimeStateLogoView(cornerRadius: 9)
            }
            .buttonStyle(.plain)
            .help("\(BrandResources.brandName) — View community & social links")

            HStack(spacing: 4) {
                Text("Follow Us")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text("PrimeState Gaming")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }

            HStack(spacing: 6) {
                ForEach(SocialPlatform.allCases) { platform in
                    SocialIconButton(platform: platform, buttonSize: 30, iconSize: 14)
                        .frame(maxWidth: .infinity)
                }
            }
        }
        .padding(10)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(Color.primary.opacity(0.04))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
        )
    }
}

/// Expanded Brand & Social card used in Settings.
public struct CommunityBrandCard: View {
    public init() {}

    public var body: some View {
        StudioCard {
            VStack(alignment: .leading, spacing: 14) {
                SectionHeaderView(
                    BrandResources.brandName,
                    subtitle: "Official creator branding & social channels — follow for updates, streams, and releases.",
                    systemImage: "sparkles"
                )

                HStack(alignment: .center, spacing: 18) {
                    PrimeStateLogoView(cornerRadius: 12)
                        .frame(width: 240)
                        .shadow(color: StudioTheme.accent.opacity(0.18), radius: 10, y: 4)

                    VStack(alignment: .leading, spacing: 10) {
                        Text("Connect with \(BrandResources.brandName)")
                            .font(.subheadline.weight(.semibold))

                        LazyVGrid(
                            columns: [GridItem(.adaptive(minimum: 175), spacing: 10)],
                            alignment: .leading,
                            spacing: 10
                        ) {
                            ForEach(SocialPlatform.allCases) { platform in
                                SocialChannelPillButton(platform: platform)
                            }
                        }
                    }
                }
            }
        }
    }
}

private struct SocialChannelPillButton: View {
    let platform: SocialPlatform
    @State private var isHovered = false

    var body: some View {
        Button {
            NSWorkspace.shared.open(platform.url)
        } label: {
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(platform.brandColor.opacity(isHovered ? 0.25 : 0.14))
                        .frame(width: 28, height: 28)
                    SocialPlatformIcon(platform: platform, size: 14)
                        .foregroundStyle(platform.brandShapeStyle)
                }

                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 4) {
                        if platform == .whatsapp {
                            Circle()
                                .fill(platform.brandColor)
                                .frame(width: 7, height: 7)
                        }
                        Text(platform.title)
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.primary)
                            .lineLimit(1)
                    }
                    Text(platform.subtitle)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                }

                Spacer(minLength: 4)

                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 7)
            .background(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .fill(isHovered ? platform.brandColor.opacity(0.09) : Color.primary.opacity(0.045))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(
                        isHovered ? platform.brandColor.opacity(0.45) : Color.primary.opacity(0.09),
                        lineWidth: 1
                    )
            )
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            isHovered = hovering
        }
        .help(platform.urlString)
        .accessibilityLabel(platform.helpText)
    }
}
