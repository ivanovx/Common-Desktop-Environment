import CDEGeometry
import DtCreateCore
import Foundation
import MotifControls
import MotifGraphics

/// The window of Create Action (CreateActionAppShell.c, ca_aux.c).
final class CreateWindow: FormWindow {
    private unowned let app: CreateApp
    private static let width = 600, margin = 14
    private let nameField: FormField, command: FormTextArea, help: FormTextArea
    private let windowType: FormOptionMenu
    private let expertButton: FormButton
    private var well: IconWell!
    // "Advanced": the prompt, the datatypes and what can be dropped.
    private let promptLabel: FormLabel, prompt: FormField
    private let datatypeLabel: FormLabel, datatypeList: FormList
    private let datatypeButtons: [FormButton]
    private let dropLabel: FormLabel, drop: FormRadioGroup
    private var datatypes: [Datatype] = []
    private var isExpert = false
    /// What was saved or opened last, to see whether there are changes.
    private var saved = ActionDefinition()
    /// The definition file that was opened.
    private(set) var openedFile: String?

    private static let basicHeight = 486, expertHeight = 770

    init(_ app: CreateApp) {
        self.app = app
        let width = Self.width, margin = Self.margin, inner = width - 2 * margin
        nameField = FormField(PixelRect(x: margin, y: 54, width: inner, height: 26))
        command = FormTextArea(PixelRect(x: margin, y: 228, width: inner, height: 58))
        help = FormTextArea(PixelRect(x: margin, y: 314, width: inner, height: 70))
        windowType = FormOptionMenu(PixelRect(x: 140, y: 396, width: 250, height: 26), WindowType.allCases.map(\.label))
        expertButton = FormButton(PixelRect(x: width - margin - 110, y: 396, width: 110, height: 26), "Advanced") {}
        let top = 446
        promptLabel = FormLabel(PixelRect(x: margin, y: top, width: inner, height: 18), "When Action Opens, Ask Users for:")
        prompt = FormField(PixelRect(x: margin, y: top + 20, width: inner, height: 26))
        datatypeLabel = FormLabel(PixelRect(x: margin, y: top + 58, width: inner, height: 18), "Datatypes That Use This Action:")
        datatypeList = FormList(PixelRect(x: margin, y: top + 78, width: inner - 110, height: 130), [])
        datatypeButtons = ["Add...", "Delete", "Edit..."].enumerated().map { index, label in
            FormButton(PixelRect(x: width - margin - 96, y: top + 78 + index * 34, width: 96, height: 26), label) {}
        }
        dropLabel = FormLabel(PixelRect(x: margin, y: top + 220, width: 170, height: 18), "Dropable Datatypes:")
        drop = FormRadioGroup(x: 190, y: top + 218, width: inner - 180, ["All Datatypes", "Only Above List"], selected: 0, vertical: false)
        super.init(app.forms, title: "Create Action", width: width, height: Self.basicHeight)

        add(FormMenuBar(width: width, [
            ("File", { [unowned self] in [
                FormMenuItem("Open...", shortcut: "Ctrl+O") { [unowned self] in askToSave(then: chooseFile) },
                FormMenuItem("New", shortcut: "Ctrl+N") { [unowned self] in askToSave { [unowned self] in load(ActionDefinition(), file: nil) } },
                FormMenuItem("Save", shortcut: "Ctrl+S") { [unowned self] in save() },
                .separator,
                FormMenuItem("Exit") { [unowned self] in exit() },
            ] }),
            ("Help", { [unowned self] in [
                FormMenuItem("About Create Action") { [unowned self] in
                    MessageForm(app.forms, owner: self, title: "Create Action",
                                text: "Create Action\n\nMakes an action and its datatypes for the desktop:\n"
                                    + "~/.dt/types/<name>.dt, ~/<name> and ~/.dt/icons.")
                },
            ] }),
        ]))
        add(FormLabel(PixelRect(x: margin, y: 34, width: inner, height: 18), "Action Name (Icon Label):"))
        add(nameField)
        add(FormLabel(PixelRect(x: margin, y: 90, width: inner, height: 18), "Action Icons:"))
        well = IconWell(self, shelf: app.shelf, x: margin, y: 110, width: 300, sizes: [48, 32, 16], icon: ActionDefinition.defaultIcon,
                        find: { [unowned self] in
                            IconChooser(app.forms, owner: self, shelf: app.shelf, current: well.icon) { [unowned self] in well.icon = $0 }
                        }, edit: { [unowned self] in app.editIcon(well.icon, owner: self) })
        add(FormLabel(PixelRect(x: margin, y: 208, width: inner, height: 18), "Command When Action Is Opened (Double-clicked):"))
        add(command)
        add(FormLabel(PixelRect(x: margin, y: 294, width: inner, height: 18), "Help Text For Action Icon:"))
        add(help)
        add(FormLabel(PixelRect(x: margin, y: 400, width: 126, height: 18), "Window Type:"))
        add(windowType)
        add(expertButton)
        expertButton.action = { [unowned self] in setExpert(!isExpert) }
        for control: FormControl in [promptLabel, prompt, datatypeLabel, datatypeList, dropLabel, drop] + datatypeButtons {
            add(control)
            control.isHidden = true
        }
        datatypeButtons[0].action = { [unowned self] in editDatatype(nil) }
        datatypeButtons[1].action = { [unowned self] in deleteDatatype() }
        datatypeButtons[2].action = { [unowned self] in
            guard let index = datatypeList.selected.first else {
                MessageForm(app.forms, owner: self, title: "Create Action - Error",
                            text: "You have not selected a Datatype from the\n'Datatypes That Use This Action' list.\n"
                                + "Please select the Datatype you would like to Edit.")
                return
            }
            editDatatype(index)
        }
        datatypeList.onActivate = { [unowned self] in editDatatype($0) }
        cancelAction = { [unowned self] in exit() }
        saveAction = {} // The session needs no state but the file (see main.swift).
    }

