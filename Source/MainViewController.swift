import Cocoa

// MARK: - 主窗口视图控制器

class MainViewController: NSViewController, FanCardDelegate {
    var onSetFanSpeed: ((Int, Double, @escaping (Bool) -> Void) -> Void)?
    var onSetFanMode: ((Int, FanMode, @escaping (Bool) -> Void) -> Void)?
    var onToggleLaunchAtLogin: ((Bool) -> Void)?
    var cpuName: String = ""
    var modelName: String = ""
    var isLaunchAtLoginEnabled: Bool = false

    private var scrollView: NSScrollView!
    private var contentContainer: NSView!
    private var loadingView: NSView!
    private var isLoading = true

    // Hero
    private var pulseDot: NSView!
    private let heroEyebrow = NSTextField(labelWithString: "FAN CONTROL")
    private let heroTitle = NSTextField(labelWithString: L("hero.title"))
    private let heroMachine = NSTextField(labelWithString: "")
    private let liveLabel = NSTextField(labelWithString: L("hero.live"))
    private let launchLabel = NSTextField(labelWithString: L("hero.launch_label"))
    private var launchSwitch: NSSwitch!

    // Metrics
    private let cpuMetricLabel = NSTextField(labelWithString: L("metric.cpu"))
    private let cpuMetricNum = NSTextField(labelWithString: "0")
    private let cpuMetricUnit = NSTextField(labelWithString: "%")
    private let cpuMetricBar = NSView(frame: .zero)
    private let cpuMetricBarFill = NSView(frame: .zero)

    private let tempMetricLabel = NSTextField(labelWithString: L("metric.max_temp"))
    private let tempMetricNum = NSTextField(labelWithString: "0")
    private let tempMetricUnit = NSTextField(labelWithString: "°C")
    private let tempMetricBar = NSView(frame: .zero)
    private let tempMetricBarFill = NSView(frame: .zero)

    private let memMetricLabel = NSTextField(labelWithString: L("metric.memory"))
    private let memMetricNum = NSTextField(labelWithString: "0")
    private let memMetricUnit = NSTextField(labelWithString: "%")
    private let memMetricBar = NSView(frame: .zero)
    private let memMetricBarFill = NSView(frame: .zero)

    // Fan section
    private let fanSectionLabel = NSTextField(labelWithString: L("fan.section_title"))
    private let fanCountLabel = NSTextField(labelWithString: "")
    private var fanCardsContainer: NSStackView!
    private var fanCards: [Int: FanCardView] = [:]
    private var emptyLabel = NSTextField(labelWithString: "")
    private var errorLabel = NSTextField(labelWithString: "")

    // Sensor section
    private let sensorSectionLabel = NSTextField(labelWithString: L("sensor.section_title"))
    private var sensorListContainer: NSStackView!

    // Footer
    private let footerLabel = NSTextField(labelWithString: "")

    override func loadView() {
        let bgView = NSView(frame: NSRect(x: 0, y: 0, width: 520, height: 720))
        bgView.wantsLayer = true
        bgView.layer?.backgroundColor = AppTheme.bgPrimary.cgColor
        self.view = bgView
    }

    override func viewDidLoad() {
        super.viewDidLoad()
        setupLoadingView()
        setupScrollView()
    }

    // MARK: - Loading

    private func setupLoadingView() {
        loadingView = NSView(frame: view.bounds)
        loadingView.autoresizingMask = [.width, .height]
        loadingView.wantsLayer = true
        loadingView.layer?.backgroundColor = AppTheme.bgPrimary.cgColor

        let spinner = NSProgressIndicator(frame: NSRect(x: 0, y: 0, width: 32, height: 32))
        spinner.style = .spinning
        spinner.startAnimation(nil)
        spinner.translatesAutoresizingMaskIntoConstraints = false
        loadingView.addSubview(spinner)
        NSLayoutConstraint.activate([
            spinner.centerXAnchor.constraint(equalTo: loadingView.centerXAnchor),
            spinner.centerYAnchor.constraint(equalTo: loadingView.centerYAnchor),
        ])
        view.addSubview(loadingView)
    }

    // MARK: - Scroll View + Content

