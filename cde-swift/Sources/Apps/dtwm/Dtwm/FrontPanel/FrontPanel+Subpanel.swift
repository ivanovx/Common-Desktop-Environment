import CCairo
import CDEGeometry
import CX11
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifX11
import DtPanelCore
import DtwmCore
import Foundation
import MotifTheme

extension FrontPanel {
    func showSubpanel(_ controls: [ControlSpec], anchorX: Int) {
        guard !controls.isEmpty else { return }
        closeSubpanel()
        let rowHeight = 32
        popupWidth = 196
        popupHeight = min(controls.count, max(1, DisplayScale.screenHeight(display, screen) / rowHeight - 2))
            * rowHeight + 4
        popupButtons = controls.prefix((popupHeight - 4) / rowHeight).enumerated().map { element in
            let index = element.offset
            let control = element.element
            let title = control.label
                ?? control.pushAction.flatMap { controller.label(for: $0) }
                ?? control.name
            let iconPath = control.icon.flatMap { iconPath(for: $0) }
            return Button(
                x: index * rowHeight + 2, width: rowHeight - 2,
                title: title, control: .none, active: false,
                iconPath: iconPath, subpanel: nil,
                controlSpec: control, identity: "subpanel:\(control.name)"
            )
        }
        var attributes = XSetWindowAttributes()
        attributes.override_redirect = 1
        let screenWidth = DisplayScale.screenWidth(display, screen)
        let screenHeight = DisplayScale.screenHeight(display, screen)
        let x = max(0, min(anchorX - popupWidth / 2, screenWidth - popupWidth))
        let y = max(0, screenHeight - height - popupHeight)
        popupWindow = XCreateWindow(
            display, root, Int32(DisplayScale.physical(x)), Int32(DisplayScale.physical(y)),
            UInt32(DisplayScale.physical(popupWidth)), UInt32(DisplayScale.physical(popupHeight)),
            1, 0, X11WindowClass.inputOutput, visual, 1 << 9, &attributes
        )
        XSelectInput(display, popupWindow, (1 << 2) | (1 << 15) | (1 << 17))
        XMapRaised(display, popupWindow)
        renderSubpanel()
    }

    func renderSubpanel() {
        guard popupWindow != 0, subpanelRaster.prepare(width: popupWidth, height: popupHeight) else { return }
        subpanelRaster.draw { context in drawSubpanel(context) }
        blitter.put(subpanelRaster, to: popupWindow)
    }

    private func drawSubpanel(_ context: OpaquePointer) {
        PanelControls.bar(context, PixelRect(x: 0, y: 0, width: popupWidth, height: popupHeight))
        for (index, button) in popupButtons.enumerated() {
            PanelControls.button(context, PixelRect(x: 2, y: index * 32 + 2, width: popupWidth - 4, height: 30),
                                 label: button.title, active: false, leading: 28, centered: false)
            paintIcon(button.iconPath, in: context, x: 8, y: index * 32 + 7, size: 18)
        }
    }

    func closeSubpanel() {
        if popupWindow != 0 { XDestroyWindow(display, popupWindow) }
        popupWindow = 0
        popupButtons.removeAll()
        popupWidth = 0
        popupHeight = 0
    }
}
