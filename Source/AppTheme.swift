import Cocoa

// MARK: - 主题偏好

enum ThemePref: String, CaseIterable {
    case system, light, dark

    static func current() -> ThemePref {
        let raw = UserDefaults.standard.string(forKey: "theme_pref") ?? "system"
        return ThemePref(rawValue: raw) ?? .system
    }

    /// Rust 版固定使用全大写英文标签（不随语言本地化）。
    var label: String {
        switch self {
        case .system: return "AUTO"
        case .dark:   return "DARK"
        case .light:  return "LIGHT"
        }
    }

    /// UI 上显示的下一个偏好（循环切换）。顺序与 Rust `ThemePref::next` 一致：System → Dark → Light。
    var next: ThemePref {
        switch self {
        case .system: return .dark
        case .dark:   return .light
        case .light:  return .system
        }
    }

    func save() {
        UserDefaults.standard.set(rawValue, forKey: "theme_pref")
    }
}

// MARK: - Palette

/// 一套完整的色板，对齐 Rust 端的 thermal-instrument 语言。
struct Palette {
    let dark: Bool
    let bg: NSColor
    let surface: NSColor
    let track: NSColor
    let hairline: NSColor
    let text: NSColor
    let textSecondary: NSColor
    let textTertiary: NSColor
    let accent: NSColor
    let good: NSColor
    let warning: NSColor
    let danger: NSColor

    /// 是否应用深色外观到窗口（NSApp.appearance）。
    var appearance: NSAppearance? {
        NSAppearance(named: dark ? .darkAqua : .aqua)
    }

    static let light = Palette(
        dark: false,
        bg:             #colorLiteral(red: 0.9607843137, green: 0.9607843137, blue: 0.968627451, alpha: 1),  // #F5F5F7
        surface:        #colorLiteral(red: 1, green: 1, blue: 1, alpha: 1),                             // #FFFFFF
        track:          #colorLiteral(red: 0.9098039216, green: 0.9098039216, blue: 0.9254901961, alpha: 1), // #E8E8EC
        hairline:       #colorLiteral(red: 0.8941176471, green: 0.8941176471, blue: 0.9098039216, alpha: 1), // #E4E4E8
        text:           #colorLiteral(red: 0.1137254902, green: 0.1137254902, blue: 0.1215686275, alpha: 1), // #1D1D1F
        textSecondary:  #colorLiteral(red: 0.431372549, green: 0.431372549, blue: 0.4509803922, alpha: 1),   // #6E6E73
        textTertiary:   #colorLiteral(red: 0.6823529412, green: 0.6823529412, blue: 0.6980392157, alpha: 1), // #AEAEB2
        accent:         #colorLiteral(red: 0, green: 0.4431372549, blue: 0.8901960784, alpha: 1),             // #0071E3
        good:           #colorLiteral(red: 0.2039215686, green: 0.7803921569, blue: 0.3490196078, alpha: 1), // #34C759
        warning:        #colorLiteral(red: 1, green: 0.5843137255, blue: 0, alpha: 1),                       // #FF9500
        danger:         #colorLiteral(red: 1, green: 0.231372549, blue: 0.1882352941, alpha: 1)              // #FF3B30
    )

    static let dark = Palette(
        dark: true,
        bg:             #colorLiteral(red: 0.1098039216, green: 0.1098039216, blue: 0.1176470588, alpha: 1),  // #1C1C1E
        surface:        #colorLiteral(red: 0.1725490196, green: 0.1725490196, blue: 0.1803921569, alpha: 1), // #2C2C2E
        track:          #colorLiteral(red: 0.2274509804, green: 0.2274509804, blue: 0.231372549, alpha: 1),  // #3A3A3C
        hairline:       #colorLiteral(red: 0.2274509804, green: 0.2274509804, blue: 0.231372549, alpha: 1),  // #3A3A3C
        text:           #colorLiteral(red: 0.9607843137, green: 0.9607843137, blue: 0.968627451, alpha: 1),  // #F5F5F7
        textSecondary:  #colorLiteral(red: 0.5960784314, green: 0.5960784314, blue: 0.6156862745, alpha: 1), // #98989D
        textTertiary:   #colorLiteral(red: 0.3882352941, green: 0.3882352941, blue: 0.4, alpha: 1),          // #636366
        accent:         #colorLiteral(red: 0.03921568627, green: 0.5176470588, blue: 1, alpha: 1),            // #0A84FF
        good:           #colorLiteral(red: 0.1882352941, green: 0.8196078431, blue: 0.3450980392, alpha: 1), // #30D158
        warning:        #colorLiteral(red: 1, green: 0.6235294118, blue: 0.03921568627, alpha: 1),           // #FF9F0A
        danger:         #colorLiteral(red: 1, green: 0.2705882353, blue: 0.2274509804, alpha: 1)             // #FF453A
    )

