import Foundation

public enum OverwritePolicy: String, CaseIterable, Identifiable, Codable, Sendable {
    case autoRename = "Auto-rename if exists"
    case failIfExists = "Prevent overwrite"

    public var id: String { rawValue }
}

public struct ExportSettings: Codable, Equatable, Sendable {
    public var outputDirectoryPath: String
    public var customFilename: String
    public var filenameSuffix: String
    public var overwritePolicy: OverwritePolicy
    public var autoRevealInFinder: Bool
    public var sendCompletionNotification: Bool
    public var outputFolderBookmarkData: Data?

    public static var defaultOutputDirectory: URL {
        let movies = FileManager.default.urls(for: .moviesDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Movies")
        return movies.appendingPathComponent("VideoCompressor", isDirectory: true)
    }

    public init(
        outputDirectoryPath: String = ExportSettings.defaultOutputDirectory.path,
        customFilename: String = "",
        filenameSuffix: String = "_compressed",
        overwritePolicy: OverwritePolicy = .autoRename,
        autoRevealInFinder: Bool = false,
        sendCompletionNotification: Bool = true,
        outputFolderBookmarkData: Data? = nil
    ) {
        self.outputDirectoryPath = outputDirectoryPath
        self.customFilename = customFilename
        self.filenameSuffix = filenameSuffix
        self.overwritePolicy = overwritePolicy
        self.autoRevealInFinder = autoRevealInFinder
        self.sendCompletionNotification = sendCompletionNotification
        self.outputFolderBookmarkData = outputFolderBookmarkData
    }

    public var outputDirectoryURL: URL {
        URL(fileURLWithPath: outputDirectoryPath, isDirectory: true)
    }
}
