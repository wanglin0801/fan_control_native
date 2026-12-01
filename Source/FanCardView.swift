import Cocoa

// MARK: - 风扇卡片视图

protocol FanCardDelegate: AnyObject {
    func fanCard(_ card: FanCardView, setSpeed fanId: Int, rpm: Double, completion: @escaping (Bool) -> Void)
    func fanCard(_ card: FanCardView, setMode fanId: Int, mode: FanMode, completion: @escaping (Bool) -> Void)
}

class FanCardView: NSView {
    weak var delegate: FanCardDelegate?

    private var fan: FanData
    private var mode: FanMode
    private var sliderPercent: Double
    private var isDragging = false

    private let dotView = NSView(frame: .zero)
    private let nameLabel = NSTextField(labelWithString: "")
    private let statusLabel = NSTextField(labelWithString: "")
    private let systemButton = NSButton(frame: .zero)
    private let performanceButton = NSButton(frame: .zero)
    private let manualButton = NSButton(frame: .zero)
    private let rpmLabel = NSTextField(labelWithString: "")
    private let rpmUnitLabel = NSTextField(labelWithString: "RPM")
    private let pctLabel = NSTextField(labelWithString: "")
    private let slider = SteplessSlider(frame: .zero)
    private let rangeLabel = NSTextField(labelWithString: "")
    private let targetLabel = NSTextField(labelWithString: "")

