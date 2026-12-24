import DtCreateCore
import Foundation
import MotifControls
import MotifGraphics

/// "Add Datatype" and "Edit Datatype" (AddFiletype.c, af_aux.c).
final class DatatypeWindow: FormWindow {
    private var datatype: Datatype
    private let nameField: FormField, characteristics: FormTextArea, help: FormTextArea, print: FormField
    private var well: IconWell!
    private var retained: DatatypeWindow?

    /// `others`: the names of the other datatypes; `done` gets the datatype after OK or Apply.
    init(_ app: CreateApp, owner: FormWindow, datatype: Datatype, isNew: Bool, openCommand: String, others: [String],
         done: @escaping (Datatype) -> Void) {
        self.datatype = datatype
        let width = 540, margin = 14, inner = width - 2 * margin
        nameField = FormField(PixelRect(x: margin, y: 32, width: inner, height: 26), datatype.name)
        characteristics = FormTextArea(PixelRect(x: margin, y: 88, width: inner - 106, height: 62), "", editable: false)
        help = FormTextArea(PixelRect(x: margin, y: 178, width: inner, height: 62), datatype.help)
        print = FormField(PixelRect(x: margin, y: 456, width: inner, height: 26), datatype.printCommand)
        super.init(app.forms, title: isNew ? "Create Action - Add Datatype" : "Create Action - Edit Datatype", width: width, height: 540, owner: owner)
        add(FormLabel(PixelRect(x: margin, y: 12, width: inner, height: 18), "Name of Datatype Family:"))
        add(nameField)
        add(FormLabel(PixelRect(x: margin, y: 68, width: inner, height: 18), "Identifying Characteristics:"))
        add(characteristics)
        add(FormButton(PixelRect(x: width - margin - 92, y: 88, width: 92, height: 25), "Edit...") { [unowned self] in
            CharacteristicsWindow(app.forms, owner: self, datatype: self.datatype) { [unowned self] edited in
                self.datatype.pattern = edited.pattern
                self.datatype.permissions = edited.permissions
                self.datatype.contents = edited.contents
                self.datatype.contentType = edited.contentType
                self.datatype.contentStart = edited.contentStart
                showCharacteristics()
            }
        })
        add(FormLabel(PixelRect(x: margin, y: 158, width: inner, height: 18), "Help Text for this Datatype Icon:"))
        add(help)
        add(FormLabel(PixelRect(x: margin, y: 250, width: inner, height: 18), "Datatype Icons:"))
        well = IconWell(self, shelf: app.shelf, x: margin, y: 270, width: 260, sizes: [32, 16], icon: datatype.icon, find: { [unowned self] in
            IconChooser(app.forms, owner: self, shelf: app.shelf, current: well.icon) { [unowned self] in well.icon = $0 }
        }, edit: { [unowned self] in app.editIcon(well.icon, owner: self) })
        add(FormGroup(PixelRect(x: margin, y: 376, width: inner, height: 116), "Commands"))
        add(FormLabel(PixelRect(x: margin + 10, y: 392, width: inner - 20, height: 18), "Command to Open this Datatype:"))
        add(FormLabel(PixelRect(x: margin + 24, y: 412, width: inner - 34, height: 18), openCommand, bold: true))
        add(FormLabel(PixelRect(x: margin + 10, y: 436, width: inner - 20, height: 18), "Command to Print this Datatype:"))
        print.frame = PixelRect(x: margin + 10, y: 456, width: inner - 20, height: 26)
        add(print)

        let apply = { [unowned self] () -> Bool in
            var edited = self.datatype
            edited.name = nameField.text.trimmingCharacters(in: .whitespaces)
            edited.help = help.text
            edited.printCommand = print.text.trimmingCharacters(in: .whitespaces)
            edited.icon = well.icon
            var problem = Validation.check(edited, others: others)
            if problem == nil, characteristics.text.isEmpty { problem = .missingCharacteristics }
            if let problem {
                MessageForm(app.forms, owner: self, title: "Create Action - Error", text: problem.message)
                return false
            }
            self.datatype = edited
            done(edited)
            return true
        }
        let buttons = ["OK", "Apply", "Cancel"], gap = (width - 3 * 92) / 4
        for (index, label) in buttons.enumerated() {
            add(FormButton(PixelRect(x: gap + index * (92 + gap), y: surface.height - 40, width: 92, height: 25), label) { [unowned self] in
                switch index {
                case 0: if apply() { close() }
                case 1: _ = apply()
                default: close()
                }
            })
        }
        cancelAction = { [unowned self] in close() }
        // A new datatype starts with its characteristics unset.
        if !isNew { showCharacteristics() }
        place(x: owner.position.x + 40, y: owner.position.y + 20)
        show()
        focus(on: nameField)
        retained = self
    }

    private func showCharacteristics() { characteristics.text = datatype.characteristics }

    private func close() {
        hide()
        cancelAction = {}
        surface.destroy()
        retained = nil
    }
}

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
