import SwiftUI
import UniformTypeIdentifiers

public enum StudioTheme {
    public static let accent = Color(red: 0.22, green: 0.74, blue: 0.97)      // Electric Sky Cyan
    public static let accentSecondary = Color(red: 0.39, green: 0.40, blue: 0.95) // Indigo
    public static let success = Color(red: 0.20, green: 0.83, blue: 0.60)
    public static let warning = Color(red: 0.98, green: 0.75, blue: 0.14)
    public static let danger = Color(red: 0.97, green: 0.44, blue: 0.44)

    public static var accentGradient: LinearGradient {
        LinearGradient(
            colors: [accent, accentSecondary],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }
}

public struct StudioCard<Content: View>: View {
    @Environment(\.colorScheme) private var colorScheme
    private let padding: CGFloat
    private let content: Content

    public init(padding: CGFloat = 16, @ViewBuilder content: () -> Content) {
        self.padding = padding
        self.content = content()
    }

    public var body: some View {
        content
            .padding(padding)
            .background(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(colorScheme == .dark ? Color.white.opacity(0.045) : Color.black.opacity(0.035))
            )
            .overlay(
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .strokeBorder(
                        colorScheme == .dark ? Color.white.opacity(0.09) : Color.black.opacity(0.09),
                        lineWidth: 1
                    )
            )
    }
}

public struct SectionHeaderView: View {
    public let title: String
    public let subtitle: String?
    public let systemImage: String?

    public init(_ title: String, subtitle: String? = nil, systemImage: String? = nil) {
        self.title = title
        self.subtitle = subtitle
        self.systemImage = systemImage
    }

    public var body: some View {
        HStack(spacing: 8) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(StudioTheme.accent)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.headline)
                if let subtitle {
                    Text(subtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
        }
    }
}

public struct MetricPill: View {
    public let label: String
    public let value: String
    public var tint: Color = .primary

    public init(label: String, value: String, tint: Color = .primary) {
        self.label = label
        self.value = value
        self.tint = tint
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(label)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .textCase(.uppercase)
            Text(value)
                .font(.system(.callout, design: .rounded).weight(.semibold))
                .foregroundStyle(tint)
                .lineLimit(1)
        }
        .padding(.horizontal, 10)
        .padding(.vertical, 7)
        .background(
            RoundedRectangle(cornerRadius: 9, style: .continuous)
                .fill(Color.primary.opacity(0.05))
        )
    }
}

public struct JobErrorBanner: View {
    public let error: JobError
    public var onDismiss: (() -> Void)?
    @State private var showDetails = false

    public init(error: JobError, onDismiss: (() -> Void)? = nil) {
        self.error = error
        self.onDismiss = onDismiss
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(StudioTheme.danger)
                    .font(.title3)

                VStack(alignment: .leading, spacing: 3) {
                    Text(error.title)
                        .font(.headline)
                    Text(error.userMessage)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                    if let suggestion = error.suggestion {
                        Text(suggestion)
                            .font(.caption)
                            .foregroundStyle(StudioTheme.accent)
                    }
                }

                Spacer()

                if let onDismiss {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                }
            }

            if !error.technicalDetails.isEmpty {
                DisclosureGroup("Technical Details", isExpanded: $showDetails) {
                    ScrollView {
                        Text(error.technicalDetails)
                            .font(.system(.caption, design: .monospaced))
                            .textSelection(.enabled)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(8)
                    }
                    .frame(maxHeight: 140)
                    .background(Color.black.opacity(0.25))
                    .clipShape(RoundedRectangle(cornerRadius: 8))
                }
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
        .padding(14)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .fill(StudioTheme.danger.opacity(0.10))
        )
        .overlay(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(StudioTheme.danger.opacity(0.35), lineWidth: 1)
        )
    }
}

@MainActor
public func extractDroppedFileURLs(from providers: [NSItemProvider]) async -> [URL] {
    final class URLBox: @unchecked Sendable {
        let lock = NSLock()
        var urls: [URL] = []
        func append(_ url: URL) {
            lock.lock()
            urls.append(url)
            lock.unlock()
        }
    }

    return await withCheckedContinuation { continuation in
        let group = DispatchGroup()
        let box = URLBox()

        for provider in providers where provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
            group.enter()
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                if let data = item as? Data,
                   let resolved = URL(dataRepresentation: data, relativeTo: nil) {
                    box.append(resolved)
                } else if let direct = item as? URL {
                    box.append(direct)
                }
                group.leave()
            }
        }

        group.notify(queue: .main) {
            continuation.resume(returning: box.urls)
        }
    }
}