    init(fan: FanData) {
        self.fan = fan
        self.mode = fan.mode
        // 手动模式从 0 RPM 开始，其他模式从 minSpeed 开始
        self.sliderPercent = FanCardView.rpmToPercent(fan.targetSpeed, minSpeed: 0, maxSpeed: fan.maxSpeed)
        super.init(frame: .zero)
        wantsLayer = true
        layer?.backgroundColor = AppTheme.bgCard.cgColor
        layer?.cornerRadius = 14
        layer?.borderWidth = 1
        layer?.borderColor = AppTheme.hairline.cgColor
        setupSubviews()
        updateUI()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) not supported")
    }

    // MARK: - Setup

    private func setupSubviews() {
        let container = NSStackView(frame: .zero)
        container.orientation = .vertical
        container.alignment = .width
        container.spacing = 0
        container.distribution = .fill
        container.translatesAutoresizingMaskIntoConstraints = false
        container.edgeInsets = NSEdgeInsets(top: 18, left: 18, bottom: 16, right: 18)
        addSubview(container)

        // --- Top row: dot + name + status + mode toggle ---
        dotView.wantsLayer = true
        dotView.layer?.cornerRadius = 4
        dotView.layer?.backgroundColor = AppTheme.fanColor(fan.speedPercent).cgColor

        configureLabel(nameLabel, fontSize: 14, weight: .semibold, color: AppTheme.textPrimary)
        configureLabel(statusLabel, fontSize: 12, weight: .medium, color: AppTheme.textTertiary)

        let modeToggle = createModeToggle()

        let headerRow = NSStackView(frame: .zero)
        headerRow.orientation = .horizontal
        headerRow.spacing = 10
        headerRow.alignment = .centerY
        headerRow.distribution = .fill
        headerRow.addArrangedSubview(dotView)
        headerRow.addArrangedSubview(nameLabel)
        headerRow.addArrangedSubview(statusLabel)
        headerRow.addArrangedSubview(modeToggle)

        nameLabel.setContentHuggingPriority(.required, for: .horizontal)
        nameLabel.setContentCompressionResistancePriority(.required, for: .horizontal)
        statusLabel.setContentHuggingPriority(.defaultLow, for: .horizontal)
        statusLabel.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        modeToggle.setContentHuggingPriority(.required, for: .horizontal)
        modeToggle.setContentCompressionResistancePriority(.required, for: .horizontal)
        container.addArrangedSubview(headerRow)

        // --- Mid row: big RPM + percent ---
        let midRow = NSStackView(frame: .zero)
        midRow.orientation = .horizontal
        midRow.spacing = 4
        midRow.alignment = .firstBaseline
        midRow.distribution = .fill

        configureLabel(rpmLabel, fontSize: 34, weight: .bold, color: AppTheme.textPrimary)
        rpmLabel.alignment = .left
        configureLabel(rpmUnitLabel, fontSize: 13, weight: .semibold, color: AppTheme.textQuaternary)

        let midSpacer = NSView()
        midSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        midSpacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        configureLabel(pctLabel, fontSize: 13, weight: .semibold, color: AppTheme.textSecondary)

        midRow.addArrangedSubview(rpmLabel)
        midRow.addArrangedSubview(rpmUnitLabel)
        midRow.addArrangedSubview(midSpacer)
        midRow.addArrangedSubview(pctLabel)

        let midContainer = NSView(frame: .zero)
        midContainer.addSubview(midRow)
        midRow.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            midRow.topAnchor.constraint(equalTo: midContainer.topAnchor, constant: 14),
            midRow.leadingAnchor.constraint(equalTo: midContainer.leadingAnchor),
            midRow.trailingAnchor.constraint(equalTo: midContainer.trailingAnchor),
            midRow.bottomAnchor.constraint(equalTo: midContainer.bottomAnchor),
        ])
        container.addArrangedSubview(midContainer)

        // --- Slider ---
        slider.minValue = 0
        slider.maxValue = 100
        slider.value = sliderPercent
        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.activeColor = modeColor()
        slider.inactiveColor = NSColor(white: 0, alpha: 0.06)
        slider.onChangeStart = { [weak self] _ in
            guard let self = self else { return }
            if self.mode != .manual {
                self.mode = .manual
                self.updateModeButtons()
                self.delegate?.fanCard(self, setMode: self.fan.id, mode: .manual) { _ in }
            }
            self.isDragging = true
        }
        slider.onChanged = { [weak self] val in
            guard let self = self else { return }
            self.sliderPercent = val
            self.updateSliderDisplay()
        }
        slider.onChangeEnd = { [weak self] val in
            guard let self = self else { return }
            self.isDragging = false
            let rpm = self.percentToRpm(val)
            self.delegate?.fanCard(self, setSpeed: self.fan.id, rpm: rpm) { ok in
                if !ok { self.showError(L("fan.error.set_speed")) }
            }
        }

        let sliderContainer = NonMovableContainer()
        sliderContainer.addSubview(slider)
        NSLayoutConstraint.activate([
            slider.topAnchor.constraint(equalTo: sliderContainer.topAnchor, constant: 6),
            slider.leadingAnchor.constraint(equalTo: sliderContainer.leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: sliderContainer.trailingAnchor),
            slider.bottomAnchor.constraint(equalTo: sliderContainer.bottomAnchor),
            slider.heightAnchor.constraint(equalToConstant: 32),
        ])
        container.addArrangedSubview(sliderContainer)

        // --- Foot row: range + target ---
        let footRow = NSStackView(frame: .zero)
        footRow.orientation = .horizontal
        footRow.spacing = 0
        footRow.alignment = .centerY
        footRow.distribution = .fill

        configureLabel(rangeLabel, fontSize: 12, weight: .regular, color: AppTheme.textTertiary)
        configureLabel(targetLabel, fontSize: 12, weight: .semibold, color: AppTheme.accentBlue)

        let footSpacer = NSView()
        footSpacer.setContentHuggingPriority(.defaultLow, for: .horizontal)
        footSpacer.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)

        footRow.addArrangedSubview(rangeLabel)
        footRow.addArrangedSubview(footSpacer)
        footRow.addArrangedSubview(targetLabel)

        let footContainer = NSView(frame: .zero)
        footContainer.addSubview(footRow)
        footRow.translatesAutoresizingMaskIntoConstraints = false
        NSLayoutConstraint.activate([
            footRow.topAnchor.constraint(equalTo: footContainer.topAnchor, constant: 14),
            footRow.leadingAnchor.constraint(equalTo: footContainer.leadingAnchor),
            footRow.trailingAnchor.constraint(equalTo: footContainer.trailingAnchor),
            footRow.bottomAnchor.constraint(equalTo: footContainer.bottomAnchor),
        ])
        container.addArrangedSubview(footContainer)

        // Constraints
        NSLayoutConstraint.activate([
            container.topAnchor.constraint(equalTo: topAnchor),
            container.leadingAnchor.constraint(equalTo: leadingAnchor),
            container.trailingAnchor.constraint(equalTo: trailingAnchor),
            container.bottomAnchor.constraint(equalTo: bottomAnchor),
            dotView.widthAnchor.constraint(equalToConstant: 8),
            dotView.heightAnchor.constraint(equalToConstant: 8),
            headerRow.widthAnchor.constraint(equalTo: container.widthAnchor, constant: -36),
            midRow.widthAnchor.constraint(equalTo: container.widthAnchor, constant: -36),
            sliderContainer.widthAnchor.constraint(equalTo: container.widthAnchor, constant: -36),
            footRow.widthAnchor.constraint(equalTo: container.widthAnchor, constant: -36),
        ])
    }

    private func configureLabel(_ label: NSTextField, fontSize: CGFloat, weight: NSFont.Weight = .regular, color: NSColor) {
        label.font = NSFont.systemFont(ofSize: fontSize, weight: weight)
        label.textColor = color
        label.backgroundColor = .clear
        label.isBezeled = false
        label.isSelectable = false
        label.isEditable = false
    }

    private func createModeToggle() -> NSView {
        let container = NSView(frame: .zero)
        container.wantsLayer = true
        container.layer?.backgroundColor = AppTheme.bgSegment.cgColor
        container.layer?.cornerRadius = 8

        let stack = NSStackView(frame: .zero)
        stack.orientation = .horizontal
        stack.spacing = 0
        stack.distribution = .fillEqually
        stack.translatesAutoresizingMaskIntoConstraints = false

        configureModeButton(systemButton, title: L("fan.mode.system"), action: #selector(systemTapped))
        configureModeButton(performanceButton, title: L("fan.mode.performance"), action: #selector(performanceTapped))
        configureModeButton(manualButton, title: L("fan.mode.manual"), action: #selector(manualTapped))

        stack.addArrangedSubview(systemButton)
        stack.addArrangedSubview(performanceButton)
        stack.addArrangedSubview(manualButton)
        container.addSubview(stack)

        NSLayoutConstraint.activate([
            stack.topAnchor.constraint(equalTo: container.topAnchor, constant: 2),
            stack.leadingAnchor.constraint(equalTo: container.leadingAnchor, constant: 2),
            stack.trailingAnchor.constraint(equalTo: container.trailingAnchor, constant: -2),
            stack.bottomAnchor.constraint(equalTo: container.bottomAnchor, constant: -2),
            container.widthAnchor.constraint(equalToConstant: 168),
            container.heightAnchor.constraint(equalToConstant: 28),
            systemButton.heightAnchor.constraint(equalToConstant: 24),
            performanceButton.heightAnchor.constraint(equalToConstant: 24),
            manualButton.heightAnchor.constraint(equalToConstant: 24),
        ])
        return container
    }

    private func configureModeButton(_ button: NSButton, title: String, action: Selector) {
        button.title = title
        button.isBordered = false
        button.target = self
        button.action = action
        button.font = NSFont.systemFont(ofSize: 11, weight: .semibold)
        button.contentTintColor = AppTheme.textTertiary
        button.wantsLayer = true
        button.layer?.cornerRadius = 6
    }

    // MARK: - Actions

    @objc private func systemTapped() {
        mode = .system
        updateModeButtons()
        delegate?.fanCard(self, setMode: fan.id, mode: .system) { [weak self] ok in
            guard let self = self else { return }
            if !ok { self.showError(L("fan.error.system_mode")) }
        }
    }

    @objc private func performanceTapped() {
        mode = .performance
        updateModeButtons()
        delegate?.fanCard(self, setMode: fan.id, mode: .performance) { [weak self] ok in
            guard let self = self else { return }
            if !ok { self.showError(L("fan.error.performance_mode")) }
        }
    }

    @objc private func manualTapped() {
        mode = .manual
        // 手动模式从 0 RPM 开始，保持当前滑块位置对应的 RPM
        sliderPercent = FanCardView.rpmToPercent(fan.actualSpeed, minSpeed: 0, maxSpeed: fan.maxSpeed)
        updateModeButtons()
        updateSliderDisplay()
        let rpm = percentToRpm(sliderPercent)
        delegate?.fanCard(self, setSpeed: fan.id, rpm: rpm) { [weak self] ok in
            guard let self = self else { return }
            if !ok { self.showError(L("fan.error.set_speed")) }
        }
    }

    // MARK: - Update

    func updateFan(_ newFan: FanData) {
        let modeChanged = newFan.mode != fan.mode
        fan = newFan
        if modeChanged {
            mode = newFan.mode
            updateModeButtons()
        }
        if !isDragging {
            if modeChanged || mode != .manual {
                let sourceSpeed: Double
                if mode == .manual {
                    sourceSpeed = newFan.targetSpeed
                } else if mode == .performance {
                    sourceSpeed = newFan.targetSpeed
                } else {
                    sourceSpeed = newFan.actualSpeed
                }
                // 手动模式从 0 开始，其他模式从 minSpeed 开始
                let minSpd: Double = mode == .manual ? 0 : newFan.minSpeed
                sliderPercent = FanCardView.rpmToPercent(sourceSpeed, minSpeed: minSpd, maxSpeed: newFan.maxSpeed)
            }
        }
        updateUI()
    }

    private func updateUI() {
        nameLabel.stringValue = fan.name

        // Status text
        switch mode {
        case .system:
            statusLabel.stringValue = L("fan.mode.system_status")
            statusLabel.textColor = AppTheme.textTertiary
        case .performance:
            statusLabel.stringValue = L("fan.mode.performance_status")
            statusLabel.textColor = AppTheme.accentOrange
        case .manual:
            statusLabel.stringValue = L("fan.mode.manual_status", Int(percentToRpm(sliderPercent).rounded()))
            statusLabel.textColor = AppTheme.accentBlue
        }

        // Dot color
        dotView.layer?.backgroundColor = modeColor().cgColor

        // Big RPM
        rpmLabel.stringValue = "\(Int(fan.actualSpeed.rounded()))"

        // Percent
        if mode == .manual {
            pctLabel.stringValue = L("fan.pct_manual", Int(fan.speedPercent.rounded()), Int(sliderPercent.rounded()))
            pctLabel.textColor = AppTheme.textSecondary
        } else {
            pctLabel.stringValue = "\(Int(fan.speedPercent.rounded()))%"
            pctLabel.textColor = AppTheme.textTertiary
        }

        // Slider
        if !isDragging {
            slider.value = sliderPercent
        }
        slider.activeColor = modeColor()

        // Foot
        rangeLabel.stringValue = L("fan.range", Int(fan.maxSpeed.rounded()))
        if mode == .manual {
            targetLabel.stringValue = L("fan.target", Int(percentToRpm(sliderPercent).rounded()))
            targetLabel.textColor = AppTheme.accentBlue
        } else if mode == .performance {
            targetLabel.stringValue = L("fan.target", Int(fan.targetSpeed.rounded()))
            targetLabel.textColor = AppTheme.accentOrange
        } else {
            targetLabel.stringValue = L("fan.target", Int(fan.targetSpeed.rounded()))
            targetLabel.textColor = AppTheme.textSecondary
        }

        updateSliderDisplay()
        updateModeButtons()
    }

    private func modeColor() -> NSColor {
        switch mode {
        case .system:      return AppTheme.accentGreen
        case .performance: return AppTheme.accentOrange
        case .manual:      return AppTheme.accentBlue
        }
    }

    private func updateModeButtons() {
        let buttons: [(NSButton, FanMode)] = [
            (systemButton, .system),
            (performanceButton, .performance),
            (manualButton, .manual),
        ]
        for (button, m) in buttons {
            if mode == m {
                // 选中态：白色凸起块 + 细边框，在灰色分段容器上形成清晰边界
                button.layer?.backgroundColor = AppTheme.bgCard.cgColor
                button.layer?.borderWidth = 1
                button.layer?.borderColor = AppTheme.hairlineStrong.cgColor
                button.contentTintColor = AppTheme.textPrimary
            } else {
                button.layer?.backgroundColor = .clear
                button.layer?.borderWidth = 0
                button.layer?.borderColor = nil
                button.contentTintColor = AppTheme.textTertiary
            }
        }
    }

    private func updateSliderDisplay() {
        if mode == .manual {
            pctLabel.stringValue = L("fan.pct_manual", Int(fan.speedPercent.rounded()), Int(sliderPercent.rounded()))
            targetLabel.stringValue = L("fan.target", Int(percentToRpm(sliderPercent).rounded()))
        }
    }

    private func showError(_ msg: String) {
        guard let window = window else { return }
        let alert = NSAlert()
        alert.messageText = msg
        alert.alertStyle = .warning
        alert.addButton(withTitle: L("ok"))
        alert.beginSheetModal(for: window, completionHandler: nil)
    }

    // MARK: - Helpers

    private static func rpmToPercent(_ rpm: Double, minSpeed: Double, maxSpeed: Double) -> Double {
        let range = maxSpeed - minSpeed
        guard range > 0 else { return 0 }
        return min(max((rpm - minSpeed) / range * 100, 0), 100)
    }

    private func percentToRpm(_ percent: Double) -> Double {
        // 手动模式从 0 RPM 开始，其他模式从 minSpeed 开始
        let minSpd: Double = mode == .manual ? 0 : fan.minSpeed
        let range = fan.maxSpeed - minSpd
        return minSpd + (percent / 100.0) * range
    }
}
