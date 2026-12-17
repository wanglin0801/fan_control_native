import Cocoa

// MARK: - 自定义无级滑块（对应 Flutter _SteplessSlider）

class SteplessSlider: NSView {
    var value: Double = 0 {
        didSet { needsDisplay = true }
    }
    var minValue: Double = 0
    var maxValue: Double = 100
    var activeColor: NSColor = AppTheme.accentBlue
    var inactiveColor: NSColor = AppTheme.divider

    var onChangeStart: ((Double) -> Void)?
    var onChanged: ((Double) -> Void)?
    var onChangeEnd: ((Double) -> Void)?

    private var dragging = false
    private var dragPercent: Double = 0
    private var lastDisplayPercent: Double = 0

    override init(frame frameRect: NSRect) {
        super.init(frame: frameRect)
        wantsLayer = true
        layer?.backgroundColor = .clear
    }

    required init?(coder: NSCoder) {
        super.init(coder: coder)
        wantsLayer = true
        layer?.backgroundColor = .clear
    }

    override var acceptsFirstResponder: Bool { true }

    /// 窗口设置了 isMovableByWindowBackground = true，NSView 默认
    /// mouseDownCanMoveWindow = true，会导致在滑块上按下鼠标时窗口被拖动
    /// （"页面跟着跑"）而非滑块响应。这里返回 false，声明本视图自行处理鼠标。
    override var mouseDownCanMoveWindow: Bool { false }

    private var displayPercent: Double {
        if dragging { return dragPercent }
        let range = maxValue - minValue
        guard range > 0 else { return 0 }
        return max(0, min(1, (value - minValue) / range))
    }

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let cy = bounds.height / 2
        let w = bounds.width
        // 尺寸随高度自适应：16pt 高时轨道约 4pt、手柄半径约 6.5pt。
        let trackH = max(3, min(6, bounds.height * 0.28))
        let thumbR = max(4, min(7, bounds.height / 2 - 1.5))
        let pct = CGFloat(displayPercent)
        let activeEnd = w * pct

        // 背景轨道
        ctx.setLineCap(.round)
        ctx.setLineWidth(trackH)
        ctx.setStrokeColor(inactiveColor.cgColor)
        ctx.move(to: CGPoint(x: 0, y: cy))
        ctx.addLine(to: CGPoint(x: w, y: cy))
        ctx.strokePath()

        // 激活轨道
        if pct > 0.001 {
            ctx.setStrokeColor(activeColor.cgColor)
            ctx.move(to: CGPoint(x: 0, y: cy))
            ctx.addLine(to: CGPoint(x: activeEnd, y: cy))
            ctx.strokePath()
        }

        // 拇指：白色填充 + 彩色环 + 阴影
        ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: NSColor(white: 0, alpha: 0.2).cgColor)
        ctx.setFillColor(NSColor.white.cgColor)
        ctx.addArc(center: CGPoint(x: activeEnd, y: cy), radius: thumbR, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        ctx.fillPath()
        ctx.setShadow(offset: .zero, blur: 0, color: .clear)

        // 彩色环
        ctx.setStrokeColor(activeColor.cgColor)
        ctx.setLineWidth(2)
        ctx.addArc(center: CGPoint(x: activeEnd, y: cy), radius: thumbR, startAngle: 0, endAngle: 2 * .pi, clockwise: false)
        ctx.strokePath()
    }

    // MARK: - Mouse / Touch

    private func updateFromLocation(_ point: NSPoint) {
        let w = bounds.width
        guard w > 0 else { return }
        let newPercent = max(0, min(1, Double(point.x / w)))
        if abs(newPercent - dragPercent) > 0.0005 {
            dragPercent = newPercent
            let newValue = minValue + dragPercent * (maxValue - minValue)
            onChanged?(newValue)
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        dragging = true
        let range = maxValue - minValue
        dragPercent = range > 0 ? max(0, min(1, (value - minValue) / range)) : 0
        let local = convert(event.locationInWindow, from: nil)
        updateFromLocation(local)
        onChangeStart?(value)
    }

    override func mouseDragged(with event: NSEvent) {
        guard dragging else { return }
        let local = convert(event.locationInWindow, from: nil)
        updateFromLocation(local)
    }

    override func mouseUp(with event: NSEvent) {
        guard dragging else { return }
        dragging = false
        let newValue = minValue + dragPercent * (maxValue - minValue)
        onChangeEnd?(newValue)
    }
}

// MARK: - 禁止窗口拖动的容器视图

/// 窗口设置了 isMovableByWindowBackground = true，普通 NSView 默认
/// mouseDownCanMoveWindow = true 会被当作拖动窗口的起点。该子类返回 false，
/// 用于包裹滑块等需要自行处理鼠标的控件，避免"页面跟着跑"。
class NonMovableContainer: NSView {
    override var mouseDownCanMoveWindow: Bool { false }
}
