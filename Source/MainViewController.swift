import Cocoa

// MARK: - 主窗口视图控制器（Rust 版 mod.rs 布局的一比一复刻）

/// 结构（自上而下）：header → 18 → stat 条 → 14 → 风扇卡 → 14 → 温度卡 → 20 → footer。
/// 整页 20pt 内边距，卡片 16pt 内边距、圆角 14、浅色投影 / 深色 hairline。
class MainViewController: NSViewController, FanColumnDelegate {

    // MARK: 回调（由 AppDelegate 注入）

    var onSetFanSpeed: ((Int, Double, @escaping (Bool) -> Void) -> Void)?
    var onSetFanMode: ((Int, FanMode, @escaping (Bool) -> Void) -> Void)?
    var onToggleLaunchAtLogin: ((Bool) -> Void)?

    var cpuName: String = ""
    var modelName: String = ""

    var isLaunchAtLoginEnabled: Bool = false {
        didSet { if isViewLoaded { updateFooterStrings() } }
    }

    // MARK: 布局常量（与 Rust 一致）

    private let pageMargin: CGFloat = 20
    private let cardMargin: CGFloat = 16

    // MARK: Header

    private let heroContainer = NSView(frame: .zero)
    private let logo = HeroLogoView(frame: .zero)
    private let titleLabel = NSTextField(labelWithString: "")
    private let subtitleLabel = NSTextField(labelWithString: "")
    private let themePill = PillButton()
    private let langPill = PillButton()

    // MARK: Stat 条

    private let statCard = NSView(frame: .zero)
    private let cpuCell = StatCellView()
    private let memCell = StatCellView()
    private let tempCell = StatCellView()

    // MARK: 风扇卡

    private let fansCard = NSView(frame: .zero)
    private let fansTitle = NSTextField(labelWithString: "")
    private let fansRow = NSStackView(frame: .zero)
    private let fansEmptyLabel = NSTextField(labelWithString: "")
    private var fanColumns: [Int: FanColumnView] = [:]
    private var fanColumnOrder: [Int] = []
    private var fansLayoutKey: String = ""

    // MARK: 温度卡

    private let sensorsCard = NSView(frame: .zero)
    private let sensorsTitle = NSTextField(labelWithString: "")
    private let sensorsGrid = NSStackView(frame: .zero)
    private var sensorCells: [String: SensorCellView] = [:]
    private var sensorsLayoutKey: String = ""

    // MARK: Footer

    private let footerContainer = NSView(frame: .zero)
    private let statusDot = StatusDotView(frame: .zero)
    private let statusLabel = NSTextField(labelWithString: "")
    private let hintLabel = NSTextField(labelWithString: "")
    private let launchPill = PillButton()
    private let simBadge = NSTextField(labelWithString: "")

    // MARK: 滚动容器

    private var scrollView: NSScrollView!
    private var contentContainer: NSView!
    private var contentWidthConstraint: NSLayoutConstraint!

    private var isSimulate: Bool {
        #if SIMULATE
        return true
        #else
        return false
        #endif
    }

    private var currentData = SystemData()

    // MARK: - 机器名

    private func machineLine() -> String {
        var parts: [String] = []
        if !modelName.isEmpty { parts.append(modelName) }
        if !cpuName.isEmpty { parts.append(cpuName) }
        return parts.joined(separator: "  ·  ")
    }

    // MARK: - Load

    override func loadView() {
        let bg = NSView(frame: NSRect(x: 0, y: 0, width: 620, height: 880))
        bg.wantsLayer = true
        bg.layer?.backgroundColor = AppTheme.pal.bg.cgColor
        self.view = bg
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        subscribeNotifications()
        setupScrollView()
        buildAll()
        applyThemeAndLang()
    }

    override func viewWillAppear() {
        super.viewWillAppear()
        // 窗口显示时 NSApp.appearance 已确定，重新应用一次色板。
        applyThemeAndLang()
    }

    deinit {
        NotificationCenter.default.removeObserver(self)
    }

    private func subscribeNotifications() {
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: .palDidChange, object: nil)
        NotificationCenter.default.addObserver(self, selector: #selector(prefsChanged), name: .langDidChange, object: nil)
    }