    static func current() -> Palette {
        let pref = ThemePref.current()
        let dark: Bool
        switch pref {
        case .system:
            dark = NSApp.effectiveAppearance.name.rawValue.contains("dark")
        case .dark:
            dark = true
        case .light:
            dark = false
        }
        return dark ? .dark : .light
    }
}

// MARK: - 外观变化订阅通知

extension Notification.Name {
    static let palDidChange = Notification.Name("PalDidChange")
}

// MARK: - AppTheme（向后兼容的静态别名）

enum AppTheme {
    /// 当前色板（按需动态读取）。
    static var pal: Palette { Palette.current() }

    static var isDark: Bool { pal.dark }

    // ------- 兼容旧调用点（MainViewController / FanCardView 都在用） -------
    static var bgPrimary: NSColor        { pal.bg }
    static var bgSecondary: NSColor      { pal.surface }
    static var bgCard: NSColor           { pal.surface }
    static var bgSegment: NSColor         { pal.track }
    static var hairline: NSColor          { pal.hairline }
    static var hairlineStrong: NSColor    { pal.hairline }
    static var textPrimary: NSColor      { pal.text }
    static var textSecondary: NSColor    { pal.textSecondary }
    static var textTertiary: NSColor     { pal.textTertiary }
    static var textQuaternary: NSColor   { pal.textTertiary }
    static var accentBlue: NSColor       { pal.accent }
    static var accentGreen: NSColor      { pal.good }
    static var accentOrange: NSColor     { pal.warning }
    static var accentRed: NSColor        { pal.danger }
    static var divider: NSColor           { pal.hairline }

    /// Apple 风格的 thermal ramp（冷 → 热），与 Rust `theme::thermal_color` 完全一致：
    /// 44°C 绿 → 62°C 黄 → 78°C 橙 → 92°C 红，超出范围钳制到两端。
    static func tempColor(_ t: Double) -> NSColor {
        let stops: [(Double, NSColor)] = [
            (44, NSColor(red: 0x30/255, green: 0xD1/255, blue: 0x58/255, alpha: 1)), // #30D158
            (62, NSColor(red: 0xFF/255, green: 0xD6/255, blue: 0x0A/255, alpha: 1)), // #FFD60A
            (78, NSColor(red: 0xFF/255, green: 0x9F/255, blue: 0x0A/255, alpha: 1)), // #FF9F0A
            (92, NSColor(red: 0xFF/255, green: 0x45/255, blue: 0x3A/255, alpha: 1)), // #FF453A
        ]
        let temp = min(max(t, stops[0].0), stops[stops.count - 1].0)
        for i in 0..<stops.count - 1 {
            let (t0, c0) = stops[i]; let (t1, c1) = stops[i + 1]
            if temp <= t1 {
                let f = (temp - t0) / (t1 - t0)
                return c0.lerp(to: c1, f: f)
            }
        }
        return stops[stops.count - 1].1
    }

    /// CPU / 内存 load ramp（accent → warning → danger）。
    static func fanColor(_ percent: Double) -> NSColor {
        if percent >= 88 { return pal.danger }
        if percent >= 72 { return pal.warning }
        return pal.accent
    }
}

private extension NSColor {
    var toRGB: (CGFloat, CGFloat, CGFloat) {
        let n = usingColorSpace(.sRGB) ?? self
        return (n.redComponent, n.greenComponent, n.blueComponent)
    }

    func lerp(to other: NSColor, f: Double) -> NSColor {
        let a = toRGB, b = other.toRGB
        return NSColor(red: a.0 + (b.0 - a.0) * CGFloat(f),
                       green: a.1 + (b.1 - a.1) * CGFloat(f),
                       blue:  a.2 + (b.2 - a.2) * CGFloat(f),
                       alpha: 1)
    }
}
