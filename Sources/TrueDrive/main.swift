// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore

// Headless mode used to render README screenshots of the real UI.
if Snapshot.runIfRequested(CommandLine.arguments) { exit(0) }

TrueDriveApp.main()