    @objc private func prefsChanged() {
        applyThemeAndLang()
        view.setNeedsDisplay(view.bounds)
        if let c = contentContainer { c.needsLayout = true }
    }

    // MARK: - 滚动视图

    private func setupScrollView() {
        // 根视图用 autoresizing（不参与 Auto Layout），避免 contentViewController
        // 按视图 fitting size 收缩窗口；滚动内容内部仍用 Auto Layout。
        scrollView = NSScrollView(frame: view.bounds)
        scrollView.autoresizingMask = [.width, .height]
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        view.addSubview(scrollView)

        contentContainer = FlippedView(frame: .zero)
        contentContainer.translatesAutoresizingMaskIntoConstraints = false
        scrollView.documentView = contentContainer
        let clip = scrollView.contentView
        // 关键：内容宽度用「显式常量」而非绑定到 clip/scrollView/根视图，
        // 避免形成自引用宽度链导致 Auto Layout 取最小解（窗口被收缩到 ~72 宽）。
        // 实际宽度在 viewDidLayout 里按窗口内容宽度更新。
        contentWidthConstraint = contentContainer.widthAnchor.constraint(equalToConstant: max(clip.bounds.width, 1))
        NSLayoutConstraint.activate([
            contentWidthConstraint,
            contentContainer.topAnchor.constraint(equalTo: clip.topAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: clip.leadingAnchor),
        ])
    }

    // MARK: - 整页装配

