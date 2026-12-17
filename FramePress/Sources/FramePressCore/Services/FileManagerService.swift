import AppKit
import Foundation

public enum FileManagerService {
    public static var appSupportDirectory: URL {
        let base = FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first
            ?? FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support")
        let dir = base.appendingPathComponent("FramePress", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var thumbnailsDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = caches.appendingPathComponent("FramePress/Thumbnails", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static var previewCacheDirectory: URL {
        let caches = FileManager.default.urls(for: .cachesDirectory, in: .userDomainMask).first
            ?? FileManager.default.temporaryDirectory
        let dir = caches.appendingPathComponent("FramePress/Previews", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        return dir
    }

    public static func ensureDirectoryExists(_ url: URL) throws {
        var isDir: ObjCBool = false
        if FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) {
            if !isDir.boolValue {
                throw JobError(
                    title: "Invalid Output Folder",
                    userMessage: "The configured output path points to a file instead of a folder.",
                    technicalDetails: url.path
                )
            }
            return
        }
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            throw JobError(
                title: "Cannot Create Output Folder",
                userMessage: "FramePress could not create the destination folder “\(url.lastPathComponent)”.",
                technicalDetails: error.localizedDescription,
                suggestion: "Choose an output folder you have write permission for in Settings or Export."
            )
        }
    }

    public static func resolveOutputURL(
        for sourceURL: URL,
        container: OutputContainer,
        exportSettings: ExportSettings,
        isSingleFileExport: Bool = true
    ) throws -> URL {
        let directory = exportSettings.outputDirectoryURL
        try ensureDirectoryExists(directory)

        let rawBase: String
        if isSingleFileExport && !exportSettings.customFilename.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            let trimmed = exportSettings.customFilename.trimmingCharacters(in: .whitespacesAndNewlines)
            let url = URL(fileURLWithPath: trimmed)
            rawBase = url.deletingPathExtension().lastPathComponent
        } else {
            let sourceBase = sourceURL.deletingPathExtension().lastPathComponent
            rawBase = sourceBase + exportSettings.filenameSuffix
        }

        let sanitizedBase = sanitizeFilename(rawBase.isEmpty ? "output" : rawBase)
        let ext = container.fileExtension
        let initialURL = directory.appendingPathComponent("\(sanitizedBase).\(ext)")

        let fm = FileManager.default
        let isSameAsSource = initialURL.standardizedFileURL == sourceURL.standardizedFileURL

        if !fm.fileExists(atPath: initialURL.path) && !isSameAsSource {
            return initialURL
        }

        if exportSettings.overwritePolicy == .failIfExists && !isSameAsSource {
            throw JobError(
                title: "Output File Already Exists",
                userMessage: "A file named “\(initialURL.lastPathComponent)” already exists in the output folder.",
                technicalDetails: initialURL.path,
                suggestion: "Enable auto-rename or choose a different filename."
            )
        }

        // Auto-rename with incrementing counter; never overwrite source or existing exports
        var counter = 2
        while counter < 10_000 {
            let candidate = directory.appendingPathComponent("\(sanitizedBase) (\(counter)).\(ext)")
            if !fm.fileExists(atPath: candidate.path) && candidate.standardizedFileURL != sourceURL.standardizedFileURL {
                return candidate
            }
            counter += 1
        }
        return directory.appendingPathComponent("\(sanitizedBase)_\(UUID().uuidString.prefix(6)).\(ext)")
    }

    public static func makeTemporaryOutputURL(nextTo finalURL: URL) -> URL {
        let dir = finalURL.deletingLastPathComponent()
        let ext = finalURL.pathExtension
        let token = UUID().uuidString.prefix(8)
        return dir.appendingPathComponent(".framepress_tmp_\(token).\(ext)")
    }

    public static func checkAvailableDiskSpace(at directory: URL, requiredBytes: Int64) throws {
        let values = try? directory.resourceValues(forKeys: [.volumeAvailableCapacityForImportantUsageKey, .volumeAvailableCapacityKey])
        let available = values?.volumeAvailableCapacityForImportantUsage
            ?? values?.volumeAvailableCapacity.map(Int64.init)
            ?? Int64.max

        // Require estimated output + 50 MB safety cushion
        let needed = max(requiredBytes, 10_000_000) + 50_000_000
        if available < needed {
            let availStr = ByteCountFormatter.string(fromByteCount: available, countStyle: .file)
            let needStr = ByteCountFormatter.string(fromByteCount: needed, countStyle: .file)
            throw JobError(
                title: "Insufficient Disk Space",
                userMessage: "Not enough free space on the destination volume (\(availStr) available, roughly \(needStr) needed).",
                technicalDetails: "Destination: \(directory.path), available: \(available), needed: \(needed)",
                suggestion: "Free up disk space or choose another destination drive."
            )
        }
    }

    public static func scanFolderForVideos(_ folderURL: URL) -> [URL] {
        let fm = FileManager.default
        guard let enumerator = fm.enumerator(
            at: folderURL,
            includingPropertiesForKeys: [.isRegularFileKey, .isHiddenKey],
            options: [.skipsHiddenFiles, .skipsPackageDescendants]
        ) else {
            return []
        }

        var results: [URL] = []
        for case let fileURL as URL in enumerator {
            let isRegular = (try? fileURL.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile) ?? false
            if isRegular && SupportedVideoFormat.isSupported(url: fileURL) {
                results.append(fileURL)
            }
        }
        return results.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    public static func createSecurityScopedBookmark(for url: URL) -> Data? {
        try? url.bookmarkData(
            options: [.withSecurityScope],
            includingResourceValuesForKeys: nil,
            relativeTo: nil
        )
    }

    public static func resolveSecurityScopedBookmark(_ data: Data) -> URL? {
        var isStale = false
        guard let url = try? URL(
            resolvingBookmarkData: data,
            options: [.withSecurityScope],
            relativeTo: nil,
            bookmarkDataIsStale: &isStale
        ) else {
            return nil
        }
        return url
    }

    public static func revealInFinder(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    public static func openFolderInFinder(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    public static func openVideoWithDefaultPlayer(_ url: URL) {
        NSWorkspace.shared.open(url)
    }

    public static func cleanupTemporaryFiles(in directory: URL) {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil) else { return }
        for item in items where item.lastPathComponent.hasPrefix(".framepress_tmp_") {
            try? fm.removeItem(at: item)
        }
    }

    private static func sanitizeFilename(_ name: String) -> String {
        let invalid = CharacterSet(charactersIn: "/:\\?%*|\"<>")
        return name.components(separatedBy: invalid).joined(separator: "_")
    }
}
