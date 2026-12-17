import Cocoa

// MARK: - 千位分隔（Rust 版 thousands：每 3 位插入窄空格 U+202F）

func thousands(_ v: Double) -> String {
    let n = Int(v.rounded())
    let neg = n < 0
    let digits = String(abs(n))
    var out = ""
    for (i, ch) in digits.enumerated() {
        if i > 0 && (digits.count - i) % 3 == 0 { out.append("\u{202F}") }
        out.append(ch)
    }
    return (neg ? "-" : "") + out
}

// MARK: - 回调

protocol FanColumnDelegate: AnyObject {
    func fanColumnSetMode(_ column: FanColumnView, fanId: Int, mode: FanMode, completion: @escaping (Bool) -> Void)
    func fanColumnSetSpeed(_ column: FanColumnView, fanId: Int, rpm: Double, completion: @escaping (Bool) -> Void)
}

// MARK: - 单个风扇列

/// Rust 版 `fan_column` 的 AppKit 实现：Dial 在上，控件在下，整列居中。
/// 多个风扇列由 MainViewController 放进「同一张卡片」里横向排列。
class FanColumnView: NSView {
    weak var delegate: FanColumnDelegate?

    private let fanId: Int
    private var mode: FanMode
    private var minSpeed: Double
    private var maxSpeed: Double
    private var targetSpeed: Double
    private var isDragging = false
    private var lastFan: FanData?

    private let columnWidth: CGFloat
    private let dialSize: CGFloat

    private let dial = DialView(frame: .zero)
    private let nameLabel = NSTextField(labelWithString: "")
    private let rangeLabel = NSTextField(labelWithString: "")
    private let segContainer = NSView(frame: .zero)
    private let segIndicator = NSView(frame: .zero)
    private let systemButton = NSButton()
    private let performanceButton = NSButton()
    private let manualButton = NSButton()
    private let slider = SteplessSlider(frame: .zero)
    private let sliderContainer = NonMovableContainer(frame: .zero)
    private let hintLabel = NSTextField(labelWithString: "")
    private var segTitles: [String] = []

    private var segButtons: [NSButton] { [systemButton, performanceButton, manualButton] }
    private var modeIndex: Int {
        switch mode {
        case .system: return 0
        case .performance: return 1
        case .manual: return 2
        }
    }

    // MARK: Init

    init(fan: FanData, columnWidth: CGFloat) {
        self.fanId = fan.id
        self.mode = fan.mode
        self.minSpeed = fan.minSpeed
        self.maxSpeed = fan.maxSpeed
        self.targetSpeed = fan.targetSpeed
        self.columnWidth = columnWidth
        self.dialSize = min(columnWidth, 180)
        super.init(frame: .zero)
        translatesAutoresizingMaskIntoConstraints = false
        build()
        updateFan(fan)
    }

    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    // MARK: Build

    private func build() {
        wantsLayer = true
        layer?.backgroundColor = .clear
        widthAnchor.constraint(equalToConstant: columnWidth).isActive = true

        styleLabel(nameLabel, size: 12.5, color: AppTheme.pal.text)
        styleLabel(rangeLabel, size: 10, color: AppTheme.pal.textTertiary)
        styleLabel(hintLabel, size: 10, color: AppTheme.pal.textTertiary)
        nameLabel.alignment = .center
        rangeLabel.alignment = .center
        hintLabel.alignment = .center
        for l in [nameLabel, rangeLabel, hintLabel] {
            l.lineBreakMode = .byTruncatingTail
            l.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        }

        dial.translatesAutoresizingMaskIntoConstraints = false
        dial.widthAnchor.constraint(equalToConstant: dialSize).isActive = true
        dial.heightAnchor.constraint(equalToConstant: dialSize).isActive = true

        buildSegmented()
        buildSlider()

        let stack = NSStackView()
        stack.orientation = .vertical
        stack.alignment = .centerX
        stack.spacing = 0
        stack.translatesAutoresizingMaskIntoConstraints = false
        stack.addArrangedSubview(dial)
        stack.setCustomSpacing(8, after: dial)
        stack.addArrangedSubview(nameLabel)
        stack.setCustomSpacing(2, after: nameLabel)
        stack.addArrangedSubview(rangeLabel)
        stack.setCustomSpacing(12, after: rangeLabel)
        stack.addArrangedSubview(segContainer)
        stack.setCustomSpacing(10, after: segContainer)
        stack.addArrangedSubview(sliderContainer)
        stack.setCustomSpacing(3, after: sliderContainer)
        stack.addArrangedSubview(hintLabel)

        addSubview(stack)
        NSLayoutConstraint.activate([
            stack.leadingAnchor.constraint(equalTo: leadingAnchor),
            stack.trailingAnchor.constraint(equalTo: trailingAnchor),
            stack.topAnchor.constraint(equalTo: topAnchor),
            stack.bottomAnchor.constraint(equalTo: bottomAnchor),
        ])
    }

