import Foundation

// MARK: - 语言

enum Lang: String, CaseIterable {
    case zh, en

    static func current() -> Lang {
        if let raw = UserDefaults.standard.string(forKey: "lang"),
           let l = Lang(rawValue: raw) { return l }
        let loc = Locale.current.identifier.lowercased()
        if loc.hasPrefix("zh") { return .zh }
        return .en
    }

    static func save(_ l: Lang) {
        UserDefaults.standard.set(l.rawValue, forKey: "lang")
    }

    var other: Lang { self == .zh ? .en : .zh }
    var label: String { self == .zh ? "中" : "EN" }
}

// MARK: - 语言变化通知

extension Notification.Name {
    static let langDidChange = Notification.Name("LangDidChange")
}

// MARK: - 本地化表

/// 两语字典。key 沿用 Rust 版 l10n.rs 语义 + Swift 旧版命名，
/// 旧的调用点（AppDelegate / SMCBridge / FanCardView）无需改签名。
func L(_ key: String, _ args: CVarArg...) -> String {
    let table = Lang.current() == .zh ? zh : en
    let raw = table[key] ?? key
    if args.isEmpty { return raw }
    return String(format: raw, locale: Locale(identifier: Lang.current() == .zh ? "zh_CN" : "en_US"), arguments: args)
}

