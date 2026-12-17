import SwiftUI

public struct HistoryView: View {
    @Bindable public var appState: AppState
    @State private var searchText: String = ""

    public init(appState: AppState) {
        self.appState = appState
    }

    private var filteredEntries: [JobHistoryEntry] {
        let q = searchText.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !q.isEmpty else { return appState.historyEntries }
        return appState.historyEntries.filter {
            $0.originalFileName.lowercased().contains(q)
                || $0.outputFileName.lowercased().contains(q)
                || $0.settingsSummary.lowercased().contains(q)
        }
    }

    public var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            StudioCard(padding: 14) {
                HStack {
                    VStack(alignment: .leading, spacing: 3) {
                        Text("Processing History")
                            .font(.title3.weight(.semibold))
                        Text("Local record of completed and failed exports. Original source files are never deleted.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()

                    TextField("Search history…", text: $searchText)
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 220)

                    if !appState.historyEntries.isEmpty {
                        Button("Clear History", role: .destructive) {
                            appState.clearHistory()
                        }
                        .controlSize(.small)
                    }
                }
            }

            if filteredEntries.isEmpty {
                StudioCard(padding: 40) {
                    VStack(spacing: 10) {
                        Image(systemName: "clock.arrow.circlepath")
                            .font(.system(size: 34))
                            .foregroundStyle(.secondary)
                        Text(appState.historyEntries.isEmpty ? "No exports recorded yet" : "No matching history entries")
                            .font(.headline)
                        Text("Completed compressions and conversions will appear here for quick access.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity)
                }
                Spacer()
            } else {
                ScrollView {
                    LazyVStack(spacing: 10) {
                        ForEach(filteredEntries) { entry in
                            historyRow(entry)
                        }
                    }
                }
            }
        }
        .padding(22)
    }

    @ViewBuilder
    private func historyRow(_ entry: JobHistoryEntry) -> some View {
        let outputExists = FileManager.default.fileExists(atPath: entry.outputFilePath)
        StudioCard(padding: 12) {
            HStack(spacing: 14) {
                Image(systemName: entry.status == .completed ? "checkmark.circle.fill" : "exclamationmark.triangle.fill")
                    .font(.title3)
                    .foregroundStyle(entry.status == .completed ? StudioTheme.success : StudioTheme.danger)

                VStack(alignment: .leading, spacing: 4) {
                    HStack(spacing: 8) {
                        Text(entry.originalFileName)
                            .font(.subheadline.weight(.semibold))
                            .lineLimit(1)
                        Text("→ \(entry.outputFileName)")
                            .font(.subheadline)
                            .foregroundStyle(StudioTheme.accent)
                            .lineLimit(1)
                    }

                    HStack(spacing: 10) {
                        Text(entry.date.formatted(date: .abbreviated, time: .shortened))
                        Text("•")
                        Text(entry.settingsSummary)
                        Text("•")
                        Text("Time: \(TimeFormatting.formatDuration(entry.processingDuration))")
                    }
                    .font(.caption)
                    .foregroundStyle(.secondary)

                    if entry.status == .completed {
                        let orig = ByteCountFormatter.string(fromByteCount: entry.originalSizeBytes, countStyle: .file)
                        let out = ByteCountFormatter.string(fromByteCount: entry.outputSizeBytes, countStyle: .file)
                        Text("\(orig) → \(out) (\(String(format: "%.0f%%", entry.compressionPercentage)) reduction)")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(entry.compressionPercentage > 0 ? StudioTheme.success : .secondary)
                    } else if let err = entry.errorMessage {
                        Text(err)
                            .font(.caption)
                            .foregroundStyle(StudioTheme.danger)
                    }
                }

                Spacer()

                HStack(spacing: 6) {
                    if entry.status == .completed && outputExists {
                        Button("Play") {
                            FileManagerService.openVideoWithDefaultPlayer(URL(fileURLWithPath: entry.outputFilePath))
                        }
                        .controlSize(.small)

                        Button("Reveal") {
                            FileManagerService.revealInFinder(URL(fileURLWithPath: entry.outputFilePath))
                        }
                        .controlSize(.small)
                    }

                    Button("Repeat") {
                        appState.repeatHistoryEntry(entry)
                    }
                    .controlSize(.small)

                    Button {
                        appState.removeHistoryEntry(entry.id)
                    } label: {
                        Image(systemName: "trash")
                    }
                    .controlSize(.small)
                    .buttonStyle(.borderless)
                }
            }
        }
    }
}