    private func buildAll() {
        buildHero()
        buildStatStrip()
        buildFans()
        buildSensors()
        buildFooter()

        for v in [heroContainer, statCard, fansCard, sensorsCard, footerContainer] {
            contentContainer.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
            v.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pageMargin).isActive = true
            v.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pageMargin).isActive = true
        }

        statCard.heightAnchor.constraint(equalToConstant: 80).isActive = true
        heroContainer.heightAnchor.constraint(equalToConstant: 24).isActive = true
        footerContainer.heightAnchor.constraint(equalToConstant: 24).isActive = true

        NSLayoutConstraint.activate([
            heroContainer.topAnchor.constraint(equalTo: contentContainer.topAnchor, constant: pageMargin),
            statCard.topAnchor.constraint(equalTo: heroContainer.bottomAnchor, constant: 18),
            fansCard.topAnchor.constraint(equalTo: statCard.bottomAnchor, constant: 14),
            sensorsCard.topAnchor.constraint(equalTo: fansCard.bottomAnchor, constant: 14),
            footerContainer.topAnchor.constraint(equalTo: sensorsCard.bottomAnchor, constant: 20),
            footerContainer.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor, constant: -pageMargin),
        ])
    }

    override func viewDidLayout() {
        super.viewDidLayout()
        // 让滚动内容宽度跟随窗口内容宽度（显式常量，断开自引用宽度链）。
        let clipW = scrollView.contentView.bounds.width
        if clipW > 0 && contentWidthConstraint.constant != clipW {
            contentWidthConstraint.constant = clipW
        }
        // 列宽/网格随窗口宽度变化时需要重排。
        if !currentData.fans.isEmpty { layoutFanColumns(currentData.fans) }
        if !currentData.sensors.isEmpty { layoutSensors(currentData.sensors) }
    }

    // MARK: - Header

    private func buildHero() {
        logo.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            logo.widthAnchor.constraint(equalToConstant: 22),
            logo.heightAnchor.constraint(equalToConstant: 22),
        ])

        styleLabel(titleLabel, size: 14.5, weight: .regular, color: AppTheme.pal.text)
        styleLabel(subtitleLabel, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)

        let titleCol = NSStackView(views: [titleLabel, subtitleLabel])
        titleCol.orientation = .vertical
        titleCol.spacing = 1
        titleCol.alignment = .leading

        let leftRow = NSStackView(views: [logo, titleCol])
        leftRow.orientation = .horizontal
        leftRow.spacing = 8
        leftRow.alignment = .centerY

        themePill.onTap = { [weak self] in self?.themePillTapped() }
        langPill.onTap = { [weak self] in self?.langPillTapped() }
        // right_to_left：先加 theme 落在最右，再加 lang 在其左侧。
        let rightRow = NSStackView(views: [langPill, themePill])
        rightRow.orientation = .horizontal
        rightRow.spacing = 8
        rightRow.alignment = .centerY

        let spacer = NSView(frame: .zero)
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        for v in [leftRow, spacer, rightRow] {
            heroContainer.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
            v.centerYAnchor.constraint(equalTo: heroContainer.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            leftRow.leadingAnchor.constraint(equalTo: heroContainer.leadingAnchor),
            spacer.leadingAnchor.constraint(equalTo: leftRow.trailingAnchor),
            spacer.trailingAnchor.constraint(equalTo: rightRow.leadingAnchor),
            rightRow.trailingAnchor.constraint(equalTo: heroContainer.trailingAnchor),
        ])
    }

    @objc private func themePillTapped() {
        ThemePref.current().next.save()
        applyThemeAndLang()
        NotificationCenter.default.post(name: .palDidChange, object: nil)
    }

    @objc private func langPillTapped() {
        Lang.save(Lang.current().other)
        applyThemeAndLang()
        NotificationCenter.default.post(name: .langDidChange, object: nil)
    }

    // MARK: - Stat 条

    private func buildStatStrip() {
        cardify(statCard)

        let v1 = VLineView()
        let v2 = VLineView()

        let row = NSView(frame: .zero)
        row.translatesAutoresizingMaskIntoConstraints = false

        for v in [cpuCell, memCell, tempCell, v1, v2] {
            row.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
        }
        statCard.addSubview(row)

        NSLayoutConstraint.activate([
            row.topAnchor.constraint(equalTo: statCard.topAnchor, constant: cardMargin),
            row.leadingAnchor.constraint(equalTo: statCard.leadingAnchor, constant: cardMargin),
            row.trailingAnchor.constraint(equalTo: statCard.trailingAnchor, constant: -cardMargin),
            row.bottomAnchor.constraint(equalTo: statCard.bottomAnchor, constant: -cardMargin),

            // 三 cell 等宽
            cpuCell.widthAnchor.constraint(equalTo: memCell.widthAnchor),
            memCell.widthAnchor.constraint(equalTo: tempCell.widthAnchor),
            cpuCell.heightAnchor.constraint(equalToConstant: 48),
            memCell.heightAnchor.constraint(equalToConstant: 48),
            tempCell.heightAnchor.constraint(equalToConstant: 48),
            cpuCell.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            memCell.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            tempCell.centerYAnchor.constraint(equalTo: row.centerYAnchor),

            // sep = 18
            cpuCell.leadingAnchor.constraint(equalTo: row.leadingAnchor),
            v1.leadingAnchor.constraint(equalTo: cpuCell.trailingAnchor, constant: 18),
            memCell.leadingAnchor.constraint(equalTo: v1.trailingAnchor, constant: 18),
            v2.leadingAnchor.constraint(equalTo: memCell.trailingAnchor, constant: 18),
            tempCell.leadingAnchor.constraint(equalTo: v2.trailingAnchor, constant: 18),
            tempCell.trailingAnchor.constraint(equalTo: row.trailingAnchor),

            v1.widthAnchor.constraint(equalToConstant: 1),
            v2.widthAnchor.constraint(equalToConstant: 1),
            v1.heightAnchor.constraint(equalToConstant: 38),
            v2.heightAnchor.constraint(equalToConstant: 38),
            v1.centerYAnchor.constraint(equalTo: row.centerYAnchor),
            v2.centerYAnchor.constraint(equalTo: row.centerYAnchor),
        ])
    }

    // MARK: - 风扇卡

    private func buildFans() {
        cardify(fansCard)
        styleLabel(fansTitle, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)
        fansTitle.lineBreakMode = .byTruncatingTail

        fansRow.orientation = .horizontal
        fansRow.spacing = 24
        fansRow.alignment = .top
        fansRow.translatesAutoresizingMaskIntoConstraints = false

        styleLabel(fansEmptyLabel, size: 12.5, weight: .regular, color: AppTheme.pal.textSecondary)
        fansEmptyLabel.alignment = .center
        fansEmptyLabel.isHidden = true

        fansCard.addSubview(fansTitle)
        fansCard.addSubview(fansRow)
        fansCard.addSubview(fansEmptyLabel)

        NSLayoutConstraint.activate([
            fansTitle.topAnchor.constraint(equalTo: fansCard.topAnchor, constant: cardMargin),
            fansTitle.leadingAnchor.constraint(equalTo: fansCard.leadingAnchor, constant: cardMargin),
            fansTitle.trailingAnchor.constraint(equalTo: fansCard.trailingAnchor, constant: -cardMargin),

            fansRow.topAnchor.constraint(equalTo: fansTitle.bottomAnchor, constant: 12),
            fansRow.centerXAnchor.constraint(equalTo: fansCard.centerXAnchor),
            fansRow.bottomAnchor.constraint(equalTo: fansCard.bottomAnchor, constant: -cardMargin),

            fansEmptyLabel.topAnchor.constraint(equalTo: fansTitle.bottomAnchor, constant: 12),
            fansEmptyLabel.leadingAnchor.constraint(equalTo: fansCard.leadingAnchor, constant: cardMargin),
            fansEmptyLabel.trailingAnchor.constraint(equalTo: fansCard.trailingAnchor, constant: -cardMargin),
            fansEmptyLabel.heightAnchor.constraint(equalToConstant: 120),
        ])
    }

    /// 依据卡片内宽与风扇数量计算列宽；列宽或风扇集合变化时重建列。
    private func layoutFanColumns(_ fans: [FanData]) {
        let cardInner = max(fansCard.bounds.width - 2 * cardMargin, 0)
        let n = fans.count
        guard n > 0, cardInner > 0 else { return }
        let gap: CGFloat = 24
        let maxCol: CGFloat = 260
        let colW = min((cardInner - gap * CGFloat(n - 1)) / CGFloat(n), maxCol)
        let key = "\(Int(colW.rounded()))-\(n)-\(fans.map { String($0.id) }.joined(separator: ","))"
        if key != fansLayoutKey {
            fansLayoutKey = key
            rebuildFanColumns(fans, columnWidth: colW)
        } else {
            for fan in fans { fanColumns[fan.id]?.updateFan(fan) }
        }
    }

    private func rebuildFanColumns(_ fans: [FanData], columnWidth: CGFloat) {
        for v in fansRow.arrangedSubviews { fansRow.removeArrangedSubview(v); v.removeFromSuperview() }
        fanColumns.removeAll(); fanColumnOrder.removeAll()
        for fan in fans {
            let col = FanColumnView(fan: fan, columnWidth: columnWidth)
            col.delegate = self
            fansRow.addArrangedSubview(col)
            fanColumns[fan.id] = col
            fanColumnOrder.append(fan.id)
        }
        fansRow.needsLayout = true
    }

    // MARK: - 温度卡

    private func buildSensors() {
        cardify(sensorsCard)
        styleLabel(sensorsTitle, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)

        sensorsGrid.orientation = .vertical
        sensorsGrid.spacing = 12
        sensorsGrid.alignment = .leading
        sensorsGrid.translatesAutoresizingMaskIntoConstraints = false

        sensorsCard.addSubview(sensorsTitle)
        sensorsCard.addSubview(sensorsGrid)

        NSLayoutConstraint.activate([
            sensorsTitle.topAnchor.constraint(equalTo: sensorsCard.topAnchor, constant: cardMargin),
            sensorsTitle.leadingAnchor.constraint(equalTo: sensorsCard.leadingAnchor, constant: cardMargin),
            sensorsTitle.trailingAnchor.constraint(equalTo: sensorsCard.trailingAnchor, constant: -cardMargin),

            sensorsGrid.topAnchor.constraint(equalTo: sensorsTitle.bottomAnchor, constant: 12),
            sensorsGrid.leadingAnchor.constraint(equalTo: sensorsCard.leadingAnchor, constant: cardMargin),
            sensorsGrid.trailingAnchor.constraint(equalTo: sensorsCard.trailingAnchor, constant: -cardMargin),
            sensorsGrid.bottomAnchor.constraint(equalTo: sensorsCard.bottomAnchor, constant: -cardMargin),
        ])
    }

    /// 4 列网格：value 在上、label 在下，列间 1pt 竖线。
    private func layoutSensors(_ sensors: [SensorData]) {
        let cardInner = max(sensorsCard.bounds.width - 2 * cardMargin, 0)
        let key = "\(Int(cardInner.rounded()))-\(sensors.map { $0.key }.joined(separator: ","))"
        if key == sensorsLayoutKey {
            for s in sensors { sensorCells[s.key]?.update(name: s.name, value: s.value) }
            return
        }
        sensorsLayoutKey = key
        rebuildSensors(sensors, cardInner: cardInner)
    }

    private func rebuildSensors(_ sensors: [SensorData], cardInner: CGFloat) {
        for v in sensorsGrid.arrangedSubviews { sensorsGrid.removeArrangedSubview(v); v.removeFromSuperview() }
        sensorCells.removeAll()

        let cols = 4
        let gap: CGFloat = 16
        let rowH: CGFloat = 36
        let cellW = max((cardInner - CGFloat(cols - 1) * (1 + 2 * gap)) / CGFloat(cols), 0)

        var idx = 0
        while idx < sensors.count {
            let rowStack = NSStackView(frame: .zero)
            rowStack.orientation = .horizontal
            rowStack.spacing = gap
            rowStack.alignment = .centerY
            rowStack.translatesAutoresizingMaskIntoConstraints = false

            for c in 0..<cols {
                if idx < sensors.count {
                    let s = sensors[idx]
                    let cell = SensorCellView()
                    cell.update(name: s.name, value: s.value)
                    cell.widthAnchor.constraint(equalToConstant: cellW).isActive = true
                    cell.heightAnchor.constraint(equalToConstant: rowH).isActive = true
                    sensorCells[s.key] = cell
                    rowStack.addArrangedSubview(cell)
                } else {
                    let blank = NSView(frame: .zero)
                    blank.widthAnchor.constraint(equalToConstant: cellW).isActive = true
                    blank.heightAnchor.constraint(equalToConstant: rowH).isActive = true
                    rowStack.addArrangedSubview(blank)
                }
                idx += 1
                if c < cols - 1 {
                    let line = VLineView()
                    line.widthAnchor.constraint(equalToConstant: 1).isActive = true
                    line.heightAnchor.constraint(equalToConstant: 28).isActive = true
                    rowStack.addArrangedSubview(line)
                }
            }
            sensorsGrid.addArrangedSubview(rowStack)
        }
        sensorsGrid.needsLayout = true
    }

    // MARK: - Footer

    private func buildFooter() {
        statusDot.translatesAutoresizingMaskIntoConstraints = false
        statusDot.widthAnchor.constraint(equalToConstant: 10).isActive = true
        statusDot.heightAnchor.constraint(equalToConstant: 10).isActive = true

        styleLabel(statusLabel, size: 10, weight: .regular, color: AppTheme.pal.textSecondary)
        styleLabel(hintLabel, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)
        styleLabel(simBadge, size: 10, weight: .regular, color: AppTheme.pal.accent)

        launchPill.onTap = { [weak self] in
            guard let self = self else { return }
            self.onToggleLaunchAtLogin?(!self.isLaunchAtLoginEnabled)
        }

        let leftRow = NSStackView(views: [statusDot, statusLabel, hintLabel])
        leftRow.orientation = .horizontal
        leftRow.spacing = 8
        leftRow.alignment = .centerY

        let spacer = NSView(frame: .zero)
        spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)

        let rightRow = NSStackView(views: isSimulate ? [simBadge] : [launchPill])
        rightRow.orientation = .horizontal
        rightRow.spacing = 8
        rightRow.alignment = .centerY

        for v in [leftRow, spacer, rightRow] {
            footerContainer.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
            v.centerYAnchor.constraint(equalTo: footerContainer.centerYAnchor).isActive = true
        }
        NSLayoutConstraint.activate([
            leftRow.leadingAnchor.constraint(equalTo: footerContainer.leadingAnchor),
            spacer.leadingAnchor.constraint(equalTo: leftRow.trailingAnchor),
            spacer.trailingAnchor.constraint(equalTo: rightRow.leadingAnchor),
            rightRow.trailingAnchor.constraint(equalTo: footerContainer.trailingAnchor),
        ])
    }

    // MARK: - 主题 / 语言

    /// 外部（AppDelegate 设置 NSApp.appearance 后）刷新配色。
    func refreshAppearance() { applyThemeAndLang() }

    private func applyThemeAndLang() {
        view.layer?.backgroundColor = AppTheme.pal.bg.cgColor
        NSApp.appearance = AppTheme.pal.appearance

        titleLabel.stringValue = L("hero.title")
        subtitleLabel.stringValue = machineLine()
        subtitleLabel.isHidden = machineLine().isEmpty
        themePill.setTitle(ThemePref.current().label)
        langPill.setTitle(Lang.current().other.label)
        fansTitle.stringValue = L("fan.section_title").uppercased()
        sensorsTitle.stringValue = L("sensor.section_title").uppercased()

        styleLabel(titleLabel, size: 14.5, weight: .regular, color: AppTheme.pal.text)
        styleLabel(subtitleLabel, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)
        styleLabel(fansTitle, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)
        styleLabel(sensorsTitle, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)
        styleLabel(statusLabel, size: 10, weight: .regular, color: AppTheme.pal.textSecondary)
        styleLabel(hintLabel, size: 10, weight: .regular, color: AppTheme.pal.textTertiary)
        styleLabel(simBadge, size: 10, weight: .regular, color: AppTheme.pal.accent)
        styleLabel(fansEmptyLabel, size: 12.5, weight: .regular, color: AppTheme.pal.textSecondary)

        themePill.refreshAppearance()
        langPill.refreshAppearance()
        launchPill.refreshAppearance()
        statusDot.needsDisplay = true
        logo.needsDisplay = true
        for cell in [cpuCell, memCell, tempCell] { cell.refreshAppearance() }
        for (_, c) in sensorCells { c.refreshAppearance() }
        for (_, c) in fanColumns { c.applyAppearance() }

        // 重新套用卡片外观
        for card in [statCard, fansCard, sensorsCard] { cardify(card) }

        // 语言切换后需要重排（文案宽度变化）
        fansLayoutKey = ""; sensorsLayoutKey = ""
        updateFooterStrings()
        if !currentData.fans.isEmpty { layoutFanColumns(currentData.fans) }
        if !currentData.sensors.isEmpty { layoutSensors(currentData.sensors) }
    }

    // MARK: - 数据更新

    func updateData(_ data: SystemData) {
        currentData = data

        // Stat 条
        cpuCell.set(label: L("stat_cpu"), value: "\(Int(data.cpuUsage.rounded()))%", color: AppTheme.fanColor(data.cpuUsage))
        memCell.set(label: L("stat_memory"), value: "\(Int(data.memUsage.rounded()))%", color: AppTheme.fanColor(data.memUsage))
        if data.maxTemp > 0 {
            tempCell.set(label: L("stat_max_temp"), value: "\(Int(data.maxTemp.rounded()))°", color: AppTheme.tempColor(data.maxTemp))
        } else {
            // Rust：temp=0 时文案 "—"，颜色取 thermal_color 的钳制端点（绿）。
            tempCell.set(label: L("stat_max_temp"), value: "—", color: AppTheme.tempColor(0))
        }

        // 风扇
        if data.fans.isEmpty {
            fansRow.isHidden = true
            fansEmptyLabel.isHidden = false
            fansEmptyLabel.stringValue = data.connected ? L("fan.not_detected") : L("fan.connecting")
            fansLayoutKey = ""
        } else {
            fansRow.isHidden = false
            fansEmptyLabel.isHidden = true
            layoutFanColumns(data.fans)
        }

        // 温度
        if data.sensors.isEmpty {
            sensorsGrid.isHidden = true
            sensorsLayoutKey = ""
        } else {
            sensorsGrid.isHidden = false
            layoutSensors(data.sensors)
        }

        updateFooterStrings()
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        isLaunchAtLoginEnabled = enabled
    }

    private func updateFooterStrings() {
        statusLabel.stringValue = currentData.connected ? L("footer.connected") : L("footer.disconnected")
        hintLabel.stringValue = "· " + L("footer.refresh")
        statusDot.color = currentData.connected ? AppTheme.pal.good : AppTheme.pal.danger
        simBadge.stringValue = L("footer.sim")
        launchPill.setTitle(L("launch_at_login") + " " + (isLaunchAtLoginEnabled ? "·" : "○"))
    }

    // MARK: - FanColumnDelegate

    func fanColumnSetMode(_ column: FanColumnView, fanId: Int, mode: FanMode, completion: @escaping (Bool) -> Void) {
        onSetFanMode?(fanId, mode, completion)
    }

    func fanColumnSetSpeed(_ column: FanColumnView, fanId: Int, rpm: Double, completion: @escaping (Bool) -> Void) {
        onSetFanSpeed?(fanId, rpm, completion)
    }

    // MARK: - 辅助

    private func styleLabel(_ label: NSTextField, size: CGFloat, weight: NSFont.Weight, color: NSColor) {
        label.translatesAutoresizingMaskIntoConstraints = false
        label.font = .systemFont(ofSize: size, weight: weight)
        label.textColor = color
        label.backgroundColor = .clear
        label.isBezeled = false
        label.isEditable = false
        label.isSelectable = false
        label.lineBreakMode = .byTruncatingTail
    }

    /// 单张卡片的统一外观（Rust `theme::card`）。
    private func cardify(_ card: NSView) {
        card.wantsLayer = true
        card.layer?.backgroundColor = AppTheme.pal.surface.cgColor
        card.layer?.cornerRadius = 14
        card.layer?.masksToBounds = false
        if AppTheme.pal.dark {
            card.layer?.borderWidth = 1
            card.layer?.borderColor = AppTheme.pal.hairline.cgColor
            card.layer?.shadowOpacity = 0
        } else {
            card.layer?.borderWidth = 0
            card.layer?.shadowColor = NSColor.black.withAlphaComponent(0.12).cgColor
            card.layer?.shadowOpacity = 1
            card.layer?.shadowOffset = CGSize(width: 0, height: 2)
            card.layer?.shadowRadius = 6
        }
    }
}

