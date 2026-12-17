import Cocoa

// MARK: - 环形刻度盘

/// Rust 版 `widgets::Dial` 的 AppKit 实现。
///
/// 采用 **flipped（y 向下）** 坐标系，与 egui 完全一致，从而可以直接套用
/// Rust 的角度定义：起点 130°、顺时针扫 280°，缺口落在正下方。
/// 弧线用「采样点 + 折线 + 圆帽」绘制，避免 Core Graphics 角度方向歧义。
class DialView: NSView {

    // MARK: 输入

    var percent: CGFloat = 0 { didSet { needsDisplay = true } }

    /// 若不为 nil，在 track 上画一条径向短线标记目标百分比。
    var targetPercent: CGFloat? = nil { didSet { needsDisplay = true } }

    var accent: NSColor = AppTheme.accentBlue { didSet { needsDisplay = true } }
    var valueText: String = "0" { didSet { needsDisplay = true } }
    var unitText: String = "RPM" { didSet { needsDisplay = true } }

    /// 当风扇停转时，把中央的大数字替换成 (label, note)。
    var stopped: (label: String, note: String)? = nil { didSet { needsDisplay = true } }

    /// 使用 y 向下的坐标系（与 egui 一致）。
    override var isFlipped: Bool { true }

    // MARK: 几何常数（与 Rust 版 Dial 一致）

    private let a0: CGFloat = 130          // 起始角
    private let sweep: CGFloat = 280       // 总扫过角度

    private func trackWidth(size: CGFloat) -> CGFloat { size * 0.075 }

    private func radius(size: CGFloat) -> CGFloat {
        let th = trackWidth(size: size)
        return size / 2 - th / 2 - 1
    }

    private func point(_ deg: CGFloat, _ r: CGFloat) -> CGPoint {
        let a = deg * .pi / 180
        return CGPoint(x: bounds.midX + r * cos(a), y: bounds.midY + r * sin(a))
    }

    /// 采样一段圆弧生成 path（y 向下坐标系）。
    private func arcPath(from deg0: CGFloat, to deg1: CGFloat, r: CGFloat) -> CGPath {
        let path = CGMutablePath()
        let steps = max(2, Int(abs(deg1 - deg0)))
        for i in 0...steps {
            let t = CGFloat(i) / CGFloat(steps)
            let deg = deg0 + (deg1 - deg0) * t
            let p = point(deg, r)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        return path
    }

    // MARK: 绘制

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext else { return }
        let size = min(bounds.width, bounds.height)
        let th = trackWidth(size: size)
        let r = radius(size: size)

        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        // 1. Track
        ctx.setLineWidth(th)
        ctx.setStrokeColor(AppTheme.pal.track.cgColor)
        ctx.addPath(arcPath(from: a0, to: a0 + sweep, r: r))
        ctx.strokePath()

        // 2. Target 径向刻度
        if let tp = targetPercent, tp > 0 {
            let deg = a0 + sweep * min(max(tp, 0), 100) / 100
            ctx.setStrokeColor(AppTheme.pal.textTertiary.cgColor)
            ctx.setLineWidth(1.6)
            ctx.move(to: point(deg, r - th / 2))
            ctx.addLine(to: point(deg, r + th / 2))
            ctx.strokePath()
        }

        // 3. Value 弧（带圆帽）
        let pct = min(max(percent, 0), 100)
        if pct > 0.5 {
            let deg1 = a0 + sweep * pct / 100
            ctx.setStrokeColor(accent.cgColor)
            ctx.setLineWidth(th)
            ctx.addPath(arcPath(from: a0, to: deg1, r: r))
            ctx.strokePath()
            ctx.setFillColor(accent.cgColor)
            for deg in [a0, deg1] {
                let dot = point(deg, r)
                ctx.addEllipse(in: CGRect(x: dot.x - th / 2, y: dot.y - th / 2, width: th, height: th))
                ctx.fillPath()
            }
        }

        // 4. 中央读值
        let par = NSMutableParagraphStyle()
        par.alignment = .center
        let cy = bounds.midY

        if let (label, note) = stopped {
            let labelAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 15.5, weight: .regular),
                .foregroundColor: AppTheme.pal.textSecondary,
                .paragraphStyle: par,
            ]
            let noteAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .regular),
                .foregroundColor: AppTheme.pal.textTertiary,
                .paragraphStyle: par,
            ]
            drawCentered(label, cy: cy - 4, height: 22, attrs: labelAttrs)
            drawCentered(note, cy: cy + 15, height: 14, attrs: noteAttrs)
        } else {
            let bigAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.monospacedSystemFont(ofSize: 33, weight: .regular),
                .foregroundColor: AppTheme.pal.text,
                .paragraphStyle: par,
            ]
            let microAttrs: [NSAttributedString.Key: Any] = [
                .font: NSFont.systemFont(ofSize: 10, weight: .regular),
                .foregroundColor: AppTheme.pal.textTertiary,
                .paragraphStyle: par,
            ]
            drawCentered(valueText, cy: cy - 2, height: 42, attrs: bigAttrs)
            drawCentered(unitText, cy: cy + 19, height: 14, attrs: microAttrs)
        }
    }

    /// 以 (midX, cy) 为中心垂直居中绘制一段文本。
    private func drawCentered(_ text: String, cy: CGFloat, height: CGFloat, attrs: [NSAttributedString.Key: Any]) {
        let rect = NSRect(x: 0, y: cy - height / 2, width: bounds.width, height: height)
        (text as NSString).draw(in: rect, withAttributes: attrs)
    }
}
