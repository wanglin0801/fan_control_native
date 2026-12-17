import Cocoa
import IOKit
import Darwin
import ServiceManagement

// MARK: - 数据模型

enum FanMode: Int {
    case system = 0      // 系统管理（SMC 原生）
    case performance = 1 // 性能模式（自动激进调节）
    case manual = 2      // 手动模式（用户完全控制）
}

struct FanData {
    var id: Int
    var name: String
    var actualSpeed: Double
    var minSpeed: Double
    var maxSpeed: Double
    var targetSpeed: Double
    var mode: FanMode

    var isManual: Bool { mode == .manual }

    var speedPercent: Double {
        let range = maxSpeed - minSpeed
        guard range > 0 else { return 0 }
        return min(max((actualSpeed - minSpeed) / range * 100, 0), 100)
    }
}

struct SensorData {
    var key: String
    var name: String
    var value: Double
}

struct SystemData {
    var fans: [FanData] = []
    var sensors: [SensorData] = []
    var cpuUsage: Double = 0
    var memUsage: Double = 0
    var maxTemp: Double = 0
    var maxTempName: String = ""
    var connected: Bool = false
}

// MARK: - AppDelegate

class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private var mainWindow: NSWindow?
    private var statusItem: NSStatusItem?
    private var refreshTimer: Timer?
    private var mainViewController: MainViewController?

    private var cpuName: String = ""
    private var modelName: String = ""

    // CPU 使用率增量计算
    private var prevTotalActive: Double = 0
    private var prevTotalTicks: Double = 0
    private var cachedCPUUsage: Double = 0
    private var lastCPUUsageTime: Date = .distantPast

    // 内存使用率缓存
    private var cachedMemUsage: Double = 0
    private var lastMemUsageTime: Date = .distantPast

    // 当前数据
    private var currentData = SystemData()

    // 性能模式跟踪（SMC 只区分手动/自动，需本地记录哪些风扇是性能模式）
    private var performanceFanIds: Set<Int> = []
    private var manualFanIds: Set<Int> = []
    private var perfTimer: Timer?
    // 防止后台刷新重入
    private var isRefreshing = false

    // 状态栏图标缓存：仅在 maxPercent 变化超过阈值时重绘，避免每 2 秒全量重绘
    private var lastStatusIconPercent: Double = -1

    // 开机自启动
    var isLaunchAtLoginEnabled: Bool {
        get { LaunchAtLoginManager.isEnabled }
        set { LaunchAtLoginManager.setEnabled(newValue) }
    }

    #if SIMULATE
    private var simFans: [FanData] = []
    private var simTimer: Timer?
    private var simCpuUsage: Double = 15
    private var simCpuTarget: Double = 15
    private var simTick: Int = 0
    #endif

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        return false
    }

    func applicationSupportsSecureRestorableState(_ app: NSApplication) -> Bool {
        return true
    }

    // 点击 Dock 图标重新打开应用
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        showMainWindow()
        return true
    }

    // MARK: - Launch

    func applicationDidFinishLaunching(_ notification: Notification) {
        cpuName = SMCBridge.shared.getCPUName()
        modelName = SMCBridge.shared.getModelName()

        // 启动时显示 Dock 图标
        NSApp.setActivationPolicy(.regular)

        setupMainWindow()
        setupStatusBarItem()

        #if SIMULATE
        startSimulation()
        #endif

        startDataRefresh()

        // 监听系统休眠/唤醒，唤醒后恢复风扇控制
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleSystemSleep),
            name: NSWorkspace.willSleepNotification, object: nil)
        NSWorkspace.shared.notificationCenter.addObserver(
            self, selector: #selector(handleSystemWake),
            name: NSWorkspace.didWakeNotification, object: nil)
    }

    // MARK: - Main Window

    private func setupMainWindow() {
        let vc = MainViewController()
        vc.onSetFanSpeed = { [weak self] fanId, rpm, completion in
            self?.setFanSpeed(fanId: fanId, rpm: rpm, completion: completion)
        }
        vc.onSetFanMode = { [weak self] fanId, mode, completion in
            self?.setFanMode(fanId: fanId, mode: mode, completion: completion)
        }
        vc.onToggleLaunchAtLogin = { [weak self] enabled in
            self?.handleLaunchAtLoginToggle(enabled)
        }
        vc.cpuName = cpuName
        vc.modelName = modelName
        vc.isLaunchAtLoginEnabled = isLaunchAtLoginEnabled
        self.mainViewController = vc

        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 620, height: 880),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.delegate = self
        window.center()
        window.minSize = NSSize(width: 520, height: 620)
        // 用 contentView 直接装配（而非 contentViewController），由窗口驱动内容尺寸；
        // 内容宽度在 MainViewController 中用显式常量跟随窗口，避免自引用宽度链收缩窗口。
        window.contentView = vc.view
        window.setContentSize(NSSize(width: 620, height: 880))
        window.makeKeyAndOrderFront(self)
        mainWindow = window

        // 让窗口跟随用户设定的主题偏好（浅色/深色/跟随系统）。
        NSApp.appearance = AppTheme.pal.appearance
        vc.refreshAppearance()
        // 监听系统外观变化：KVO NSApp.effectiveAppearance（偏好为 .system 时生效）。
        NSApp.addObserver(self, forKeyPath: "effectiveAppearance",
                          options: [.new], context: nil)
    }

    override func observeValue(forKeyPath keyPath: String?, of object: Any?,
                               change: [NSKeyValueChangeKey: Any]?, context: UnsafeMutableRawPointer?) {
        if keyPath == "effectiveAppearance" && ThemePref.current() == .system {
            NSApp.appearance = AppTheme.pal.appearance
            NotificationCenter.default.post(name: .palDidChange, object: nil)
        }
    }

    deinit {
        NSApp.removeObserver(self, forKeyPath: "effectiveAppearance")
    }

    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        // 窗口关闭后切换为 accessory 模式，从 Dock 栏移除，仅保留菜单栏图标
        NSApp.setActivationPolicy(.accessory)
        return false
    }

    // MARK: - Status Bar

    private func setupStatusBarItem() {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.variableLength)
        if let button = statusItem?.button {
            button.image = createGaugeIcon(percent: 0, color: AppTheme.fanColor(0))
            button.image?.isTemplate = false
        }

        let menu = NSMenu()
        menu.addItem(NSMenuItem(title: L("statusbar.app_title"), action: #selector(showMainWindow), keyEquivalent: ""))
        menu.addItem(.separator())
        menu.addItem(NSMenuItem(title: L("statusbar.loading"), action: nil, keyEquivalent: ""))
        menu.addItem(.separator())

        let launchItem = NSMenuItem(title: L("statusbar.launch_at_login"), action: #selector(toggleLaunchAtLogin), keyEquivalent: "")
        launchItem.target = self
        launchItem.state = isLaunchAtLoginEnabled ? .on : .off
        menu.addItem(launchItem)

        menu.addItem(NSMenuItem(title: L("statusbar.quit"), action: #selector(NSApplication.terminate(_:)), keyEquivalent: "q"))
        statusItem?.menu = menu

        updateStatusMenu()
    }

    @objc private func showMainWindow() {
        guard let window = mainWindow else { return }

        // 恢复 Dock 栏图标
        NSApp.setActivationPolicy(.regular)

        // 如果窗口被最小化，先取消最小化
        if window.isMiniaturized {
            window.deminiaturize(nil)
        }

        // 如果窗口被隐藏（orderOut），重新显示
        if !window.isVisible {
            window.makeKeyAndOrderFront(nil)
        } else {
            // 窗口已可见，仅置前
            window.orderFrontRegardless()
        }

        NSApplication.shared.activate(ignoringOtherApps: true)
    }

    @objc private func statusMenuSetFanMode(_ sender: NSMenuItem) {
        let fanId = sender.tag
        // 根据菜单标题判断模式
        let title = sender.title
        let mode: FanMode
        if title == L("statusbar.mode_system") {
            mode = .system
        } else if title == L("statusbar.mode_performance") {
            mode = .performance
        } else {
            mode = .manual
        }
        setFanMode(fanId: fanId, mode: mode) { [weak self] success in
            guard let self = self, success else { return }
            // 更新子菜单中的选中状态
            if let menu = self.statusItem?.menu {
                for item in menu.items where item.tag == fanId && item.submenu != nil {
                    for subItem in item.submenu?.items ?? [] {
                        subItem.state = subItem === sender ? .on : .off
                    }
                }
            }
            // 刷新数据以更新 UI
            self.refreshData()
        }
    }

    @objc private func toggleLaunchAtLogin() {
        let newValue = !isLaunchAtLoginEnabled
        let ok = LaunchAtLoginManager.setEnabled(newValue)
        if ok {
            isLaunchAtLoginEnabled = newValue
            // 更新菜单项状态
            if let menu = statusItem?.menu {
                for item in menu.items where item.action == #selector(toggleLaunchAtLogin) {
                    item.state = newValue ? .on : .off
                }
            }
            // 通知 UI 更新
            mainViewController?.updateLaunchAtLogin(newValue)
        } else {
            let alert = NSAlert()
            alert.messageText = newValue ? L("launch.enable_failed") : L("launch.disable_failed")
            alert.informativeText = L("launch.manual_manage")
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("ok"))
            if let window = mainWindow {
                alert.beginSheetModal(for: window, completionHandler: nil)
            }
        }
    }

    private func handleLaunchAtLoginToggle(_ enabled: Bool) {
        let ok = LaunchAtLoginManager.setEnabled(enabled)
        if ok {
            isLaunchAtLoginEnabled = enabled
            // 同步状态栏菜单
            if let menu = statusItem?.menu {
                for item in menu.items where item.action == #selector(toggleLaunchAtLogin) {
                    item.state = enabled ? .on : .off
                }
            }
        } else {
            // 回滚 UI 开关
            mainViewController?.updateLaunchAtLogin(!enabled)
            let alert = NSAlert()
            alert.messageText = enabled ? L("launch.enable_failed") : L("launch.disable_failed")
            alert.informativeText = L("launch.manual_manage")
            alert.alertStyle = .warning
            alert.addButton(withTitle: L("ok"))
            if let window = mainWindow {
                alert.beginSheetModal(for: window, completionHandler: nil)
            }
        }
    }

    /// 标记菜单是否已初始化，避免每次 updateStatusMenu 都重建菜单项导致悬停跳动
    private var statusMenuInitialized = false

    private func updateStatusMenu() {
        // 使用 currentData 避免重复 SMC 读取
        let fans = currentData.fans
        let maxTemp = currentData.maxTemp
        let cpuUsage = currentData.cpuUsage
        let memUsage = currentData.memUsage

        let maxPercent = fans.map { $0.speedPercent }.max() ?? 0
        // 仅在百分比变化超过 1% 时重绘图标，避免每 2 秒无谓重绘
        if abs(maxPercent - lastStatusIconPercent) >= 1.0 || lastStatusIconPercent < 0 {
            lastStatusIconPercent = maxPercent
            if let button = statusItem?.button {
                let color = AppTheme.fanColor(maxPercent)
                button.image = createGaugeIcon(percent: maxPercent, color: color)
                button.image?.isTemplate = false
            }
        }

        guard let menu = statusItem?.menu else { return }

        if !statusMenuInitialized {
            // 首次构建菜单结构（等风扇数据到位后再构建，避免空菜单）
            guard !fans.isEmpty else { return }
            buildStatusMenuItems(menu, fans: fans, maxTemp: maxTemp, cpuUsage: cpuUsage, memUsage: memUsage)
            statusMenuInitialized = true
        } else {
            // 后续只更新文本内容，不重建菜单项，避免悬停高亮跳动
            updateStatusMenuItems(menu, fans: fans, maxTemp: maxTemp, cpuUsage: cpuUsage, memUsage: memUsage)
        }
    }

    /// 首次构建状态栏菜单的动态部分（CPU/内存/温度/风扇信息 + 模式选择子菜单）
    private func buildStatusMenuItems(_ menu: NSMenu, fans: [FanData], maxTemp: Double, cpuUsage: Double, memUsage: Double) {
        // 移除"正在加载"占位项及其后的分隔线（index 2 和 3）
        if menu.items.count > 3 {
            menu.removeItem(at: 3) // 分隔线
            menu.removeItem(at: 2) // "正在加载"占位项
        }
        var insertIndex = 2

        let cpuItem = NSMenuItem(title: L("statusbar.cpu_usage", cpuUsage), action: nil, keyEquivalent: "")
        cpuItem.isEnabled = false
        cpuItem.tag = 100  // 标记为 CPU 项
        menu.insertItem(cpuItem, at: insertIndex); insertIndex += 1

        let memItem = NSMenuItem(title: L("statusbar.mem_usage", memUsage), action: nil, keyEquivalent: "")
        memItem.isEnabled = false
        memItem.tag = 101  // 标记为内存项
        menu.insertItem(memItem, at: insertIndex); insertIndex += 1

        let tempItem = NSMenuItem(title: L("statusbar.max_temp", maxTemp, currentData.maxTempName), action: nil, keyEquivalent: "")
        tempItem.isEnabled = false
        tempItem.tag = 102  // 标记为温度项
        menu.insertItem(tempItem, at: insertIndex); insertIndex += 1

        for fan in fans {
            let title = String(format: "%@: %.0f RPM (%.0f%%)", fan.name, fan.actualSpeed, fan.speedPercent)
            let fanItem = NSMenuItem(title: title, action: nil, keyEquivalent: "")
            fanItem.isEnabled = false
            fanItem.tag = 200 + fan.id  // 标记为风扇信息项
            menu.insertItem(fanItem, at: insertIndex); insertIndex += 1

            // 模式选择子菜单
            let modeSubmenu = NSMenu()
            let modeTitle = String(format: L("statusbar.fan_mode"), fan.name)
            let modeItem = NSMenuItem(title: modeTitle, action: nil, keyEquivalent: "")
            modeItem.submenu = modeSubmenu
            modeItem.tag = 300 + fan.id  // 标记为模式选择项
            menu.insertItem(modeItem, at: insertIndex); insertIndex += 1

            let systemItem = NSMenuItem(title: L("statusbar.mode_system"), action: #selector(statusMenuSetFanMode(_:)), keyEquivalent: "")
            systemItem.target = self
            systemItem.tag = fan.id
            systemItem.state = fan.mode == .system ? .on : .off
            modeSubmenu.addItem(systemItem)

            let perfItem = NSMenuItem(title: L("statusbar.mode_performance"), action: #selector(statusMenuSetFanMode(_:)), keyEquivalent: "")
            perfItem.target = self
            perfItem.tag = fan.id
            perfItem.state = fan.mode == .performance ? .on : .off
            modeSubmenu.addItem(perfItem)

        }
    }

    /// 只更新已有菜单项的文本和状态，不重建结构，避免悬停跳动
    private func updateStatusMenuItems(_ menu: NSMenu, fans: [FanData], maxTemp: Double, cpuUsage: Double, memUsage: Double) {
        for item in menu.items {
            if item.tag == 100 {
                item.title = L("statusbar.cpu_usage", cpuUsage)
            } else if item.tag == 101 {
                item.title = L("statusbar.mem_usage", memUsage)
            } else if item.tag == 102 {
                if maxTemp > 0 {
                    item.isHidden = false
                    item.title = L("statusbar.max_temp", maxTemp, currentData.maxTempName)
                } else {
                    item.isHidden = true
                }
            } else if item.tag >= 200 && item.tag < 300 {
                let fanId = item.tag - 200
                if let fan = fans.first(where: { $0.id == fanId }) {
                    item.title = String(format: "%@: %.0f RPM (%.0f%%)", fan.name, fan.actualSpeed, fan.speedPercent)
                }
            } else if item.tag >= 300 && item.tag < 400 {
                let fanId = item.tag - 300
                if let fan = fans.first(where: { $0.id == fanId }) {
                    // 更新子菜单中模式项的选中状态
                    for subItem in item.submenu?.items ?? [] {
                        if subItem.title == L("statusbar.mode_system") {
                            subItem.state = fan.mode == .system ? .on : .off
                        } else if subItem.title == L("statusbar.mode_performance") {
                            subItem.state = fan.mode == .performance ? .on : .off
                        }
                    }
                }
            }
        }
    }

    // MARK: - Data Refresh

    private func startDataRefresh() {
        refreshData()
        let timer = Timer(timeInterval: 2.0, repeats: true) { [weak self] _ in
            self?.refreshData()
        }
        // 加入 common mode，避免菜单栏弹出或 modal 对话框时定时器暂停
        RunLoop.main.add(timer, forMode: .common)
        refreshTimer = timer
    }

    private func refreshData() {
        #if SIMULATE
        let simSensors = simGetTemperatures()
        currentData = SystemData(
            fans: simFans.map { FanData(id: $0.id, name: $0.name, actualSpeed: $0.actualSpeed,
                                        minSpeed: $0.minSpeed, maxSpeed: $0.maxSpeed,
                                        targetSpeed: $0.targetSpeed, mode: $0.mode) },
            sensors: simSensors,
            cpuUsage: simCpuUsage,
            memUsage: 45,
            maxTemp: simSensors.first?.value ?? 0,
            maxTempName: simSensors.first?.name ?? "",
            connected: true
        )
        mainViewController?.updateData(currentData)
        updateStatusMenu()
        return
        #endif

        // 在主线程拷贝 fan mode 跟踪集合，避免后台读取时的数据竞争
        let manualIds = manualFanIds
        let perfIds = performanceFanIds

        // SMC 读取在后台线程执行，避免内核调用阻塞主线程
        DispatchQueue.global(qos: .userInitiated).async { [weak self] in
            guard let self = self else { return }

            // 防止重入：如果上一次刷新尚未完成，跳过本次
            objc_sync_enter(self)
            if self.isRefreshing {
                objc_sync_exit(self)
                return
            }
            self.isRefreshing = true
            objc_sync_exit(self)

            let smc = SMCBridge.shared
            let connected = smc.open()

            let fans = smc.getAllFans()
            let sensors = smc.getAllTemperatures()
            let cpuUsage = self.getCPUUsage()
            let memUsage = self.getMemoryUsage()
            let maxTemp = sensors.first?.value ?? 0
            let maxTempName = sensors.first?.name ?? ""

            let data = SystemData(
                fans: fans.map { f in
                    let resolvedMode: FanMode
                    if f.isManual {
                        // SMC 报告为手动：可能是手动模式或性能模式（性能模式也是通过 setfan 实现的）
                        resolvedMode = manualIds.contains(f.id) ? .manual : .performance
                    } else {
                        resolvedMode = .system
                    }
                    return FanData(id: f.id, name: f.name, actualSpeed: Double(f.actualSpeed),
                            minSpeed: Double(f.minSpeed), maxSpeed: Double(f.maxSpeed),
                            targetSpeed: Double(f.targetSpeed), mode: resolvedMode)
                },
                sensors: sensors.map { s in
                    SensorData(key: s.key, name: s.name, value: Double(s.value))
                },
                cpuUsage: cpuUsage,
                memUsage: memUsage,
                maxTemp: Double(maxTemp),
                maxTempName: maxTempName,
                connected: connected
            )

            DispatchQueue.main.async {
                self.currentData = data
                self.isRefreshing = false
                self.mainViewController?.updateData(data)
                self.updateStatusMenu()
            }
        }
    }

    // MARK: - Fan Control (via privileged daemon)

    private static let smcSocketPath = "/tmp/com.fancontrol.smc.sock"

    private func setFanSpeed(fanId: Int, rpm: Double, completion: @escaping (Bool) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            let success = self.runSMCHelper(command: "setfan", args: ["\(fanId)", "\(rpm)"])
            DispatchQueue.main.async { completion(success) }
        }
    }

    private func setFanMode(fanId: Int, mode: FanMode, completion: @escaping (Bool) -> Void) {
        #if SIMULATE
        let ok = simSetFanMode(fanId: fanId, mode: mode)
        DispatchQueue.main.async { completion(ok) }
        return
        #endif

        // 更新跟踪集合
        performanceFanIds.remove(fanId)
        manualFanIds.remove(fanId)
        if mode == .performance { performanceFanIds.insert(fanId) }
        if mode == .manual { manualFanIds.insert(fanId) }

        DispatchQueue.global(qos: .userInitiated).async {
            let success: Bool
            switch mode {
            case .system:
                success = self.runSMCHelper(command: "setauto", args: ["\(fanId)"])
            case .performance:
                let temp = self.currentData.maxTemp
                let fan = self.currentData.fans.first(where: { $0.id == fanId })
                let minSpd = fan?.minSpeed ?? 0
                let maxSpd = fan?.maxSpeed ?? 6000
                let targetRpm = PerformanceMode.targetRpm(temp: temp, minSpeed: minSpd, maxSpeed: maxSpd)
                success = self.runSMCHelper(command: "setfan", args: ["\(fanId)", "\(targetRpm)"])
            case .manual:
                let fan = self.currentData.fans.first(where: { $0.id == fanId })
                let rpm = fan?.targetSpeed ?? fan?.minSpeed ?? 0
                success = self.runSMCHelper(command: "setfan", args: ["\(fanId)", "\(rpm)"])
            }
            DispatchQueue.main.async {
                if success {
                    self.updatePerformanceTimer()
                }
                completion(success)
            }
        }
    }

    /// 性能模式自动调节定时器
    private func updatePerformanceTimer() {
        if performanceFanIds.isEmpty {
            perfTimer?.invalidate()
            perfTimer = nil
        } else if perfTimer == nil {
            perfTimer = Timer.scheduledTimer(withTimeInterval: 3.0, repeats: true) { [weak self] _ in
                self?.adjustPerformanceFans()
            }
        }
    }

    private func adjustPerformanceFans() {
        #if SIMULATE
        return
        #endif
        guard !performanceFanIds.isEmpty else { return }
        let temp = currentData.maxTemp
        for fanId in performanceFanIds {
            guard let fan = currentData.fans.first(where: { $0.id == fanId }) else { continue }
            let targetRpm = PerformanceMode.targetRpm(temp: temp, minSpeed: fan.minSpeed, maxSpeed: fan.maxSpeed)
            DispatchQueue.global(qos: .userInitiated).async {
                _ = self.runSMCHelper(command: "setfan", args: ["\(fanId)", "\(targetRpm)"])
            }
        }
    }

    // MARK: - Sleep / Wake

    /// 系统休眠前：暂停定时器，并将所有非系统模式风扇交回 SMC 系统管理，
    /// 避免合盖休眠期间风扇持续运转导致跑电。唤醒后由 restoreFanSettingsAfterWake 恢复。
    @objc private func handleSystemSleep() {
        refreshTimer?.invalidate()
        refreshTimer = nil
        perfTimer?.invalidate()
        perfTimer = nil

        #if SIMULATE
        return
        #endif

        // 不清理 performanceFanIds / manualFanIds，唤醒后需依据它们恢复用户设置。
        let fansToRestore = performanceFanIds.union(manualFanIds)
        guard !fansToRestore.isEmpty else { return }

        // willSleepNotification 时间窗口有限，在后台线程快速统一下发 setauto。
        DispatchQueue.global(qos: .userInitiated).async {
            for fanId in fansToRestore {
                _ = self.runSMCHelper(command: "setauto", args: ["\(fanId)"])
            }
        }
    }

    /// 系统唤醒后：延迟恢复风扇控制设置和定时器
    @objc private func handleSystemWake() {
        // 唤醒后 SMC 可能需要短暂时间稳定，延迟 3 秒再恢复
        DispatchQueue.main.asyncAfter(deadline: .now() + 3.0) { [weak self] in
            guard let self = self else { return }
            self.restoreFanSettingsAfterWake()
            self.startDataRefresh()
            self.updatePerformanceTimer()
        }
    }

    /// 唤醒后重新下发所有非系统模式的风扇设置
    private func restoreFanSettingsAfterWake() {
        #if SIMULATE
        return
        #endif

        // 先刷新一次数据，获取当前风扇信息（minSpeed/maxSpeed 等）
        let smc = SMCBridge.shared
        _ = smc.open()
        let fans = smc.getAllFans()
        let maxTemp = smc.getAllTemperatures().first?.value ?? 0

        // 恢复性能模式风扇
        for fanId in performanceFanIds {
            guard let fan = fans.first(where: { $0.id == fanId }) else { continue }
            let targetRpm = PerformanceMode.targetRpm(
                temp: Double(maxTemp),
                minSpeed: Double(fan.minSpeed),
                maxSpeed: Double(fan.maxSpeed))
            DispatchQueue.global(qos: .userInitiated).async {
                _ = self.runSMCHelper(command: "setfan", args: ["\(fanId)", "\(targetRpm)"])
            }
        }

        // 恢复手动模式风扇
        for fanId in manualFanIds {
            guard let fan = fans.first(where: { $0.id == fanId }) else { continue }
            let rpm = Double(fan.targetSpeed > 0 ? fan.targetSpeed : fan.minSpeed)
            DispatchQueue.global(qos: .userInitiated).async {
                _ = self.runSMCHelper(command: "setfan", args: ["\(fanId)", "\(rpm)"])
            }
        }
    }

    private func runSMCHelper(command: String, args: [String]) -> Bool {
        if let result = sendToDaemon(command: command, args: args) {
            return result
        }
        if !launchDaemon() {
            return false
        }
        for _ in 0..<50 {
            if let result = sendToDaemon(command: command, args: args) {
                return result
            }
            Thread.sleep(forTimeInterval: 0.1)
        }
        return false
    }

    private func sendToDaemon(command: String, args: [String]) -> Bool? {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return nil }
        defer { close(fd) }

        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        Self.smcSocketPath.withCString { cstr in
            withUnsafeMutablePointer(to: &addr.sun_path) {
                $0.withMemoryRebound(to: CChar.self, capacity: 108) { dst in
                    _ = strncpy(dst, cstr, 107)
                }
            }
        }

        let connectResult = withUnsafePointer(to: &addr) { addrPtr in
            addrPtr.withMemoryRebound(to: sockaddr.self, capacity: 1) { sockaddrPtr in
                connect(fd, sockaddrPtr, socklen_t(MemoryLayout<sockaddr_un>.size))
            }
        }
        guard connectResult == 0 else { return nil }

        var cmd = command
        for a in args { cmd += " \(a)" }
        cmd += "\n"
        let cmdData = Array(cmd.utf8)
        _ = cmdData.withUnsafeBufferPointer { buf in
            send(fd, buf.baseAddress, buf.count, 0)
        }

        var buffer = [CChar](repeating: 0, count: 64)
        let bytesRead = recv(fd, &buffer, buffer.count - 1, 0)
        guard bytesRead > 0 else { return false }
        let response = String(cString: buffer).trimmingCharacters(in: .whitespacesAndNewlines)
        return response == "OK"
    }

    private func launchDaemon() -> Bool {
        let helperPath = Bundle.main.bundleURL
            .appendingPathComponent("Contents/Helpers/smc_helper")
            .path
        let escapedPath = helperPath.replacingOccurrences(of: "\"", with: "\\\"")
        let script = "do shell script \"\\\"\(escapedPath)\\\" daemon >/dev/null 2>&1 &\" with administrator privileges"
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/osascript")
        process.arguments = ["-e", script]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        do {
            try process.run()
            process.waitUntilExit()
        } catch {
            return false
        }
        return process.terminationStatus == 0
    }

    // MARK: - CPU Usage

    private func getCPUUsage() -> Double {
        let now = Date()
        if now.timeIntervalSince(lastCPUUsageTime) < 1.0 {
            return cachedCPUUsage
        }
        var cpuLoad = host_cpu_load_info()
        var count = mach_msg_type_number_t(MemoryLayout<host_cpu_load_info>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &cpuLoad) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics(mach_host_self(), HOST_CPU_LOAD_INFO, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return cachedCPUUsage }
        let user = Double(cpuLoad.cpu_ticks.0)
        let system = Double(cpuLoad.cpu_ticks.1)
        let idle = Double(cpuLoad.cpu_ticks.2)
        let nice = Double(cpuLoad.cpu_ticks.3)
        let active = user + system + nice
        let total = active + idle
        guard total > 0 else { return cachedCPUUsage }
        var usage: Double
        if prevTotalTicks > 0 {
            let deltaActive = active - prevTotalActive
            let deltaTicks = total - prevTotalTicks
            if deltaTicks > 0 {
                usage = (deltaActive / deltaTicks) * 100.0
            } else {
                usage = cachedCPUUsage
            }
        } else {
            usage = (active / total) * 100.0
        }
        prevTotalActive = active
        prevTotalTicks = total
        cachedCPUUsage = max(0, min(100, usage))
        lastCPUUsageTime = now
        return cachedCPUUsage
    }

    // MARK: - Memory Usage

    private func getMemoryUsage() -> Double {
        let now = Date()
        if now.timeIntervalSince(lastMemUsageTime) < 1.0 {
            return cachedMemUsage
        }
        var vmStats = vm_statistics64()
        var count = mach_msg_type_number_t(MemoryLayout<vm_statistics64>.stride / MemoryLayout<integer_t>.stride)
        let result = withUnsafeMutablePointer(to: &vmStats) {
            $0.withMemoryRebound(to: integer_t.self, capacity: Int(count)) {
                host_statistics64(mach_host_self(), HOST_VM_INFO64, $0, &count)
            }
        }
        guard result == KERN_SUCCESS else { return cachedMemUsage }
        let pageSize = Double(vm_kernel_page_size)
        let active = Double(vmStats.active_count) * pageSize
        let wired = Double(vmStats.wire_count) * pageSize
        let compressed = Double(vmStats.compressor_page_count) * pageSize
        let inactive = Double(vmStats.inactive_count) * pageSize
        let free = Double(vmStats.free_count) * pageSize
        let total = active + wired + compressed + inactive + free
        let used = active + wired + compressed
        guard total > 0 else { return cachedMemUsage }
        cachedMemUsage = (used / total) * 100.0
        lastMemUsageTime = now
        return cachedMemUsage
    }

    // MARK: - Status Bar Icon

    private func createGaugeIcon(percent: Double, color: NSColor) -> NSImage {
        let size = NSSize(width: 26, height: 18)
        let image = NSImage(size: size)
        image.lockFocus()
        let center = NSPoint(x: 13, y: 5)
        let radius: CGFloat = 8
        let lineWidth: CGFloat = 2.5
        let clampedPercent = max(0, min(100, percent))
        let progressAngle = 180.0 - (180.0 * clampedPercent / 100.0)

        let bgPath = NSBezierPath()
        bgPath.appendArc(withCenter: center, radius: radius, startAngle: 180, endAngle: 0, clockwise: true)
        bgPath.lineWidth = lineWidth
        bgPath.lineCapStyle = .round
        NSColor(white: 0.4, alpha: 0.35).setStroke()
        bgPath.stroke()

        if clampedPercent > 1 {
            let progressPath = NSBezierPath()
            progressPath.appendArc(withCenter: center, radius: radius, startAngle: 180, endAngle: progressAngle, clockwise: true)
            progressPath.lineWidth = lineWidth
            progressPath.lineCapStyle = .round
            color.setStroke()
            progressPath.stroke()
        }

        let needleRadian = CGFloat(progressAngle) * .pi / 180.0
        let needleLength = radius - 1.5
        let needleEnd = NSPoint(x: center.x + cos(needleRadian) * needleLength, y: center.y + sin(needleRadian) * needleLength)
        let needlePath = NSBezierPath()
        needlePath.move(to: center)
        needlePath.line(to: needleEnd)
        needlePath.lineWidth = 1.5
        needlePath.lineCapStyle = .round
        color.setStroke()
        needlePath.stroke()

        let dotRect = NSRect(x: center.x - 1.8, y: center.y - 1.8, width: 3.6, height: 3.6)
        let dotPath = NSBezierPath(ovalIn: dotRect)
        color.setFill()
        dotPath.fill()

        image.unlockFocus()
        return image
    }

    // MARK: - Simulation

    #if SIMULATE
    private func startSimulation() {
        simFans = [
            FanData(id: 0, name: L("sim.fan_cpu"), actualSpeed: 1200, minSpeed: 1200, maxSpeed: 6000, targetSpeed: 1200, mode: .system),
            FanData(id: 1, name: L("sim.fan_gpu"), actualSpeed: 1000, minSpeed: 1000, maxSpeed: 5500, targetSpeed: 1000, mode: .system),
        ]
        simTimer = Timer.scheduledTimer(withTimeInterval: 0.3, repeats: true) { [weak self] _ in
            self?.updateSimulation()
        }
    }

    private var simSensorsTemp: Double = 45.0

    private func updateSimulation() {
        simTick += 1
        if simTick % 5 == 0 {
            simCpuTarget = Double.random(in: 10...85)
        }
        simCpuUsage += (simCpuTarget - simCpuUsage) * 0.2

        // 模拟温度：CPU 负载越高温度越高，风扇转速影响散热
        let avgFanPct = simFans.map { $0.actualSpeed / $0.maxSpeed * 100 }.reduce(0, +) / Double(max(simFans.count, 1))
        let targetTemp = 35.0 + simCpuUsage * 0.6 - avgFanPct * 0.15
        simSensorsTemp += (targetTemp - simSensorsTemp) * 0.1

        for i in simFans.indices {
            if simFans[i].mode == .system {
                // 系统模式：保守策略
                let baseRpm = simFans[i].minSpeed
                let range = simFans[i].maxSpeed - simFans[i].minSpeed
                simFans[i].targetSpeed = baseRpm + simCpuUsage / 100.0 * range * 0.4
            } else if simFans[i].mode == .performance {
                // 性能模式：激进策略
                let maxTemp = simSensorsTemp
                simFans[i].targetSpeed = PerformanceMode.targetRpm(
                    temp: maxTemp, minSpeed: simFans[i].minSpeed, maxSpeed: simFans[i].maxSpeed)
            }
            let diff = simFans[i].targetSpeed - simFans[i].actualSpeed
            if abs(diff) < 20 {
                simFans[i].actualSpeed = simFans[i].targetSpeed
            } else {
                simFans[i].actualSpeed += diff * 0.15
            }
        }

        let maxRPM = simFans.map { $0.actualSpeed }.max() ?? 0
        let maxFan = simFans.max { $0.maxSpeed < $1.maxSpeed }
        let maxSpeed = maxFan?.maxSpeed ?? 6000
        let percent = maxSpeed > 0 ? Double(maxRPM / maxSpeed * 100) : 0
        if let button = statusItem?.button {
            button.image = createGaugeIcon(percent: percent, color: AppTheme.fanColor(percent))
            button.image?.isTemplate = false
        }
        refreshData()
    }

    private func simGetTemperatures() -> [SensorData] {
        guard !simFans.isEmpty else {
            return [SensorData(key: "TC0C", name: L("sensor.cpu_core"), value: 40.0)]
        }
        let avgFanPercent = simFans.map { $0.actualSpeed / $0.maxSpeed * 100 }.reduce(0, +) / Double(simFans.count)
        let cpuTemp = 40.0 + avgFanPercent * 0.5 + Double.random(in: -1...1)
        let gpuTemp = 38.0 + avgFanPercent * 0.4 + Double.random(in: -1...1)
        return [
            SensorData(key: "TC0C", name: L("sensor.cpu_core"), value: cpuTemp),
            SensorData(key: "TC0P", name: L("sensor.cpu_proximity"), value: cpuTemp - 5),
            SensorData(key: "TG0D", name: L("sensor.gpu_core"), value: gpuTemp),
            SensorData(key: "TM0P", name: L("sensor.memory_proximity"), value: 35.0 + Double.random(in: -2...2)),
            SensorData(key: "TA0P", name: L("sensor.ambient"), value: 28.0 + Double.random(in: -1...1)),
        ]
    }

    func simSetFanSpeed(fanId: Int, rpm: Double) -> Bool {
        for i in simFans.indices {
            if simFans[i].id == fanId {
                simFans[i].mode = .manual
                simFans[i].targetSpeed = min(max(rpm, 0), simFans[i].maxSpeed)
                return true
            }
        }
        return false
    }

    func simSetFanMode(fanId: Int, mode: FanMode) -> Bool {
        for i in simFans.indices {
            if simFans[i].id == fanId {
                simFans[i].mode = mode
                if mode == .system {
                    let baseRpm = simFans[i].minSpeed
                    let range = simFans[i].maxSpeed - simFans[i].minSpeed
                    simFans[i].targetSpeed = baseRpm + simCpuUsage / 100.0 * range * 0.4
                } else if mode == .performance {
                    simFans[i].targetSpeed = PerformanceMode.targetRpm(
                        temp: simSensorsTemp, minSpeed: simFans[i].minSpeed, maxSpeed: simFans[i].maxSpeed)
                }
                return true
            }
        }
        return false
    }
    #endif
}

