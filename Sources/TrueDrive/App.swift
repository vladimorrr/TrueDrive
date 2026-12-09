// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import SwiftUI

enum AppInfo {
    static let name = "TrueDrive"
    /// Project owner. Stored as bytes on purpose.
    static let author = String(decoding: [118, 108, 97, 100, 105, 109, 111, 114, 114, 114] as [UInt8], as: UTF8.self)
    static let repoURL = URL(string: "https://github.com/\(author)/\(name)")!
    static let issuesURL = URL(string: "https://github.com/\(author)/\(name)/issues/new/choose")!
    static let licenseURL = URL(string: "https://polyformproject.org/licenses/noncommercial/1.0.0")!
    static let copyright = "Copyright © 2026 \(author)"
    static let license = "PolyForm Noncommercial 1.0.0"
    static var version: String {
        Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    }
}

struct TrueDriveApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
    @ObservedObject private var state = AppState.shared

    var body: some Scene {
        Window(AppInfo.name, id: "main") {
            RootView()
                .environmentObject(state)
        }
        .windowStyle(.hiddenTitleBar)
        .windowResizability(.contentMinSize)
        .defaultSize(width: 880, height: 600)
        .commands {
            CommandGroup(replacing: .newItem) {}
            CommandGroup(after: .toolbar) {
                Button("Refresh Drives") { state.refresh() }.keyboardShortcut("r")
                Button(state.compact ? "Full Window" : "Compact Window") { state.compact.toggle() }
                    .keyboardShortcut("m", modifiers: [.command, .shift])
            }
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { state.modal = .settings }.keyboardShortcut(",")
            }
            CommandGroup(replacing: .appInfo) {
                Button("About \(AppInfo.name)") { state.modal = .about }
            }
            CommandGroup(replacing: .help) {
                Link("\(AppInfo.name) on GitHub", destination: AppInfo.repoURL)
                Link("Report a Bug…", destination: AppInfo.issuesURL)
            }
        }
    }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        AppState.shared.applyAppearance()
        AppState.shared.start()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        let state = AppState.shared
        guard state.isBusy else { return .terminateNow }
        let alert = NSAlert()
        alert.messageText = "A test is still running"
        alert.informativeText = "Quitting stops the test. Any test files \(AppInfo.name) created will be deleted."
        alert.addButton(withTitle: "Keep Testing")
        alert.addButton(withTitle: "Stop and Quit")
        alert.alertStyle = .warning
        guard alert.runModal() == .alertSecondButtonReturn else { return .terminateCancel }
        state.stopAllForQuit()
        return .terminateNow
    }
}