// MARK: - 组件

/// Hero 左上的圆环 + 三扇叶图标（22×22，Rust header 中的 mark）。
private class HeroLogoView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }
    override var mouseDownCanMoveWindow: Bool { false }

    override func draw(_ dirtyRect: NSRect) {
        let c = NSPoint(x: bounds.midX, y: bounds.midY)
        let accent = AppTheme.pal.accent

        let outer = NSBezierPath()
        outer.appendArc(withCenter: c, radius: 8.5, startAngle: 0, endAngle: 360)
        outer.lineWidth = 1.8
        accent.setStroke()
        outer.stroke()

        for k in 0..<3 {
            let a = (-90.0 + Double(k) * 120.0) * .pi / 180
            let p = NSBezierPath()
            p.move(to: c)
            p.line(to: NSPoint(x: c.x + CGFloat(cos(a)) * 7.5, y: c.y + CGFloat(sin(a)) * 7.5))
            p.lineWidth = 1.8
            p.lineCapStyle = .round
            accent.setStroke()
            p.stroke()
        }
    }
}

/// 小 pill 按钮（surface 填充、圆角 7、1pt hairline、最小高 24、文字 11.5 secondary）。
private class PillButton: NSButton {
    var onTap: (() -> Void)?
    private let hPad: CGFloat = 10
    private let vPad: CGFloat = 4