    // MARK: the action

    /// The action as the fields show it (`readCAFromGUI`).
    var action: ActionDefinition {
        var action = ActionDefinition()
        action.name = nameField.text.trimmingCharacters(in: .whitespaces)
        action.icon = well.icon
        action.command = command.text.trimmingCharacters(in: .whitespacesAndNewlines)
        action.help = help.text.trimmingCharacters(in: .whitespacesAndNewlines)
        action.prompt = prompt.text.trimmingCharacters(in: .whitespaces)
        action.windowType = WindowType.allCases[windowType.selected]
        action.datatypes = datatypes
        action.onlyListedDatatypes = drop.selected == 1
        return action
    }

    /// `writeCAToGUI`.
    func load(_ action: ActionDefinition, file: String?) {
        nameField.text = action.name
        well.icon = action.icon
        command.text = action.command
        help.text = action.help
        prompt.text = action.prompt
        windowType.selected = WindowType.allCases.firstIndex(of: action.windowType) ?? 0
        datatypes = action.datatypes
        drop.selected = action.onlyListedDatatypes ? 1 : 0
        refreshDatatypes()
        saved = self.action
        openedFile = file
        if !action.prompt.isEmpty || !action.datatypes.isEmpty { setExpert(true) }
        rename(file.map { "Create Action - " + ($0 as NSString).lastPathComponent } ?? "Create Action")
        focus(on: nameField)
    }

    var hasChanges: Bool { action != saved }

    private func setExpert(_ on: Bool) {
        isExpert = on
        expertButton.label = on ? "Basic" : "Advanced"
        for control: FormControl in [promptLabel, prompt, datatypeLabel, datatypeList, dropLabel, drop] + datatypeButtons {
            control.isHidden = !on
        }
        let height = on ? Self.expertHeight : Self.basicHeight
        resize(width: Self.width, height: height)
        // The taller window stays on the screen.
        if isShown, position.y + height + 30 > context.screenHeight {
            place(x: position.x, y: max(0, context.screenHeight - height - 30))
        }
    }

    private func refreshDatatypes() {
        datatypeList.replace(datatypes.map(\.name), selected: [])
    }

    // MARK: datatypes

