import Foundation
import UniformTypeIdentifiers

public enum SupportedVideoFormat: String, CaseIterable, Sendable {
    case mp4, mov, mkv, avi, webm, m4v, flv, wmv, mpeg, mpg, ts, mts, m2ts, threeGP = "3gp", gif

    public static let allExtensions: Set<String> = Set(allCases.map(\.rawValue))

    public static func isSupported(url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return allExtensions.contains(ext)
    }

    public static var allowedContentTypes: [UTType] {
        var types: [UTType] = [
            .movie, .video, .mpeg4Movie, .quickTimeMovie, .avi, .mpeg, .mpeg2TransportStream, .gif
        ]
        for ext in ["mkv", "webm", "m4v", "flv", "wmv", "mts", "m2ts", "3gp", "ts", "mpg"] {
            if let ut = UTType(filenameExtension: ext), !types.contains(ut) {
                types.append(ut)
            }
        }
        return types
    }

    public static func isAVFoundationContainer(_ url: URL) -> Bool {
        let ext = url.pathExtension.lowercased()
        return ["mp4", "mov", "m4v"].contains(ext)
    }
}

public struct VideoFile: Identifiable, Hashable, Sendable {
    public let id: UUID
    public let url: URL
    public let metadata: VideoMetadata
    public let thumbnailURL: URL?
    public let importedAt: Date

    public var isNativelyPlayableInAVPlayer: Bool {
        SupportedVideoFormat.isAVFoundationContainer(url) &&
        ["h264", "hevc", "h265", "prores", "mpeg4", "av1"].contains(metadata.videoCodec.lowercased())
    }

    public init(
        id: UUID = UUID(),
        url: URL,
        metadata: VideoMetadata,
        thumbnailURL: URL? = nil,
        importedAt: Date = Date()
    ) {
        self.id = id
        self.url = url
        self.metadata = metadata
        self.thumbnailURL = thumbnailURL
        self.importedAt = importedAt
    }
}
