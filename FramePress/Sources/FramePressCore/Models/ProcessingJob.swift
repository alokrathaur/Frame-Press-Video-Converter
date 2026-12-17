import Foundation

public enum JobStatus: String, Codable, Sendable {
    case queued = "Queued"
    case running = "Processing"
    case paused = "Paused"
    case completed = "Completed"
    case failed = "Failed"
    case cancelled = "Cancelled"

    public var isTerminal: Bool {
        switch self {
        case .completed, .failed, .cancelled: return true
        case .queued, .running, .paused: return false
        }
    }
}

public struct JobError: Codable, Equatable, Sendable, Error {
    public let title: String
    public let userMessage: String
    public let technicalDetails: String
    public let suggestion: String?

    public init(
        title: String,
        userMessage: String,
        technicalDetails: String = "",
        suggestion: String? = nil
    ) {
        self.title = title
        self.userMessage = userMessage
        self.technicalDetails = technicalDetails
        self.suggestion = suggestion
    }
}

public struct EncodingProgress: Sendable, Equatable {
    public var fractionCompleted: Double
    public var processedDuration: TimeInterval
    public var totalDuration: TimeInterval
    public var speed: String
    public var bitrateText: String
    public var outputSizeBytes: Int64
    public var elapsedSeconds: TimeInterval
    public var estimatedRemainingSeconds: TimeInterval?
    public var currentPass: Int
    public var totalPasses: Int

    public init(
        fractionCompleted: Double = 0,
        processedDuration: TimeInterval = 0,
        totalDuration: TimeInterval = 0,
        speed: String = "—",
        bitrateText: String = "—",
        outputSizeBytes: Int64 = 0,
        elapsedSeconds: TimeInterval = 0,
        estimatedRemainingSeconds: TimeInterval? = nil,
        currentPass: Int = 1,
        totalPasses: Int = 1
    ) {
        self.fractionCompleted = fractionCompleted
        self.processedDuration = processedDuration
        self.totalDuration = totalDuration
        self.speed = speed
        self.bitrateText = bitrateText
        self.outputSizeBytes = outputSizeBytes
        self.elapsedSeconds = elapsedSeconds
        self.estimatedRemainingSeconds = estimatedRemainingSeconds
        self.currentPass = currentPass
        self.totalPasses = totalPasses
    }
}

public struct JobResult: Codable, Sendable, Equatable {
    public let outputPath: String
    public let originalSizeBytes: Int64
    public let outputSizeBytes: Int64
    public let outputWidth: Int
    public let outputHeight: Int
    public let outputFormat: String
    public let outputCodec: String
    public let processingDuration: TimeInterval

    public var outputURL: URL { URL(fileURLWithPath: outputPath) }

    public var spaceSavedBytes: Int64 {
        originalSizeBytes - outputSizeBytes
    }

    public var compressionPercentage: Double {
        guard originalSizeBytes > 0 else { return 0 }
        return (Double(spaceSavedBytes) / Double(originalSizeBytes)) * 100.0
    }

    public init(
        outputPath: String,
        originalSizeBytes: Int64,
        outputSizeBytes: Int64,
        outputWidth: Int,
        outputHeight: Int,
        outputFormat: String,
        outputCodec: String,
        processingDuration: TimeInterval
    ) {
        self.outputPath = outputPath
        self.originalSizeBytes = originalSizeBytes
        self.outputSizeBytes = outputSizeBytes
        self.outputWidth = outputWidth
        self.outputHeight = outputHeight
        self.outputFormat = outputFormat
        self.outputCodec = outputCodec
        self.processingDuration = processingDuration
    }
}

public struct ProcessingJob: Identifiable, Sendable {
    public let id: UUID
    public let videoFile: VideoFile
    public var settings: CompressionSettings
    public var outputURL: URL
    public var status: JobStatus
    public var progress: EncodingProgress
    public var result: JobResult?
    public var error: JobError?
    public let createdAt: Date
    public var startedAt: Date?
    public var completedAt: Date?
    public var commandPreview: String

    public init(
        id: UUID = UUID(),
        videoFile: VideoFile,
        settings: CompressionSettings,
        outputURL: URL,
        status: JobStatus = .queued,
        progress: EncodingProgress = EncodingProgress(),
        result: JobResult? = nil,
        error: JobError? = nil,
        createdAt: Date = Date(),
        startedAt: Date? = nil,
        completedAt: Date? = nil,
        commandPreview: String = ""
    ) {
        self.id = id
        self.videoFile = videoFile
        self.settings = settings
        self.outputURL = outputURL
        self.status = status
        self.progress = progress
        self.result = result
        self.error = error
        self.createdAt = createdAt
        self.startedAt = startedAt
        self.completedAt = completedAt
        self.commandPreview = commandPreview
    }
}

public struct JobHistoryEntry: Identifiable, Codable, Sendable, Equatable {
    public let id: UUID
    public let originalFileName: String
    public let originalFilePath: String
    public let originalSizeBytes: Int64
    public let outputFileName: String
    public let outputFilePath: String
    public let outputSizeBytes: Int64
    public let date: Date
    public let settingsSummary: String
    public let settings: CompressionSettings
    public let processingDuration: TimeInterval
    public let status: JobStatus
    public let errorMessage: String?

    public var spaceSavedBytes: Int64 {
        originalSizeBytes - outputSizeBytes
    }

    public var compressionPercentage: Double {
        guard originalSizeBytes > 0 && status == .completed else { return 0 }
        return (Double(spaceSavedBytes) / Double(originalSizeBytes)) * 100.0
    }

    public init(
        id: UUID = UUID(),
        originalFileName: String,
        originalFilePath: String,
        originalSizeBytes: Int64,
        outputFileName: String,
        outputFilePath: String,
        outputSizeBytes: Int64,
        date: Date = Date(),
        settingsSummary: String,
        settings: CompressionSettings,
        processingDuration: TimeInterval,
        status: JobStatus,
        errorMessage: String? = nil
    ) {
        self.id = id
        self.originalFileName = originalFileName
        self.originalFilePath = originalFilePath
        self.originalSizeBytes = originalSizeBytes
        self.outputFileName = outputFileName
        self.outputFilePath = outputFilePath
        self.outputSizeBytes = outputSizeBytes
        self.date = date
        self.settingsSummary = settingsSummary
        self.settings = settings
        self.processingDuration = processingDuration
        self.status = status
        self.errorMessage = errorMessage
    }
}