    /// `activateCB_add_filetype`, `activateCB_edit_filetype`.
    private func editDatatype(_ index: Int?) {
        let current = action
        if index == nil, let problem = Validation.check(current) {
            // A datatype needs the name and the command of the action.
            MessageForm(app.forms, owner: self, title: "Create Action - Error", text: problem.message)
            return
        }
        let datatype = index.map { datatypes[$0] } ?? Datatype(name: Self.uniqueName(current.nextDatatypeName.replacingOccurrences(of: " ", with: "_"),
                                                                                       datatypes.map(\.name)))
        let others = datatypes.enumerated().filter { $0.offset != index }.map(\.element.name)
        var slot = index
        DatatypeWindow(app, owner: self, datatype: datatype, isNew: index == nil, openCommand: current.command, others: others) { [weak self] edited in
            guard let self else { return }
            if let slot, datatypes.indices.contains(slot) {
                datatypes[slot] = edited
            } else {
                datatypes.append(edited)
                slot = datatypes.count - 1
            }
            refreshDatatypes()
        }
    }

    static func uniqueName(_ name: String, _ taken: [String]) -> String {
        var candidate = name, number = 2
        while taken.contains(candidate) {
            candidate = name + "_\(number)"
            number += 1
        }
        return candidate
    }

    private func deleteDatatype() {
        guard let index = datatypeList.selected.first, datatypes.indices.contains(index) else {
            MessageForm(app.forms, owner: self, title: "Create Action - Error",
                        text: "You have not selected a Datatype from the\n'Datatypes That Use This Action' list.\n"
                            + "Please select the Datatype you would like to Delete.")
            return
        }
        datatypes.remove(at: index)
        refreshDatatypes()
    }

    // MARK: files

    private func chooseFile() {
        FileSelectionForm(app.forms, owner: self, title: "Create Action - Open", filter: app.store.typesDirectory + "/*.dt") { [unowned self] path in
            app.open(path, in: self)
        }
    }

    /// `activateCB_CA_MB_FileSave`.
    func save(then next: @escaping () -> Void = {}) {
        let current = action
        if let problem = Validation.check(current) {
            MessageForm(app.forms, owner: self, title: "Create Action - Error", text: problem.message)
            return
        }
        let write = { [unowned self] in
            if app.write(current, owner: self) {
                saved = current
                openedFile = app.store.definitionPath(current)
                next()
            }
        }
        // Another action of this name is replaced only when the user says so.
        let paths = [app.store.definitionPath(current), app.store.actionPath(current)]
        let isOwnFile = openedFile.map { ($0 as NSString).standardizingPath == (paths[0] as NSString).standardizingPath } ?? false
        if !isOwnFile, paths.contains(where: { FileManager.default.fileExists(atPath: $0) }) {
            MessageForm(app.forms, owner: self, title: "Create Action - Question",
                        text: "An action and datatype definition file already exists\nwith this Action Name.\n"
                            + "You can cancel the Save and change your Action Name\nor you can overwrite the existing definition file.\n"
                            + "Do you wish to overwrite the existing definition file?",
                        buttons: ["Overwrite", "Cancel"]) { if $0 == 0 { write() } }
        } else {
            write()
        }
    }

    /// Asks about unsaved work, then goes on.
    private func askToSave(then next: @escaping () -> Void) {
        guard hasChanges else { return next() }
        MessageForm(app.forms, owner: self, title: "Create Action - Question",
                    text: "The current changes have not been saved.\nDo you want to save these changes first?",
                    buttons: ["Save", "Don't Save", "Cancel"]) { [unowned self] answer in
            switch answer {
            case 0: save(then: next)
            case 1: next()
            default: break
            }
        }
    }

    /// `activateCB_FileQuit`.
    func exit() {
        guard hasChanges else { return app.quit() }
        MessageForm(app.forms, owner: self, title: "Create Action - Question",
                    text: "These changes have not been saved.\nDo you wish to save these changes before you Exit?",
                    buttons: ["Save", "Don't Save", "Cancel"]) { [unowned self] answer in
            switch answer {
            case 0: save { [unowned self] in app.quit() }
            case 1: app.quit()
            default: break
            }
        }
    }
}