private let zh: [String: String] = [
    // App menu
    "menu.about": "关于 风扇控制",
    "menu.quit": "退出 风扇控制",
    // Hero / header
    "hero.title": "风扇控制",
    "hero.live": "实时监控中",
    "hero.launch_label": "开机自启动",
    "theme.system": "AUTO",
    "theme.light": "LIGHT",
    "theme.dark": "DARK",
    // Metrics
    "metric.cpu": "处理器",
    "metric.memory": "内存",
    "metric.max_temp": "峰值温度",
    // Stat strip
    "stat_cpu": "处理器",
    "stat_memory": "内存",
    "stat_max_temp": "峰值温度",
    // Fans
    "fan.section_title": "风扇",
    "fan.count": "%d 个风扇",
    "fan.not_detected": "未检测到风扇",
    "fan.connecting": "正在连接 SMC…",
    "fan.smc_error": "SMC 通信异常",
    "fan.mode.system": "系统",
    "fan.mode.performance": "性能",
    "fan.mode.manual": "手动",
    "fan.rpm_range": "转速范围",
    "fan.range": "转速范围  %@",
    "fan.target": "目标  %@ RPM",
    "fan.stop": "已停转",
    "fan.passive": "被动散热",
    "fan.manual_hint": "松开滑块后写入转速",
    "fan.mode.system_status": "系统调节中",
    "fan.mode.performance_status": "性能模式，自动激进调节",
    "fan.mode.manual_status": "手动  %@ RPM",
    "fan.error.set_speed": "设置转速失败",
    "fan.error.system_mode": "切换系统模式失败",
    "fan.error.performance_mode": "切换性能模式失败",
    // Footer
    "footer.connected": "SMC 已连接",
    "footer.disconnected": "SMC 未连接",
    "footer.refresh": "每 1 秒刷新",
    "footer.sim": "模拟数据",
    "launch_at_login": "开机自启动",
    // Status bar
    "statusbar.app_title": "打开主窗口",
    "statusbar.loading": "正在读取 SMC…",
    "statusbar.launch_at_login": "开机自启动",
    "statusbar.quit": "退出",
    "statusbar.cpu_usage": "CPU  %d%%",
    "statusbar.mem_usage": "内存  %d%%",
    "statusbar.max_temp": "峰值温度  %d°C  %@",
    "statusbar.fan_mode": "模式：%@",
    "statusbar.mode_system": "Auto",
    "statusbar.mode_performance": "Boost",
    "statusbar.mode_manual": "手动",
    // Sensors
    "sensor.section_title": "温度",
    "sensor.ambient": "环境",
    "sensor.ambient_2": "环境 2",
    "sensor.cpu_proximity": "CPU 近接",
    "sensor.cpu_core": "CPU 核心",
    "sensor.cpu_core_1": "CPU 核心",
    "sensor.cpu_core_2": "CPU 核心 2",
    "sensor.cpu_core_3": "CPU 核心 3",
    "sensor.cpu_core_4": "CPU 核心 4",
    "sensor.cpu_core_5": "CPU 核心 5",
    "sensor.cpu_core_6": "CPU 核心 6",
    "sensor.cpu_core_7": "CPU 核心 7",
    "sensor.cpu_core_8": "CPU 核心 8",
    "sensor.cpu_core_9": "CPU 核心 9",
    "sensor.gpu_proximity": "GPU 近接",
    "sensor.gpu_proximity_2": "GPU 近接 2",
    "sensor.gpu_core": "GPU 核心",
    "sensor.gpu_core_2": "GPU 核心 2",
    "sensor.memory_proximity": "内存近接",
    "sensor.memory_slot_1": "内存插槽 1",
    "sensor.memory_slot_2": "内存插槽 2",
    "sensor.memory_slot_3": "内存插槽 3",
    "sensor.memory_slot_4": "内存插槽 4",
    "sensor.northbridge_proximity": "北桥近接",
    "sensor.northbridge_2": "北桥 2",
    "sensor.northbridge_core": "北桥核心",
    "sensor.heatpipe_1": "热管 1",
    "sensor.heatpipe_2": "热管 2",
    "sensor.heatpipe_3": "热管 3",
    "sensor.palmrest": "掌托",
    "sensor.palmrest_2": "掌托 2",
    "sensor.battery": "电池",
    "sensor.battery_2": "电池 2",
    "sensor.battery_3": "电池 3",
    "sensor.airport": "无线模块",
    "sensor.power": "电源",
    "sensor.power_2": "电源 2",
    "sensor.odd": "光驱",
    "sensor.display": "显示器",
    "sensor.display_2": "显示器 2",
    "sensor.hdd_bay_1": "硬盘位 1",
    "sensor.hdd_bay_2": "硬盘位 2",
    "sensor.hdd_bay_3": "硬盘位 3",
    "sensor.hdd_bay_4": "硬盘位 4",
    "sensor.system_power": "系统功耗",
    // SMC fan fallback name
    "smc.fan_default_name": "风扇 %d",
    // Launch-at-login error
    "launch.enable_failed": "无法开启开机自启动",
    "launch.disable_failed": "无法关闭开机自启动",
    "launch.manual_manage": "请在系统设置的登录项中手动管理",
    // 模拟
    "sim.fan_cpu": "CPU 风扇",
    "sim.fan_gpu": "GPU 风扇",
    "ok": "好",
]

