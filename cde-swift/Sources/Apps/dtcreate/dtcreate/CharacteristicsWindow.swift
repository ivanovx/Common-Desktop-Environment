import CDEGeometry
import DtCreateCore
import Foundation
import MotifControls
import MotifGraphics

/// "Identifying Characteristics" (FileCharacteristics.c).
final class CharacteristicsWindow: FormWindow {
    private var retained: CharacteristicsWindow?

    init(_ context: FormContext, owner: FormWindow, datatype: Datatype, done: @escaping (Datatype) -> Void) {
        let width = 500, margin = 14, column = 180
        super.init(context, title: "Create Action - Identifying Characteristics", width: width, height: 470, owner: owner)
        add(FormLabel(PixelRect(x: margin, y: 14, width: 100, height: 18), "Include All"))
        let kind = add(FormRadioGroup(x: 120, y: 12, width: 220, ["Files", "Folders"], selected: datatype.permissions.isFolder ? 1 : 0,
                                      vertical: false))
        add(FormLabel(PixelRect(x: margin, y: 44, width: 300, height: 18), "That Match the Following:"))

        let usesName = add(FormCheckBox(PixelRect(x: margin, y: 74, width: column - margin, height: 22), "Name Pattern:",
                                        isOn: !datatype.pattern.isEmpty))
        let pattern = add(FormField(PixelRect(x: column, y: 72, width: width - column - margin, height: 26), datatype.pattern))

        let usesPermissions = add(FormCheckBox(PixelRect(x: margin, y: 110, width: 300, height: 22), "Permission Pattern:",
                                               isOn: datatype.permissions.checksPermissions))
        var permissionRadios: [FormRadioGroup] = []
        for (row, (title, value)) in [("Read:", datatype.permissions.read), ("Write:", datatype.permissions.write),
                                      ("Execute:", datatype.permissions.execute)].enumerated() {
            add(FormLabel(PixelRect(x: margin + 30, y: 138 + row * 26, width: column - margin - 30, height: 18), title))
            let selected = value == .on ? 0 : value == .off ? 1 : 2
            permissionRadios.append(add(FormRadioGroup(x: column, y: 136 + row * 26, width: width - column - margin,
                                                       ["On", "Off", "Either"], selected: selected, vertical: false)))
        }

        let usesContents = add(FormCheckBox(PixelRect(x: margin, y: 226, width: 300, height: 22), "Contents:", isOn: !datatype.contents.isEmpty))
        add(FormLabel(PixelRect(x: margin + 30, y: 258, width: column, height: 18), "Pattern:"))
        let contents = add(FormField(PixelRect(x: column, y: 254, width: width - column - margin, height: 26), datatype.contents))
        add(FormLabel(PixelRect(x: margin + 30, y: 292, width: column, height: 18), "Type:"))
        let type = add(FormRadioGroup(x: column, y: 290, width: width - column - margin, ContentType.allCases.map(\.label),
                                      selected: ContentType.allCases.firstIndex(of: datatype.contentType) ?? 0))
        add(FormLabel(PixelRect(x: margin + 30, y: 388, width: column, height: 18), "Start Byte:"))
        let start = add(FormField(PixelRect(x: column, y: 384, width: 90, height: 26), "\(datatype.contentStart)"))

        // Only the chosen characteristics can be edited (`CalculateAND`).
        let enable = {
            pattern.isEnabled = usesName.isOn
            permissionRadios.forEach { $0.isEnabled = usesPermissions.isOn }
            [contents, start].forEach { $0.isEnabled = usesContents.isOn }
            type.isEnabled = usesContents.isOn
        }
        [usesName, usesPermissions, usesContents].forEach { $0.onChange = enable }
        enable()

        let ok = { [unowned self] in
            if let problem = Validation.checkCharacteristics(usesName: usesName.isOn, pattern: pattern.text, usesPermissions: usesPermissions.isOn,
                                                             usesContents: usesContents.isOn, contents: contents.text) {
                MessageForm(context, owner: self, title: "Create Action - Error", text: problem.message)
                return
            }
            var edited = datatype
            edited.pattern = usesName.isOn ? pattern.text.trimmingCharacters(in: .whitespaces) : ""
            let values: [Permission] = [.on, .off, .either]
            edited.permissions = PermissionPattern(isFolder: kind.selected == 1, checksPermissions: usesPermissions.isOn,
                                                   read: values[permissionRadios[0].selected], write: values[permissionRadios[1].selected],
                                                   execute: values[permissionRadios[2].selected])
            if !usesPermissions.isOn { (edited.permissions.read, edited.permissions.write, edited.permissions.execute) = (.either, .either, .either) }
            edited.contents = usesContents.isOn ? contents.text.trimmingCharacters(in: .whitespaces) : ""
            edited.contentType = ContentType.allCases[type.selected]
            edited.contentStart = usesContents.isOn ? Int(start.text.trimmingCharacters(in: .whitespaces)) ?? 0 : 0
            close()
            done(edited)
        }
        let clear = {
            kind.selected = 0
            usesName.isOn = false
            usesPermissions.isOn = false
            usesContents.isOn = false
            pattern.text = ""
            contents.text = ""
            start.text = "0"
            type.selected = 0
            permissionRadios.forEach { $0.selected = 2 }
            enable()
        }
        let gap = (width - 3 * 92) / 4
        for (index, (label, action)) in [("OK", ok), ("Clear", clear), ("Cancel", { [unowned self] in close() })].enumerated() {
            add(FormButton(PixelRect(x: gap + index * (92 + gap), y: surface.height - 40, width: 92, height: 25), label, action: action))
        }
        defaultAction = ok
        cancelAction = { [unowned self] in close() }
        place(x: owner.position.x + 30, y: owner.position.y + 30)
        show()
        retained = self
    }

    private func close() {
        hide()
        (defaultAction, cancelAction) = ({}, {})
        surface.destroy()
        retained = nil
    }
}