    private func setupScrollView() {
        scrollView = NSScrollView(frame: view.bounds)
        scrollView.translatesAutoresizingMaskIntoConstraints = false
        scrollView.drawsBackground = false
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.automaticallyAdjustsContentInsets = false
        view.addSubview(scrollView)

        NSLayoutConstraint.activate([
            scrollView.topAnchor.constraint(equalTo: view.topAnchor),
            scrollView.leadingAnchor.constraint(equalTo: view.leadingAnchor),
            scrollView.trailingAnchor.constraint(equalTo: view.trailingAnchor),
            scrollView.bottomAnchor.constraint(equalTo: view.bottomAnchor),
        ])

        contentContainer = NSView(frame: .zero)
        contentContainer.wantsLayer = true
        contentContainer.layer?.backgroundColor = .clear
        contentContainer.translatesAutoresizingMaskIntoConstraints = false

        scrollView.documentView = contentContainer

        // Pin content width to clip view width to prevent horizontal scroll
        let clipView = scrollView.contentView
        NSLayoutConstraint.activate([
            contentContainer.widthAnchor.constraint(equalTo: clipView.widthAnchor),
            contentContainer.topAnchor.constraint(equalTo: clipView.topAnchor),
            contentContainer.leadingAnchor.constraint(equalTo: clipView.leadingAnchor),
        ])

        buildContent()
    }