private let en: [String: String] = [
    "menu.about": "About Fan Control",
    "menu.quit": "Quit Fan Control",
    "hero.title": "Fan Control",
    "hero.live": "Live",
    "hero.launch_label": "Launch at login",
    "theme.system": "AUTO",
    "theme.light": "LIGHT",
    "theme.dark": "DARK",
    "metric.cpu": "CPU",
    "metric.memory": "Memory",
    "metric.max_temp": "Peak temp",
    "stat_cpu": "CPU",
    "stat_memory": "Memory",
    "stat_max_temp": "Peak temp",
    "fan.section_title": "Fans",
    "fan.count": "%d fans",
    "fan.not_detected": "No fans detected",
    "fan.connecting": "Connecting to SMC…",
    "fan.smc_error": "SMC unreachable",
    "fan.mode.system": "Auto",
    "fan.mode.performance": "Boost",
    "fan.mode.manual": "Manual",
    "fan.rpm_range": "Range",
    "fan.range": "Range  %@",
    "fan.target": "Target  %@ RPM",
    "fan.stop": "Stopped",
    "fan.passive": "Passive cooling",
    "fan.manual_hint": "Speed is applied on release",
    "fan.mode.system_status": "System-managed",
    "fan.mode.performance_status": "Boost — aggressive auto",
    "fan.mode.manual_status": "Manual  %@ RPM",
    "fan.error.set_speed": "Failed to set speed",
    "fan.error.system_mode": "Failed to switch to Auto",
    "fan.error.performance_mode": "Failed to switch to Boost",
    "footer.connected": "SMC connected",
    "footer.disconnected": "SMC offline",
    "footer.refresh": "refreshing every second",
    "footer.sim": "Simulated",
    "launch_at_login": "Launch at login",
    "statusbar.app_title": "Open main window",
    "statusbar.loading": "Reading SMC…",
    "statusbar.launch_at_login": "Launch at login",
    "statusbar.quit": "Quit",
    "statusbar.cpu_usage": "CPU  %d%%",
    "statusbar.mem_usage": "Memory  %d%%",
    "statusbar.max_temp": "Peak temp  %d°C  %@",
    "statusbar.fan_mode": "Mode: %@",
    "statusbar.mode_system": "Auto",
    "statusbar.mode_performance": "Boost",
    "statusbar.mode_manual": "Manual",
    "sensor.section_title": "Temperature",
    "sensor.ambient": "Ambient",
    "sensor.ambient_2": "Ambient 2",
    "sensor.cpu_proximity": "CPU Proximity",
    "sensor.cpu_core": "CPU Core",
    "sensor.cpu_core_1": "CPU Core",
    "sensor.cpu_core_2": "CPU Core 2",
    "sensor.cpu_core_3": "CPU Core 3",
    "sensor.cpu_core_4": "CPU Core 4",
    "sensor.cpu_core_5": "CPU Core 5",
    "sensor.cpu_core_6": "CPU Core 6",
    "sensor.cpu_core_7": "CPU Core 7",
    "sensor.cpu_core_8": "CPU Core 8",
    "sensor.cpu_core_9": "CPU Core 9",
    "sensor.gpu_proximity": "GPU Proximity",
    "sensor.gpu_proximity_2": "GPU Proximity 2",
    "sensor.gpu_core": "GPU Core",
    "sensor.gpu_core_2": "GPU Core 2",
    "sensor.memory_proximity": "Memory Proximity",
    "sensor.memory_slot_1": "Memory Slot 1",
    "sensor.memory_slot_2": "Memory Slot 2",
    "sensor.memory_slot_3": "Memory Slot 3",
    "sensor.memory_slot_4": "Memory Slot 4",
    "sensor.northbridge_proximity": "Northbridge Proximity",
    "sensor.northbridge_2": "Northbridge 2",
    "sensor.northbridge_core": "Northbridge Core",
    "sensor.heatpipe_1": "Heatpipe 1",
    "sensor.heatpipe_2": "Heatpipe 2",
    "sensor.heatpipe_3": "Heatpipe 3",
    "sensor.palmrest": "Palmrest",
    "sensor.palmrest_2": "Palmrest 2",
    "sensor.battery": "Battery",
    "sensor.battery_2": "Battery 2",
    "sensor.battery_3": "Battery 3",
    "sensor.airport": "Airport",
    "sensor.power": "Power",
    "sensor.power_2": "Power 2",
    "sensor.odd": "Optical Drive",
    "sensor.display": "Display",
    "sensor.display_2": "Display 2",
    "sensor.hdd_bay_1": "HDD Bay 1",
    "sensor.hdd_bay_2": "HDD Bay 2",
    "sensor.hdd_bay_3": "HDD Bay 3",
    "sensor.hdd_bay_4": "HDD Bay 4",
    "sensor.system_power": "System Power",
    "smc.fan_default_name": "Fan %d",
    "launch.enable_failed": "Failed to enable Launch at login",
    "launch.disable_failed": "Failed to disable Launch at login",
    "launch.manual_manage": "Please manage login items in System Settings",
    "sim.fan_cpu": "CPU Fan",
    "sim.fan_gpu": "GPU Fan",
    "ok": "OK",
]
