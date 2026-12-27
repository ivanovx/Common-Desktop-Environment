import CDEGeometry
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