    init() {
        super.init(frame: .zero)
        isBordered = false
        bezelStyle = .regularSquare
        setButtonType(.momentaryChange)
        wantsLayer = true
        layer?.cornerRadius = 7
        target = self
        action = #selector(handleTap)
        translatesAutoresizingMaskIntoConstraints = false
        heightAnchor.constraint(greaterThanOrEqualToConstant: 24).isActive = true
    }
    required init?(coder: NSCoder) { fatalError() }

    @objc private func handleTap() { onTap?() }

    func setTitle(_ s: String) {
        self.title = s
        refreshAppearance()
    }

    override var intrinsicContentSize: NSSize {
        let size = (title as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: 11.5, weight: .regular)])
        return NSSize(width: size.width + 2 * hPad, height: size.height + 2 * vPad)
    }

    func refreshAppearance() {
        let pal = AppTheme.pal
        let attrs: [NSAttributedString.Key: Any] = [
            .font: NSFont.systemFont(ofSize: 11.5, weight: .regular),
            .foregroundColor: pal.textSecondary,
        ]
        attributedTitle = NSAttributedString(string: title, attributes: attrs)
        layer?.backgroundColor = pal.surface.cgColor
        layer?.borderWidth = 1
        layer?.borderColor = pal.hairline.cgColor
        invalidateIntrinsicContentSize()
        needsDisplay = true
    }
}

