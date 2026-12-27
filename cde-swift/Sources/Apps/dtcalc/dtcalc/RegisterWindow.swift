import CDEGeometry
import DtCalcCore
import Foundation
import MotifControls
import MotifGraphics

/// The memory or the financial registers (`dtcalc_initialize_rframe`).
final class RegisterWindow: FormWindow {
    private var names: [FormLabel] = [], values: [FormLabel] = []
    private let isFinancial: Bool

    init(_ context: FormContext, owner: CalcWindow, financial: Bool) {
        isFinancial = financial
        let rows = financial ? 6 : 10, width = 300
        super.init(context, title: financial ? "Financial Registers" : "Memory Registers", width: width, height: 16 + rows * 20 + 50, owner: owner)
        for row in 0..<rows {
            let y = 12 + row * 20
            names.append(add(FormLabel(PixelRect(x: 14, y: y, width: 110, height: 18), "")))
            values.append(add(FormLabel(PixelRect(x: 124, y: y, width: width - 138, height: 18), "")))
        }
        let close = add(FormButton(PixelRect(x: (width - 92) / 2, y: surface.height - 36, width: 92, height: 25), "Close") { [unowned self] in hide() })
        defaultAction = { close.activate() }
        cancelAction = { [unowned self] in hide() }
        update(owner.engine)
        if owner.isShown { place(x: owner.position.x + owner.surface.width + 12, y: owner.position.y) }
    }

    func update(_ engine: CalcEngine) {
        for (index, (name, value)) in zip(names, values).enumerated() {
            name.text = isFinancial ? CalcEngine.financialNames[index] : "Register \(index):"
            let text = isFinancial ? engine.label(ofFinancial: index) : engine.text(engine.memory[index])
            // Numbers stand at the right edge.
            let room = Double(value.frame.width) - TextLayout.width(text, size: 12)
            value.text = String(repeating: " ", count: max(0, Int(room / TextLayout.width(" ", size: 12)))) + text
        }
    }
}
