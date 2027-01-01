import CCairo
import EDSGeometry
import DtTaskCore
import MotifControls
import MotifGraphics

/// Four bars: processors, memory, swap, graphics card.
final class UsageMeters: FormControl {
    static let height = 62
    var usage: SystemUsage? { didSet { if usage != oldValue { redraw() } } }

    private struct Meter {
        var title: String, percent: Double?, detail: String
    }

    override func draw(_ context: OpaquePointer, focused: Bool) {
        let style = ControlStyle.standard, meters = meters, gap = 14
        let width = (frame.width - gap * (meters.count - 1)) / meters.count
        for (index, meter) in meters.enumerated() {
            let x = frame.x + index * (width + gap)
            Controls.label(context, meter.title, x: Double(x), y: Double(frame.y + 13), size: 12, bold: true)
            if let percent = meter.percent {
                let text = "\(Int(percent.rounded())) %"
                Controls.label(context, text, x: Double(x + width) - TextLayout.width(text, size: 12, bold: true),
                               y: Double(frame.y + 13), size: 12, bold: true)
            }
            let bar = PixelRect(x: x, y: frame.y + 20, width: width, height: 16)
            CairoDrawing.fill(context, bar, style.fieldBorder)
            CairoDrawing.fill(context, bar.insetBy(1, 1), style.fieldFill)
            let used = Int((Double(width - 4) * (meter.percent ?? 0) / 100).rounded())
            if used > 0 {
                CairoDrawing.fill(context, PixelRect(x: x + 2, y: bar.y + 2, width: used, height: 12), style.menuSelection)
            }
            Controls.label(context, TextLayout.fit(meter.detail, width: width, size: 11), x: Double(x), y: Double(frame.y + 51),
                           size: 11, color: meter.percent == nil ? style.disabledText : style.text)
        }
    }

    private var meters: [Meter] {
        guard let usage else { return ["CPU", "RAM", "Swap", "GPU"].map { Meter(title: $0, percent: nil, detail: "Measuring…") } }
        return [
            Meter(title: "CPU", percent: usage.cpu, detail: usage.cpu == nil ? "Measuring…" : "of all processors"),
            meter("RAM", usage.memory, none: "Not available"),
            meter("Swap", usage.swap, none: "No swap"),
            graphics(usage.graphics),
        ]
    }

    private func meter(_ title: String, _ amount: UsedAmount?, none: String) -> Meter {
        guard let amount, amount.total > 0 else { return Meter(title: title, percent: nil, detail: none) }
        return Meter(title: title, percent: amount.percent, detail: Self.text(amount))
    }

    /// The busiest card, when there are more.
    private func graphics(_ cards: [GraphicsUsage]) -> Meter {
        guard let card = cards.max(by: { $0.percent < $1.percent }) else {
            return Meter(title: "GPU", percent: nil, detail: "Not available")
        }
        return Meter(title: "GPU", percent: card.percent, detail: ([card.name] + (card.memory.map { [Self.text($0)] } ?? [])).joined(separator: ", "))
    }

    private static func text(_ amount: UsedAmount) -> String {
        "\(SizeText.format(amount.used)) of \(SizeText.format(amount.total))"
    }
}