/// 1pt 竖分割线。
private class VLineView: NSView {
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        AppTheme.pal.hairline.setFill()
        NSBezierPath(rect: NSRect(x: bounds.midX - 0.5, y: bounds.minY, width: 1, height: bounds.height)).fill()
    }
}

/// 状态圆点：外圈 r5 半透明光晕 + 内圈 r2.8 实色（Rust `widgets::dot`）。
private class StatusDotView: NSView {
    var color: NSColor = .systemGreen { didSet { needsDisplay = true } }
    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = .clear
    }
    required init?(coder: NSCoder) { fatalError() }
    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let c = CGPoint(x: bounds.midX, y: bounds.midY)
        ctx.setFillColor(color.withAlphaComponent(0.18).cgColor)
        ctx.addArc(center: c, radius: 5, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        ctx.fillPath()
        ctx.setFillColor(color.cgColor)
        ctx.addArc(center: c, radius: 2.8, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        ctx.fillPath()
    }
}

/// stat 条单元格：micro label 在上、大号 readout 在下，左对齐，高 48。
private class StatCellView: NSView {
    private let label = NSTextField(labelWithString: "")
    private let value = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false

        label.font = .systemFont(ofSize: 10, weight: .regular)
        label.textColor = AppTheme.pal.textTertiary
        label.alignment = .left
        label.isBezeled = false; label.isEditable = false; label.isSelectable = false; label.drawsBackground = false

