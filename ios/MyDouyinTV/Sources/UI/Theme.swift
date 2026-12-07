import SwiftUI

/// Colors from tv/android TvTheme.kt, adapted to SwiftUI.
public enum AppTheme {
    public static let ground = Color.black
    public static let surface = Color(white: 0.067)
    public static let surfaceHigh = Color(white: 0.11)
    public static let text = Color.white
    public static let textDim = Color(white: 0.63)
    public static let textFaint = Color(white: 0.44)
    public static let danger = Color(red: 1.0, green: 0.27, blue: 0.23)
    public static let ok = Color(red: 0.19, green: 0.82, blue: 0.35)
    public static let focusRing = Color.white

    public static func accent(_ mode: Mode, info: ModeInfo? = nil) -> Color {
        if let hex = info?.accentColor, let color = parseHex(hex) { return color }
        return Color(mode.fallbackAccent)
    }

    public static func parseHex(_ hex: String) -> Color? {
        let h = hex.trimmingCharacters(in: .whitespaces).replacingOccurrences(of: "#", with: "")
        var value: UInt64 = 0
        guard Scanner(string: h).scanHexInt64(&value) else { return nil }
        switch h.count {
        case 6:
            return Color(red: Double((value >> 16) & 0xFF) / 255,
                         green: Double((value >> 8) & 0xFF) / 255,
                         blue: Double(value & 0xFF) / 255)
        case 8:
            return Color(red: Double((value >> 16) & 0xFF) / 255,
                         green: Double((value >> 8) & 0xFF) / 255,
                         blue: Double(value & 0xFF) / 255,
                         opacity: Double((value >> 24) & 0xFF) / 255)
        default:
            return nil
        }
    }
}

private extension Color {
    init(_ argb: UInt64) {
        self.init(red: Double((argb >> 16) & 0xFF) / 255,
                  green: Double((argb >> 8) & 0xFF) / 255,
                  blue: Double(argb & 0xFF) / 255)
    }
}