// MARK: - 性能模式策略

enum PerformanceMode {
    /// 根据温度计算目标 RPM（激进策略，比系统更积极散热）
    static func targetRpm(temp: Double, minSpeed: Double, maxSpeed: Double) -> Double {
        let pct = targetPercent(temp: temp)
        return minSpeed + (maxSpeed - minSpeed) * pct / 100.0
    }

    /// 温度 → 风扇百分比阶梯（比系统保守策略更激进）
    static func targetPercent(temp: Double) -> Double {
        switch temp {
        case ..<40:  return 25  // 低温：低速运转保持气流
        case ..<50:  return 35
        case ..<60:  return 50
        case ..<70:  return 65
        case ..<80:  return 80
        case ..<90:  return 95
        default:     return 100 // 90°C+：全力散热
        }
    }
}

// MARK: - 开机自启动管理

enum LaunchAtLoginManager {
    /// 当前是否已启用开机自启动
    static var isEnabled: Bool {
        if #available(macOS 13.0, *) {
            return SMAppService.mainApp.status == .enabled
        } else {
            // macOS 12 回退方案：检查 Login Items 列表
            return legacyIsEnabled()
        }
    }

    /// 设置开机自启动
    @discardableResult
    static func setEnabled(_ enabled: Bool) -> Bool {
        if #available(macOS 13.0, *) {
            do {
                if enabled {
                    try SMAppService.mainApp.register()
                } else {
                    try SMAppService.mainApp.unregister()
                }
                return true
            } catch {
                print("LaunchAtLogin: \(enabled ? "register" : "unregister") failed: \(error)")
                return false
            }
        } else {
            return legacySetEnabled(enabled)
        }
    }

    // MARK: - Legacy (macOS 12)

    private static func legacyIsEnabled() -> Bool {
        // macOS 12 使用 Login Items API 检查
        let task = Process()
        task.launchPath = "/usr/bin/osascript"
        task.arguments = ["-e", "tell application \"System Events\" to get the name of every login item"]
        let pipe = Pipe()
        task.standardOutput = pipe
        do {
            try task.run()
            task.waitUntilExit()
            let data = pipe.fileHandleForReading.readDataToEndOfFile()
            let names = String(data: data, encoding: .utf8) ?? ""
            let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? ""
            return names.contains(appName)
        } catch {
            return false
        }
    }

    @discardableResult
    private static func legacySetEnabled(_ enabled: Bool) -> Bool {
        let appName = Bundle.main.object(forInfoDictionaryKey: "CFBundleName") as? String ?? "FanControl"
        let script = enabled
            ? "tell application \"System Events\" to make login item at end with properties {path:\"\(Bundle.main.bundlePath)\", hidden:false}"
            : "tell application \"System Events\" to delete login item \"\(appName)\""
        let task = Process()
        task.launchPath = "/usr/bin/osascript"
        task.arguments = ["-e", script]
        do {
            try task.run()
            task.waitUntilExit()
            return task.terminationStatus == 0
        } catch {
            return false
        }
    }
}