        value.font = .systemFont(ofSize: 25, weight: .regular)
        value.alignment = .left
        value.isBezeled = false; value.isEditable = false; value.isSelectable = false; value.drawsBackground = false

        let stack = NSStackView(views: [label, value])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 3
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)

        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func set(label: String, value: String, color: NSColor) {
        self.label.stringValue = label
        self.value.stringValue = value
        self.value.textColor = color
    }

    func refreshAppearance() {
        label.textColor = AppTheme.pal.textTertiary
    }
}

/// 温度网格单元格：value 在上（thermal 色）、label 在下，左对齐。
private class SensorCellView: NSView {
    private let nameLabel = NSTextField(labelWithString: "")
    private let valueLabel = NSTextField(labelWithString: "")

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        translatesAutoresizingMaskIntoConstraints = false
        nameLabel.font = .systemFont(ofSize: 10, weight: .regular)
        nameLabel.textColor = AppTheme.pal.textSecondary
        nameLabel.lineBreakMode = .byTruncatingTail
        for l in [nameLabel, valueLabel] {
            l.isBezeled = false; l.isEditable = false; l.isSelectable = false; l.drawsBackground = false
            l.alignment = .left
        }
        valueLabel.font = .systemFont(ofSize: 17, weight: .regular)

        let stack = NSStackView(views: [valueLabel, nameLabel])
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 1
        stack.translatesAutoresizingMaskIntoConstraints = false
        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(lessThanOrEqualTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(lessThanOrEqualTo: bottomAnchor),
        ])
    }
    required init?(coder: NSCoder) { fatalError() }

    func update(name: String, value: Double) {
        valueLabel.stringValue = String(format: "%.0f°", value)
        valueLabel.textColor = AppTheme.tempColor(value)
        nameLabel.stringValue = name
    }

    func refreshAppearance() {
        nameLabel.textColor = AppTheme.pal.textSecondary
    }
}

// MARK: - FlippedView

/// y 向下增加，让 AutoLayout topAnchor 直观对应视觉顶部（与 egui 一致）。
private final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
