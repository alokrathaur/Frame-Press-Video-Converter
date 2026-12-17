import AppKit
import FramePressCore
import SwiftUI

final class AppDelegate: NSObject, NSApplicationDelegate {
    weak var appState: AppState?

    func applicationWillTerminate(_ notification: Notification) {
        guard let state = appState else { return }
        let semaphore = DispatchSemaphore(value: 0)
        Task { @MainActor in
            await state.shutdownCleanly()
            semaphore.signal()
        }
        _ = semaphore.wait(timeout: .now() + 2.0)
    }

    func application(_ application: NSApplication, open urls: [URL]) {
        guard let state = appState else { return }
        Task { @MainActor in
            await state.importURLs(urls)
        }
    }
}

@main
struct VideoCompressorApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var appState = AppState()

    var body: some Scene {
        WindowGroup("FramePress") {
            DashboardView(appState: appState)
                .frame(minWidth: 1020, minHeight: 700)
                .onAppear {
                    appDelegate.appState = appState
                    NSApplication.shared.setActivationPolicy(.regular)
                }
        }
        .windowStyle(.titleBar)
        .windowToolbarStyle(.unified(showsTitle: true))
        .commands {
            CommandGroup(replacing: .newItem) {
                Button("Import Videos…") {
                    appState.openFilesPanel(allowMultiple: true)
                }
                .keyboardShortcut("o", modifiers: .command)

                Button("Import Folder…") {
                    appState.openFolderPanel()
                }
                .keyboardShortcut("o", modifiers: [.command, .shift])
            }

            CommandMenu("Navigate") {
                ForEach(Array(NavigationSection.allCases.enumerated()), id: \.element.id) { index, section in
                    Button(section.rawValue) {
                        appState.selectedSection = section
                    }
                    .keyboardShortcut(KeyEquivalent(Character("\(index + 1)")), modifiers: .command)
                }
            }
        }
    }
}
