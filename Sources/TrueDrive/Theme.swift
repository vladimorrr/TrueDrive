// TrueDrive · Copyright (c) 2026 vladimorrr · PolyForm Noncommercial 1.0.0
import AppKit
import DriveCore
import SwiftUI

extension Color {
    init(hex: UInt32, alpha: Double = 1) {
        self.init(.sRGB, red: Double((hex >> 16) & 0xFF) / 255, green: Double((hex >> 8) & 0xFF) / 255,
                  blue: Double(hex & 0xFF) / 255, opacity: alpha)
    }

    /// A color that follows the window's light/dark appearance.
    init(light: UInt32, dark: UInt32) {
        self.init(nsColor: NSColor(name: nil) { appearance in
            let isDark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            let hex = isDark ? dark : light
            return NSColor(srgbRed: CGFloat((hex >> 16) & 0xFF) / 255, green: CGFloat((hex >> 8) & 0xFF) / 255,
                           blue: CGFloat(hex & 0xFF) / 255, alpha: 1)
        })
    }
}

enum Palette {
    static let accent = Color(light: 0x3A8DF5, dark: 0x58A6FF)
    static let accentSoft = Color(light: 0xEAF3FF, dark: 0x15233A)
    static let background = Color(light: 0xF5F7FA, dark: 0x0D1117)
    static let sidebar = Color(light: 0xEEF2F7, dark: 0x11161E)
    static let card = Color(light: 0xFFFFFF, dark: 0x161B22)
    static let border = Color(light: 0xE2E8F0, dark: 0x262D38)
    static let track = Color(light: 0xE8EDF3, dark: 0x222A35)
    static let good = Color(light: 0x1F9D5C, dark: 0x3FB950)
    static let caution = Color(light: 0xD48A06, dark: 0xE3B341)
    static let bad = Color(light: 0xE0393E, dark: 0xF85149)
    static let unknown = Color(light: 0x8A94A3, dark: 0x7D8590)
    static let slow = Color(light: 0xF0B429, dark: 0xD29922)
    static let verySlow = Color(light: 0xF07B29, dark: 0xDB6D28)
}

extension HealthStatus {
    var color: Color {
        switch self {
        case .good: return Palette.good
        case .caution: return Palette.caution
        case .bad: return Palette.bad
        case .unknown: return Palette.unknown
        }
    }
}

extension HealthFactor.Severity {
    var color: Color {
        switch self {
        case .info: return Palette.accent
        case .caution: return Palette.caution
        case .bad: return Palette.bad
        }
    }
    var symbol: String {
        switch self {
        case .info: return "info.circle.fill"
        case .caution: return "exclamationmark.triangle.fill"
        case .bad: return "xmark.octagon.fill"
        }
    }
}

extension Font {
    static func rounded(_ size: CGFloat, _ weight: Font.Weight = .semibold) -> Font {
        .system(size: size, weight: weight, design: .rounded)
    }
}