    private func buildSegmented() {
        segContainer.translatesAutoresizingMaskIntoConstraints = false
        segContainer.wantsLayer = true
        segContainer.layer?.cornerRadius = 8
        segContainer.layer?.backgroundColor = AppTheme.pal.track.cgColor
        segContainer.heightAnchor.constraint(equalToConstant: 28).isActive = true
        segContainer.widthAnchor.constraint(equalToConstant: columnWidth).isActive = true

        segIndicator.wantsLayer = true
        segIndicator.layer?.cornerRadius = 6

        segTitles = [L("fan.mode.system"), L("fan.mode.performance"), L("fan.mode.manual")]
        let actions: [Selector] = [#selector(systemTapped), #selector(performanceTapped), #selector(manualTapped)]
        for (i, b) in segButtons.enumerated() {
            b.isBordered = false
            b.bezelStyle = .regularSquare
            b.setButtonType(.momentaryChange)
            b.target = self
            b.action = actions[i]
            b.translatesAutoresizingMaskIntoConstraints = false
        }

        let btnRow = NSStackView(views: segButtons)
        btnRow.orientation = .horizontal
        btnRow.distribution = .fillEqually
        btnRow.spacing = 0
        btnRow.translatesAutoresizingMaskIntoConstraints = false

        segContainer.addSubview(segIndicator)
        segContainer.addSubview(btnRow)
        NSLayoutConstraint.activate([
            btnRow.leadingAnchor.constraint(equalTo: segContainer.leadingAnchor),
            btnRow.trailingAnchor.constraint(equalTo: segContainer.trailingAnchor),
            btnRow.topAnchor.constraint(equalTo: segContainer.topAnchor),
            btnRow.bottomAnchor.constraint(equalTo: segContainer.bottomAnchor),
        ])
    }

    private func buildSlider() {
        sliderContainer.translatesAutoresizingMaskIntoConstraints = false
        sliderContainer.widthAnchor.constraint(equalToConstant: columnWidth).isActive = true
        sliderContainer.heightAnchor.constraint(equalToConstant: 16).isActive = true

        slider.translatesAutoresizingMaskIntoConstraints = false
        slider.activeColor = AppTheme.pal.accent
        slider.inactiveColor = AppTheme.pal.track
        slider.onChangeStart = { [weak self] _ in self?.isDragging = true }
        slider.onChanged = { [weak self] v in self?.onSliderChanged(v) }
        slider.onChangeEnd = { [weak self] v in self?.onSliderEnded(v) }

        sliderContainer.addSubview(slider)
        NSLayoutConstraint.activate([
            slider.leadingAnchor.constraint(equalTo: sliderContainer.leadingAnchor),
            slider.trailingAnchor.constraint(equalTo: sliderContainer.trailingAnchor),
            slider.topAnchor.constraint(equalTo: sliderContainer.topAnchor),
            slider.bottomAnchor.constraint(equalTo: sliderContainer.bottomAnchor),
        ])
    }

    private func styleLabel(_ label: NSTextField, size: CGFloat, color: NSColor) {
        label.font = .systemFont(ofSize: size, weight: .regular)
        label.textColor = color
        label.isEditable = false
        label.isSelectable = false
        label.isBezeled = false
        label.drawsBackground = false
        label.translatesAutoresizingMaskIntoConstraints = false
    }

    // MARK: 数据更新

    func updateFan(_ fan: FanData) {
        lastFan = fan
        mode = fan.mode
        minSpeed = fan.minSpeed
        maxSpeed = fan.maxSpeed
        targetSpeed = fan.targetSpeed

        let stopped = fan.actualSpeed < 1.0
        let pct = stopped ? 0 : fan.speedPercent
        let range = maxSpeed - minSpeed
        let tgtPct = range > 0 ? min(max((fan.targetSpeed - minSpeed) / range * 100, 0), 100) : 0

        dial.percent = CGFloat(pct)
        dial.targetPercent = stopped ? nil : CGFloat(tgtPct)
        dial.accent = AppTheme.pal.accent
        dial.valueText = thousands(fan.actualSpeed)
        dial.unitText = "RPM"
        dial.stopped = stopped ? (L("fan.stop"), L("fan.passive")) : nil

        if !isDragging { slider.value = tgtPct }

        nameLabel.stringValue = fan.name
        rangeLabel.stringValue = "\(L("fan.rpm_range"))  \(thousands(minSpeed))–\(thousands(maxSpeed))"
        hintLabel.stringValue = L("fan.manual_hint")

        updateSegmented()
        applyManualVisibility()
    }

    /// 主题 / 语言切换时重新应用。
    func applyAppearance() {
        nameLabel.textColor = AppTheme.pal.text
        rangeLabel.textColor = AppTheme.pal.textTertiary
        hintLabel.textColor = AppTheme.pal.textTertiary
        slider.activeColor = AppTheme.pal.accent
        slider.inactiveColor = AppTheme.pal.track
        dial.needsDisplay = true
        if let f = lastFan { updateFan(f) }
    }

    private var showSlider: Bool { mode == .manual && maxSpeed > minSpeed }

    private func applyManualVisibility() {
        sliderContainer.isHidden = !showSlider
        hintLabel.isHidden = !showSlider
    }

    private func updateSegmented() {
        let idx = modeIndex
        for (i, b) in segButtons.enumerated() {
            let color = (i == idx) ? AppTheme.pal.text : AppTheme.pal.textTertiary
            let attrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 11.5, weight: .medium),
                .foregroundColor: color,
            ]
            b.attributedTitle = NSAttributedString(string: segTitles[i], attributes: attrs)
        }
        segContainer.layer?.backgroundColor = AppTheme.pal.track.cgColor
        let capsule = AppTheme.pal.dark
            ? NSColor(red: 0x63/255, green: 0x63/255, blue: 0x66/255, alpha: 1) // #636366
            : AppTheme.pal.surface
        segIndicator.layer?.backgroundColor = capsule.cgColor
        segIndicator.layer?.borderWidth = AppTheme.pal.dark ? 0 : 0.5
        segIndicator.layer?.borderColor = NSColor(calibratedWhite: 0, alpha: 0.07).cgColor
        positionIndicator()
    }

    override func layout() {
        super.layout()
        positionIndicator()
    }

    private func positionIndicator() {
        let w = segContainer.bounds.width
        guard w > 0 else { return }
        let segW = w / 3
        segIndicator.frame = NSRect(x: CGFloat(modeIndex) * segW + 2, y: 2, width: segW - 4, height: 24)
    }

    // MARK: 交互

    @objc private func systemTapped() { applyMode(.system) }
    @objc private func performanceTapped() { applyMode(.performance) }
    @objc private func manualTapped() { applyMode(.manual) }

    private func applyMode(_ newMode: FanMode) {
        let prev = mode
        mode = newMode
        updateSegmented()
        applyManualVisibility()

        if newMode == .manual {
            let range = maxSpeed - minSpeed
            let pct = range > 0 ? min(max((targetSpeed - minSpeed) / range * 100, 0), 100) : 0
            slider.value = pct
            dial.targetPercent = CGFloat(pct)
        }

        delegate?.fanColumnSetMode(self, fanId: fanId, mode: newMode) { [weak self] ok in
            guard let self = self, !ok else { return }
            self.mode = prev
            self.updateSegmented()
            self.applyManualVisibility()
            let key: String
            switch newMode {
            case .system: key = "fan.error.system_mode"
            case .performance: key = "fan.error.performance_mode"
            case .manual: key = "fan.error.set_speed"
            }
            self.showError(L(key))
        }
    }

    private func onSliderChanged(_ v: Double) {
        isDragging = true
        dial.targetPercent = CGFloat(min(max(v, 0), 100))
    }

    private func onSliderEnded(_ v: Double) {
        isDragging = false
        let pct = min(max(v, 0), 100)
        let rpm = minSpeed + pct / 100 * (maxSpeed - minSpeed)
        delegate?.fanColumnSetSpeed(self, fanId: fanId, rpm: rpm) { [weak self] ok in
            if !ok { self?.showError(L("fan.error.set_speed")) }
        }
    }

    private func showError(_ message: String) {
        let alert = NSAlert()
        alert.messageText = message
        alert.addButton(withTitle: L("ok"))
        if let w = window {
            alert.beginSheetModal(for: w, completionHandler: nil)
        } else {
            alert.runModal()
        }
    }
}