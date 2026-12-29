import DtCreateCore
import DtSvcCore
import Foundation
import MotifControls
import MotifDtSvc

final class CreateApp: DesktopProgram {
    private(set) var shelf: IconShelf!
    private(set) var store: ActionStore!
    private var window: CreateWindow?

    func start(file: String?) {
        let home = environment["HOME"] ?? NSHomeDirectory()
        let directories = IconFiles.directories(searchPath: environment["XMICONSEARCHPATH"], defaults: [
            home + "/.dt/icons", CDEPaths.configuration + "/appconfig/icons/C", CDEPaths.installation + "/appconfig/icons/C",
        ])
        shelf = IconShelf(directories: directories, deliver: { [mailbox] in mailbox.post($0) })
        store = ActionStore(home: home, iconDirectories: shelf.folders)
        let window = CreateWindow(self)
        self.window = window
        window.load(ActionDefinition(), file: nil)
        // The session manager starts the program again with the same file.
        setCommand(CommandLine.arguments, of: window)
        window.show()
        if let file { open(file, in: window) }
        run()
    }

    /// `OpenDefinitionFile`: a file changed by hand is opened only when the user wants it.
    func open(_ path: String, in window: CreateWindow) {
        guard let text = try? String(contentsOfFile: path, encoding: .utf8) else {
            return error("Could not open the following file:\n   " + path, owner: window)
        }
        do {
            window.load(try DefinitionFile.read(text), file: path)
        } catch DefinitionFile.ReadError.altered {
            MessageForm(forms, owner: window, title: "Create Action - Question",
                        text: DefinitionFile.ReadError.altered.message + "\n\nOpen it anyway? Saving it replaces the changes.",
                        buttons: ["Open", "Cancel"]) { [unowned self] answer in
                guard answer == 0 else { return }
                do { window.load(try DefinitionFile.read(text, acceptsChanges: true), file: path) } catch {
                    self.error("Could not parse the following file:\n   " + path, owner: window)
                }
            }
        } catch let failure as DefinitionFile.ReadError {
            error(failure == .unreadable ? "Could not parse the following file:\n   " + path : failure.message, owner: window)
        } catch {
            self.error("Could not load the following file:\n   " + path, owner: window)
        }
    }

    /// `CreateFiles`: the files, then the database is read again.
    func write(_ action: ActionDefinition, owner: FormWindow) -> Bool {
        do {
            try store.save(action)
        } catch let failure as ActionStore.SaveError {
            error(failure.message, owner: owner)
            return false
        } catch {
            self.error(error.localizedDescription, owner: owner)
            return false
        }
        actions.invoke("ReloadActions")
        MessageForm(forms, owner: owner, title: "Create Action - Confirmation",
                    text: "The new action\n\n   \(action.name)\n\nhas been placed in your home folder.")
        return true
    }

    /// "Edit Icon...": the icon editor with the file of the icon.
    func editIcon(_ icon: String, owner: FormWindow) {
        guard let file = shelf.file(of: icon) else { return error("Could not find the icon \(icon).", owner: owner) }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")
        process.arguments = ["dticon", "-f", file]
        do { try process.run() } catch { self.error("Could not start the Icon Editor.", owner: owner) }
    }

    private func error(_ text: String, owner: FormWindow) {
        MessageForm(forms, owner: owner, title: "Create Action - Error", text: text)
    }
}
