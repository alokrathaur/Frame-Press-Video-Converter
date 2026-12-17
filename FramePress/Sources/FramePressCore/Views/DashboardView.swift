import SwiftUI

public struct DashboardView: View {
    @Bindable public var appState: AppState
    @Environment(\.colorScheme) private var systemColorScheme

    public init(appState: AppState) {
        self.appState = appState
    }

    private var preferredScheme: ColorScheme? {
        switch appState.preferences.appearance {
        case .dark: return .dark
        case .light: return .light
        case .system: return nil
        }
    }

    public var body: some View {
        NavigationSplitView {
            sidebarContent
                .navigationSplitViewColumnWidth(min: 205, ideal: 225, max: 260)
        } detail: {
            detailContent
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .background(detailBackground)
        }
        .preferredColorScheme(preferredScheme)
        .sheet(isPresented: $appState.activeProcessingSheetPresented) {
            ProcessingView(appState: appState)
        }
        .task {
            await appState.bootstrap()
        }
    }

    @ViewBuilder
    private var sidebarContent: some View {
        VStack(spacing: 0) {
            // App Identity Header
            HStack(spacing: 10) {
                ZStack {
                    RoundedRectangle(cornerRadius: 9, style: .continuous)
                        .fill(StudioTheme.accentGradient)
                        .frame(width: 30, height: 30)
                    Image(systemName: "play.fill")
                        .font(.system(size: 12, weight: .bold))
                        .foregroundStyle(.white)
                }
                VStack(alignment: .leading, spacing: 1) {
                    Text("FramePress")
                        .font(.headline)
                    Text("by PrimeState Gaming")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
                Spacer()
            }
            .padding(.horizontal, 14)
            .padding(.top, 10)
            .padding(.bottom, 12)

            List(NavigationSection.allCases, selection: Binding(
                get: { appState.selectedSection },
                set: { if let v = $0 { appState.selectedSection = v } }
            )) { section in
                HStack(spacing: 9) {
                    Image(systemName: section.iconName)
                        .frame(width: 18)
                        .foregroundStyle(appState.selectedSection == section ? StudioTheme.accent : .secondary)
                    Text(section.rawValue)
                    Spacer()
                    if section == .batch && (appState.processingVM.activeJobsCount + appState.processingVM.queuedJobsCount) > 0 {
                        let count = appState.processingVM.activeJobsCount + appState.processingVM.queuedJobsCount
                        Text("\(count)")
                            .font(.caption2.weight(.bold))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(StudioTheme.accent.opacity(0.20)))
                            .foregroundStyle(StudioTheme.accent)
                    }
                }
                .tag(section)
            }
            .listStyle(.sidebar)

            // Minimized / Background Processing Pill
            if let activeJob = appState.processingVM.focusedSingleJob,
               !activeJob.status.isTerminal,
               !appState.activeProcessingSheetPresented {
                Button {
                    appState.isProcessingMinimized = false
                    appState.activeProcessingSheetPresented = true
                } label: {
                    VStack(alignment: .leading, spacing: 6) {
                        HStack {
                            Image(systemName: "bolt.circle.fill")
                                .foregroundStyle(StudioTheme.accent)
                            Text(activeJob.videoFile.metadata.fileName)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                            Spacer()
                            Text("\(Int((activeJob.progress.fractionCompleted * 100).rounded()))%")
                                .font(.caption2.monospaced().weight(.bold))
                        }
                        ProgressView(value: activeJob.progress.fractionCompleted)
                            .tint(StudioTheme.accent)
                    }
                    .padding(10)
                    .background(
                        RoundedRectangle(cornerRadius: 10)
                            .fill(StudioTheme.accent.opacity(0.12))
                    )
                    .padding(.horizontal, 10)
                    .padding(.top, 6)
                }
                .buttonStyle(.plain)
            }

            // PrimeState Gaming Logo & Social Links
            SidebarBrandSocialPanel {
                appState.selectedSection = .settings
            }
            .padding(10)
        }
    }

    @ViewBuilder
    private var detailContent: some View {
        VStack(spacing: 0) {
            // Imported videos strip when multiple videos are loaded
            if appState.importedVideos.count > 1 &&
                (appState.selectedSection == .compress || appState.selectedSection == .convert || appState.selectedSection == .resizeCrop) {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        Text("Imported:")
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(.secondary)
                        ForEach(appState.importedVideos) { vid in
                            let selected = appState.selectedVideo?.id == vid.id
                            Button {
                                appState.selectedVideoID = vid.id
                            } label: {
                                Text(vid.metadata.fileName)
                                    .font(.caption)
                                    .lineLimit(1)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 4)
                                    .background(Capsule().fill(selected ? StudioTheme.accent.opacity(0.20) : Color.primary.opacity(0.06)))
                                    .overlay(Capsule().strokeBorder(selected ? StudioTheme.accent : Color.clear, lineWidth: 1))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 22)
                    .padding(.vertical, 8)
                }
                Divider().opacity(0.3)
            }

            switch appState.selectedSection {
            case .compress:
                CompressionView(appState: appState)
            case .convert:
                ConversionView(appState: appState)
            case .resizeCrop:
                ResizeCropView(appState: appState)
            case .batch:
                BatchQueueView(appState: appState)
            case .history:
                HistoryView(appState: appState)
            case .settings:
                SettingsView(appState: appState)
            }
        }
        .navigationTitle(appState.selectedSection.rawValue)
        .navigationSubtitle(appState.selectedSection.subtitle)
        .toolbar {
            ToolbarItemGroup(placement: .primaryAction) {
                Button {
                    appState.openFilesPanel(allowMultiple: true)
                } label: {
                    Label("Import Videos", systemImage: "plus")
                }
                .help("Import Video Files (⌘O)")

                Button {
                    appState.openFolderPanel()
                } label: {
                    Label("Import Folder", systemImage: "folder.badge.plus")
                }
                .help("Import Folder for Batch Processing (⇧⌘O)")
            }
        }
    }

    @ViewBuilder
    private var detailBackground: some View {
        let effectiveDark = (preferredScheme ?? systemColorScheme) == .dark
        if effectiveDark {
            LinearGradient(
                colors: [
                    Color(red: 0.055, green: 0.068, blue: 0.098),
                    Color(red: 0.042, green: 0.050, blue: 0.075)
                ],
                startPoint: .topLeading,
                endPoint: .bottomTrailing
            )
        } else {
            Color(nsColor: .windowBackgroundColor)
        }
    }
}
