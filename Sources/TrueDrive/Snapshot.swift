// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import SwiftUI

/// `TrueDrive --snapshot out.png [--compact] [--dark] [--tool health|fakeCheck|speed|scan]`
/// Renders the real UI offscreen to a PNG (used to generate README screenshots).
enum Snapshot {
    static func runIfRequested(_ args: [String]) -> Bool {
        guard let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count else { return false }
        let out = args[i + 1]
        let compact = args.contains("--compact")
        let dark = args.contains("--dark")
        let tool = args.firstIndex(of: "--tool").flatMap { j in j + 1 < args.count ? Tool(rawValue: args[j + 1]) : nil }

        let app = NSApplication.shared
        app.setActivationPolicy(.prohibited)
        app.appearance = NSAppearance(named: dark ? .darkAqua : .aqua)

        MainActor.assumeIsolated {
            let state = AppState.shared
            state.start()
            if let tool { state.tool = tool }
            let size = compact ? RootView.compactSize : RootView.fullSize
            let savedCompact = state.compact, savedAppearance = state.appearance
            state.compact = compact
            state.appearance = dark ? "dark" : "light"

            let window = NSWindow(contentRect: NSRect(origin: .zero, size: size),
                                  styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: false)
            window.titlebarAppearsTransparent = true
            window.appearance = app.appearance
            let host = NSHostingView(rootView: RootView().environmentObject(state))
            host.frame = NSRect(origin: .zero, size: size)
            window.contentView = host

            // Let drive discovery and the health read finish.
            RunLoop.main.run(until: Date().addingTimeInterval(2.5))
            if let j = args.firstIndex(of: "--drive"), j + 1 < args.count { state.selectedID = args[j + 1] }
            if args.contains("--settings") { state.modal = .settings }
            if args.contains("--about") { state.modal = .about }
            if args.contains("--secret") { state.modal = .secret }
            if args.contains("--erase"), let d = state.selected { state.modal = .erase(d) }
            if args.contains("--fix"), let d = state.selected {
                var r = CapacityResult(advertisedBytes: d.sizeBytes, usedBeforeBytes: 0)
                r.testedBytes = d.sizeBytes; r.okBytes = d.sizeBytes / 4; r.corruptBytes = d.sizeBytes * 3 / 4; r.firstBadOffset = d.sizeBytes / 4
                state.modal = .fix(d, r)
            }
            if args.contains("--toast"), let d = state.selected { state.show(Toast(kind: .newDevice(d)), for: 60) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.8))
            host.layoutSubtreeIfNeeded()
            let rep = host.bitmapImageRepForCachingDisplay(in: host.bounds)!
            host.cacheDisplay(in: host.bounds, to: rep)
            try? rep.representation(using: .png, properties: [:])?.write(to: URL(fileURLWithPath: out))
            state.compact = savedCompact
            state.appearance = savedAppearance
        }
        return true
    }
}