    private func buildContent() {
        let hero = createHero()
        let metrics = createMetricsRow()
        let fanHeader = createSectionHeader(title: L("fan.section_title"), countField: fanCountLabel)

        fanCardsContainer = NSStackView(frame: .zero)
        fanCardsContainer.orientation = .vertical
        fanCardsContainer.spacing = 10
        fanCardsContainer.alignment = .width
        fanCardsContainer.distribution = .fill
        fanCardsContainer.translatesAutoresizingMaskIntoConstraints = false

        let sensorHeader = createSectionHeader(title: L("sensor.section_title"), countField: nil)

        sensorListContainer = NSStackView(frame: .zero)
        sensorListContainer.orientation = .vertical
        sensorListContainer.spacing = 0
        sensorListContainer.alignment = .width
        sensorListContainer.distribution = .fill
        sensorListContainer.translatesAutoresizingMaskIntoConstraints = false
        sensorListContainer.wantsLayer = true
        sensorListContainer.layer?.backgroundColor = AppTheme.bgSecondary.cgColor
        sensorListContainer.layer?.cornerRadius = 14
        sensorListContainer.layer?.borderWidth = 1
        sensorListContainer.layer?.borderColor = AppTheme.hairline.cgColor

        configureLabel(emptyLabel, fontSize: 14, color: AppTheme.textSecondary)
        emptyLabel.alignment = .center
        emptyLabel.isHidden = true

        configureLabel(errorLabel, fontSize: 12, color: AppTheme.textTertiary)
        errorLabel.alignment = .center
        errorLabel.isHidden = true

        configureLabel(footerLabel, fontSize: 11, weight: .medium, color: AppTheme.textQuaternary)
        footerLabel.alignment = .center
        footerLabel.stringValue = cpuName

        let views: [NSView] = [hero, metrics, fanHeader, fanCardsContainer, emptyLabel, errorLabel, sensorHeader, sensorListContainer, footerLabel]
        for v in views {
            contentContainer.addSubview(v)
            v.translatesAutoresizingMaskIntoConstraints = false
        }

        let pad: CGFloat = 28

        NSLayoutConstraint.activate([
            hero.topAnchor.constraint(equalTo: contentContainer.topAnchor, constant: 28),
            hero.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pad),
            hero.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pad),

            metrics.topAnchor.constraint(equalTo: hero.bottomAnchor, constant: 24),
            metrics.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pad),
            metrics.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pad),

            fanHeader.topAnchor.constraint(equalTo: metrics.bottomAnchor, constant: 28),
            fanHeader.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pad),
            fanHeader.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pad),

            fanCardsContainer.topAnchor.constraint(equalTo: fanHeader.bottomAnchor, constant: 12),
            fanCardsContainer.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pad),
            fanCardsContainer.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pad),

            emptyLabel.topAnchor.constraint(equalTo: fanHeader.bottomAnchor, constant: 40),
            emptyLabel.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),
            errorLabel.topAnchor.constraint(equalTo: emptyLabel.bottomAnchor, constant: 8),
            errorLabel.centerXAnchor.constraint(equalTo: contentContainer.centerXAnchor),

            sensorHeader.topAnchor.constraint(equalTo: fanCardsContainer.bottomAnchor, constant: 28),
            sensorHeader.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pad),
            sensorHeader.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pad),

            sensorListContainer.topAnchor.constraint(equalTo: sensorHeader.bottomAnchor, constant: 12),
            sensorListContainer.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pad),
            sensorListContainer.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pad),

            footerLabel.topAnchor.constraint(equalTo: sensorListContainer.bottomAnchor, constant: 24),
            footerLabel.leadingAnchor.constraint(equalTo: contentContainer.leadingAnchor, constant: pad),
            footerLabel.trailingAnchor.constraint(equalTo: contentContainer.trailingAnchor, constant: -pad),
            footerLabel.bottomAnchor.constraint(equalTo: contentContainer.bottomAnchor, constant: -20),
        ])
    }

    // MARK: - Hero

    private func createHero() -> NSView {
        let container = NSView(frame: .zero)

        configureLabel(heroEyebrow, fontSize: 12, weight: .semibold, color: AppTheme.textTertiary)
        heroEyebrow.alignment = .left

        configureLabel(heroTitle, fontSize: 24, weight: .bold, color: AppTheme.textPrimary)
        heroTitle.alignment = .left

        configureLabel(heroMachine, fontSize: 13, weight: .regular, color: AppTheme.textSecondary)
        heroMachine.alignment = .left
        heroMachine.stringValue = !modelName.isEmpty ? modelName : "Mac"

        let leftStack = NSStackView(frame: .zero)
        leftStack.orientation = .vertical
        leftStack.alignment = .leading
        leftStack.spacing = 3
        leftStack.addArrangedSubview(heroEyebrow)
        leftStack.addArrangedSubview(heroTitle)
        leftStack.addArrangedSubview(heroMachine)
        leftStack.translatesAutoresizingMaskIntoConstraints = false

        // Pulse dot
        pulseDot = NSView(frame: NSRect(x: 0, y: 0, width: 8, height: 8))
        pulseDot.wantsLayer = true
        pulseDot.layer?.backgroundColor = AppTheme.accentGreen.cgColor
        pulseDot.layer?.cornerRadius = 4

        configureLabel(liveLabel, fontSize: 12, weight: .medium, color: AppTheme.textTertiary)

        let liveRow = NSStackView(frame: .zero)
        liveRow.orientation = .horizontal
        liveRow.spacing = 6
        liveRow.alignment = .centerY
        liveRow.addArrangedSubview(pulseDot)
        liveRow.addArrangedSubview(liveLabel)
        liveRow.translatesAutoresizingMaskIntoConstraints = false

        // 开机自启动开关
        configureLabel(launchLabel, fontSize: 12, weight: .medium, color: AppTheme.textTertiary)

        launchSwitch = NSSwitch(frame: .zero)
        launchSwitch.controlSize = .small
        launchSwitch.state = isLaunchAtLoginEnabled ? .on : .off
        launchSwitch.target = self
        launchSwitch.action = #selector(launchSwitchToggled)

        let launchRow = NSStackView(frame: .zero)
        launchRow.orientation = .horizontal
        launchRow.spacing = 6
        launchRow.alignment = .centerY
        launchRow.addArrangedSubview(launchLabel)
        launchRow.addArrangedSubview(launchSwitch)
        launchRow.translatesAutoresizingMaskIntoConstraints = false

        let rightStack = NSStackView(frame: .zero)
        rightStack.orientation = .vertical
        rightStack.spacing = 6
        rightStack.alignment = .trailing
        rightStack.addArrangedSubview(liveRow)
        rightStack.addArrangedSubview(launchRow)
        rightStack.translatesAutoresizingMaskIntoConstraints = false

        container.addSubview(leftStack)
        container.addSubview(rightStack)

        NSLayoutConstraint.activate([
            leftStack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            leftStack.topAnchor.constraint(equalTo: container.topAnchor),
            leftStack.bottomAnchor.constraint(equalTo: container.bottomAnchor),

            rightStack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
            rightStack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),

            pulseDot.widthAnchor.constraint(equalToConstant: 8),
            pulseDot.heightAnchor.constraint(equalToConstant: 8),
        ])
        return container
    }

    @objc private func launchSwitchToggled() {
        let enabled = launchSwitch.state == .on
        onToggleLaunchAtLogin?(enabled)
    }

    func updateLaunchAtLogin(_ enabled: Bool) {
        isLaunchAtLoginEnabled = enabled
        if launchSwitch != nil {
            launchSwitch.state = enabled ? .on : .off
        }
    }

    // MARK: - Metrics Row

    private func createMetricsRow() -> NSView {
        let container = NSStackView(frame: .zero)
        container.orientation = .horizontal
        container.spacing = 12
        container.alignment = .top
        container.distribution = .fillEqually
        container.translatesAutoresizingMaskIntoConstraints = false

        container.addArrangedSubview(createMetricCard(
            label: cpuMetricLabel, num: cpuMetricNum, unit: cpuMetricUnit,
            bar: cpuMetricBar, fill: cpuMetricBarFill))
        container.addArrangedSubview(createMetricCard(
            label: tempMetricLabel, num: tempMetricNum, unit: tempMetricUnit,
            bar: tempMetricBar, fill: tempMetricBarFill))
        container.addArrangedSubview(createMetricCard(
            label: memMetricLabel, num: memMetricNum, unit: memMetricUnit,
            bar: memMetricBar, fill: memMetricBarFill))

        return container
    }

    private func createMetricCard(label: NSTextField, num: NSTextField, unit: NSTextField, bar: NSView, fill: NSView) -> NSView {
        let card = NSView(frame: .zero)
        card.wantsLayer = true
        card.layer?.backgroundColor = AppTheme.bgSecondary.cgColor
        card.layer?.cornerRadius = 14
        card.layer?.borderWidth = 1
        card.layer?.borderColor = AppTheme.hairline.cgColor

        configureLabel(label, fontSize: 12, weight: .semibold, color: AppTheme.textTertiary)
        label.alignment = .left

        configureLabel(num, fontSize: 30, weight: .bold, color: AppTheme.textPrimary)
        num.alignment = .left

        configureLabel(unit, fontSize: 14, weight: .semibold, color: AppTheme.textQuaternary)
        unit.alignment = .left

        let numRow = NSStackView(frame: .zero)
        numRow.orientation = .horizontal
        numRow.spacing = 2
        numRow.alignment = .firstBaseline
        numRow.addArrangedSubview(num)
        numRow.addArrangedSubview(unit)
        numRow.translatesAutoresizingMaskIntoConstraints = false

        // Progress bar
        bar.wantsLayer = true
        bar.layer?.backgroundColor = NSColor(white: 0, alpha: 0.06).cgColor
        bar.layer?.cornerRadius = 2
        bar.translatesAutoresizingMaskIntoConstraints = false

        fill.wantsLayer = true
        fill.layer?.cornerRadius = 2
        fill.translatesAutoresizingMaskIntoConstraints = false
        bar.addSubview(fill)

        NSLayoutConstraint.activate([
            fill.leadingAnchor.constraint(equalTo: bar.leadingAnchor),
            fill.topAnchor.constraint(equalTo: bar.topAnchor),
            fill.bottomAnchor.constraint(equalTo: bar.bottomAnchor),
        ])

        let stack = NSStackView(frame: .zero)
        stack.orientation = .vertical
        stack.alignment = .leading
        stack.spacing = 0
        stack.addArrangedSubview(label)
        stack.addArrangedSubview(numRow)
        stack.addArrangedSubview(bar)
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.edgeInsets = NSEdgeInsets(top: 16, left: 16, bottom: 14, right: 16)

        card.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: card.topAnchor),
            stack.leadingAnchor.constraint(equalTo: card.leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: card.trailingAnchor),
            stack.bottomAnchor.constraint(equalTo: card.bottomAnchor),
            bar.heightAnchor.constraint(equalToConstant: 4),
            bar.widthAnchor.constraint(equalTo: stack.widthAnchor, constant: -32),
        ])
        return card
    }

    // MARK: - Section Header

    private func createSectionHeader(title: String, countField: NSTextField?) -> NSView {
        let container = NSView(frame: .zero)

        let titleLabel = NSTextField(labelWithString: title)
        configureLabel(titleLabel, fontSize: 15, weight: .bold, color: AppTheme.textPrimary)

        let stack = NSStackView(frame: .zero)
        stack.orientation = .horizontal
        stack.spacing = 8
        stack.alignment = .centerY
        stack.addArrangedSubview(titleLabel)

        if let cf = countField {
            configureLabel(cf, fontSize: 11, weight: .medium, color: AppTheme.textTertiary)
            let spacer = NSView()
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            stack.addArrangedSubview(spacer)
            stack.addArrangedSubview(cf)
        }

        stack.translatesAutoresizingMaskIntoConstraints = false
        container.addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor),
            stack.topAnchor.constraint(equalTo: container.topAnchor),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor),
        ])
        return container
    }

    // MARK: - Helpers

    private func configureLabel(_ label: NSTextField, fontSize: CGFloat, weight: NSFont.Weight = .regular, color: NSColor) {
        label.font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        label.textColor = color
        label.backgroundColor = .clear
        label.isBezeled = false
        label.isSelectable = false
        label.isEditable = false
    }

    private func updateMetricBar(fill: NSView, percent: Double, color: NSColor) {
        fill.layer?.backgroundColor = color.cgColor
        if let widthCons = fill.constraints.first(where: { $0.firstAttribute == .width }),
           let barView = fill.superview {
            widthCons.constant = barView.bounds.width * CGFloat(percent / 100)
        }
        fill.frame.size.width = (fill.superview?.bounds.width ?? 0) * CGFloat(percent / 100)
        fill.needsLayout = true
    }

    // MARK: - Data Update

    func updateData(_ data: SystemData) {
        if isLoading {
            isLoading = false
            loadingView.removeFromSuperview()
        }

        // CPU metric
        cpuMetricNum.stringValue = "\(Int(data.cpuUsage.rounded()))"
        updateMetricBar(fill: cpuMetricBarFill, percent: data.cpuUsage, color: AppTheme.fanColor(data.cpuUsage))

        // Temp metric
        tempMetricNum.stringValue = "\(Int(data.maxTemp.rounded()))"
        let tempPct = min(max(data.maxTemp / 110 * 100, 0), 100)
        updateMetricBar(fill: tempMetricBarFill, percent: tempPct, color: AppTheme.tempColor(data.maxTemp))
        tempMetricLabel.stringValue = !data.maxTempName.isEmpty ? data.maxTempName : L("metric.max_temp")

        // Memory metric
        memMetricNum.stringValue = "\(Int(data.memUsage.rounded()))"
        updateMetricBar(fill: memMetricBarFill, percent: data.memUsage, color: AppTheme.accentGreen)

        // Fan cards
        fanCountLabel.stringValue = L("fan.count", data.fans.count)
        if data.fans.isEmpty {
            fanCardsContainer.isHidden = true
            emptyLabel.isHidden = false
            errorLabel.isHidden = false
            emptyLabel.stringValue = L("fan.not_detected")
            errorLabel.stringValue = L("fan.smc_error")
        } else {
            fanCardsContainer.isHidden = false
            emptyLabel.isHidden = true
            errorLabel.isHidden = true

            let currentIds = Set(data.fans.map { $0.id })
            for (id, card) in fanCards where !currentIds.contains(id) {
                card.removeFromSuperview()
                fanCards.removeValue(forKey: id)
            }

            for fan in data.fans {
                if let existing = fanCards[fan.id] {
                    existing.updateFan(fan)
                } else {
                    let card = FanCardView(fan: fan)
                    card.delegate = self
                    fanCardsContainer.addArrangedSubview(card)
                    card.widthAnchor.constraint(equalTo: fanCardsContainer.widthAnchor).isActive = true
                    fanCards[fan.id] = card
                }
            }
        }

        // Sensors
        updateSensors(data.sensors)

        footerLabel.stringValue = cpuName
    }

    // MARK: - Sensors

    /// 可复用的传感器行视图，仅更新数值和颜色，避免每 2 秒全量重建 NSView
    private class SensorRowView: NSView {
        let dot = NSView(frame: NSRect(x: 0, y: 0, width: 6, height: 6))
        let nameField = NSTextField(labelWithString: "")
        let valField = NSTextField(labelWithString: "")
        private let divider = NSView(frame: .zero)
        var sensorKey: String = ""

        init(name: String, value: Double, isLast: Bool) {
            super.init(frame: .zero)
            wantsLayer = true

            dot.wantsLayer = true
            dot.layer?.cornerRadius = 3
            dot.layer?.backgroundColor = AppTheme.tempColor(value).cgColor
            dot.translatesAutoresizingMaskIntoConstraints = false

            nameField.font = NSFont.systemFont(ofSize: 13, weight: .medium)
            nameField.textColor = AppTheme.textSecondary
            nameField.backgroundColor = .clear
            nameField.isBezeled = false
            nameField.isSelectable = false
            nameField.isEditable = false
            nameField.stringValue = name

            valField.font = NSFont.systemFont(ofSize: 14, weight: .semibold)
            valField.textColor = AppTheme.tempColor(value)
            valField.backgroundColor = .clear
            valField.isBezeled = false
            valField.isSelectable = false
            valField.isEditable = false
            valField.alignment = .right
            valField.stringValue = String(format: "%.0f°C", value)

            let nameStack = NSStackView(frame: .zero)
            nameStack.orientation = .horizontal
            nameStack.spacing = 9
            nameStack.alignment = .centerY
            nameStack.addArrangedSubview(dot)
            nameStack.addArrangedSubview(nameField)
            nameStack.translatesAutoresizingMaskIntoConstraints = false

            let spacer = NSView()
            spacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
            spacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

            let stack = NSStackView(frame: .zero)
            stack.orientation = .horizontal
            stack.spacing = 0
            stack.alignment = .centerY
            stack.addArrangedSubview(nameStack)
            stack.addArrangedSubview(spacer)
            stack.addArrangedSubview(valField)
            stack.translatesAutoresizingMaskIntoConstraints = false
            stack.edgeInsets = NSEdgeInsets(top: 11, left: 16, bottom: 11, right: 16)

            addSubview(stack)

            NSLayoutConstraint.activate([
                stack.topAnchor.constraint(equalTo: topAnchor),
                stack.leadingAnchor.constraint(equalTo: leadingAnchor),
                stack.trailingAnchor.constraint(equalTo: trailingAnchor),
                stack.bottomAnchor.constraint(equalTo: bottomAnchor),
                dot.widthAnchor.constraint(equalToConstant: 6),
                dot.heightAnchor.constraint(equalToConstant: 6),
                heightAnchor.constraint(equalToConstant: 42),
            ])

            divider.wantsLayer = true
            divider.layer?.backgroundColor = AppTheme.hairline.cgColor
            divider.translatesAutoresizingMaskIntoConstraints = false
            addSubview(divider)
            NSLayoutConstraint.activate([
                divider.leadingAnchor.constraint(equalTo: leadingAnchor, constant: 16),
                divider.trailingAnchor.constraint(equalTo: trailingAnchor, constant: -16),
                divider.bottomAnchor.constraint(equalTo: bottomAnchor),
                divider.heightAnchor.constraint(equalToConstant: 1),
            ])
            divider.isHidden = isLast
        }

        required init?(coder: NSCoder) {
            fatalError("init(coder:) not supported")
        }

        func update(name: String, value: Double, isLast: Bool) {
            nameField.stringValue = name
            valField.stringValue = String(format: "%.0f°C", value)
            let color = AppTheme.tempColor(value)
            valField.textColor = color
            dot.layer?.backgroundColor = color.cgColor
            divider.isHidden = isLast
        }
    }

    private var sensorRows: [String: SensorRowView] = [:]

    private func updateSensors(_ sensors: [SensorData]) {
        if sensors.isEmpty {
            sensorListContainer.isHidden = true
            for row in sensorRows.values { row.removeFromSuperview() }
            sensorRows.removeAll()
            return
        }
        sensorListContainer.isHidden = false

        let currentKeys = Set(sensors.map { $0.key })

        // 移除不再存在的行
        for (key, row) in sensorRows where !currentKeys.contains(key) {
            row.removeFromSuperview()
            sensorRows.removeValue(forKey: key)
        }

        // 按 sensors 顺序排列：先移除全部 arrangedSubview，再按序插回
        for row in sensorRows.values {
            sensorListContainer.removeArrangedSubview(row)
        }

        for (i, sensor) in sensors.enumerated() {
            let isLast = i == sensors.count - 1
            if let existing = sensorRows[sensor.key] {
                existing.update(name: sensor.name, value: sensor.value, isLast: isLast)
                sensorListContainer.addArrangedSubview(existing)
            } else {
                let row = SensorRowView(name: sensor.name, value: sensor.value, isLast: isLast)
                row.sensorKey = sensor.key
                sensorRows[sensor.key] = row
                sensorListContainer.addArrangedSubview(row)
                row.widthAnchor.constraint(equalTo: sensorListContainer.widthAnchor).isActive = true
            }
        }
    }

    // MARK: - FanCardDelegate

    func fanCard(_ card: FanCardView, setSpeed fanId: Int, rpm: Double, completion: @escaping (Bool) -> Void) {
        onSetFanSpeed?(fanId, rpm, completion)
    }

    func fanCard(_ card: FanCardView, setMode fanId: Int, mode: FanMode, completion: @escaping (Bool) -> Void) {
        onSetFanMode?(fanId, mode, completion)
    }
}
