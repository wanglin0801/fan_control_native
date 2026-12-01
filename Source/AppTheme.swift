import Cocoa

// MARK: - 浅色主题颜色

enum AppTheme {
    // 背景层
    static let bgPrimary = NSColor(red: 0.96, green: 0.96, blue: 0.97, alpha: 1.0)      // #F5F5F7
    static let bgSecondary = NSColor(red: 0.98, green: 0.98, blue: 0.98, alpha: 1.0)     // #FAFAFB
    static let bgTertiary = NSColor(red: 0.94, green: 0.94, blue: 0.95, alpha: 1.0)      // #F0F0F2
    static let bgCard = NSColor.white
    static let bgSegment = NSColor(white: 0, alpha: 0.05)

    // 强调色
    static let accentBlue = NSColor(red: 0.0, green: 0.44, blue: 0.89, alpha: 1.0)       // #0071E3
    static let accentGreen = NSColor(red: 0.20, green: 0.78, blue: 0.35, alpha: 1.0)     // #34C759
    static let accentOrange = NSColor(red: 1.0, green: 0.62, blue: 0.04, alpha: 1.0)     // #FF9F0A
    static let accentRed = NSColor(red: 1.0, green: 0.23, blue: 0.19, alpha: 1.0)        // #FF3B30
    static let accentPurple = NSColor(red: 0.75, green: 0.35, blue: 0.95, alpha: 1.0)    // #BF5AF2
    static let accentTeal = NSColor(red: 0.25, green: 0.78, blue: 0.88, alpha: 1.0)      // #40C8E0

    // 文字
    static let textPrimary = NSColor(red: 0.11, green: 0.11, blue: 0.12, alpha: 1.0)     // #1D1D1F
    static let textSecondary = NSColor(red: 0.43, green: 0.43, blue: 0.45, alpha: 1.0)   // #6E6E73
    static let textTertiary = NSColor(red: 0.53, green: 0.53, blue: 0.55, alpha: 1.0)    // #86868B
    static let textQuaternary = NSColor(red: 0.68, green: 0.68, blue: 0.70, alpha: 1.0)  // #AEAEB2

    // 分割线
    static let hairline = NSColor(white: 0, alpha: 0.06)
    static let hairlineStrong = NSColor(white: 0, alpha: 0.09)
    static let divider = NSColor(white: 0, alpha: 0.06)

    static func tempColor(_ temp: Double) -> NSColor {
        if temp < 45 { return accentGreen }
        if temp < 65 { return accentBlue }
        if temp < 80 { return accentOrange }
        if temp < 95 { return accentRed }
        return NSColor(red: 1.0, green: 0.19, blue: 0.16, alpha: 1.0)
    }

    static func fanColor(_ percent: Double) -> NSColor {
        if percent < 30 { return accentGreen }
        if percent < 60 { return accentBlue }
        if percent < 85 { return accentOrange }
        return accentRed
    }
}
