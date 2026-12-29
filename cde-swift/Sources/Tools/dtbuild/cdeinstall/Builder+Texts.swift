import CDEVersion
import DtBuildCore
import Foundation

extension Builder {
    // MARK: Texts

    func merge(_ template: String, messages: String) throws -> String {
        let primary = MessageSource(try text(messages))
        return try MessageMerge.merge(try text(template), primary: primary, fallback: nil) { n in
            FileHandle.standardError.write(Data("cdeinstall: \(messages): missing message #\(n)\n".utf8))
        }
    }

    func warn(_ text: String) {
        warnings += 1
        FileHandle.standardError.write(Data("cdeinstall: warning: \(text)\n".utf8))
    }

    /// A merged file; nil (and a warning) if the messages are broken, as the
    /// Makefiles' `merge ... || rm $@` left such files out.
    func merged(_ template: String, messages: String) -> String? {
        do { return try merge(template, messages: messages) } catch {
            warn("\(messages): \(error); \((template as NSString).lastPathComponent) left out")
            return nil
        }
    }

    /// The files with texts, in English: the interface has no other language.
    func stageTexts() throws {
        let lang = "C", here = src("cde/programs/localized/C")
        let session = gen + "/session-files"

        // The resources of dtwm; the other programs have theirs in the code.
        if let text = merged(session + "/Dtwm.defs", messages: here + "/app-defaults/Dtwm.tmsg") {
            try stage.write(text, to: l.data + "/app-defaults/\(lang)/Dtwm")
        }

        // config
        let config = here + "/config"
        for (name, from, messages) in configFiles where fm.fileExists(atPath: "\(config)/\(messages).tmsg") {
            if let text = merged(session + "/" + from, messages: "\(config)/\(messages).tmsg") { try stage.write(text, to: l.config + "/\(lang)/\(name)") }
        }
        if fm.fileExists(atPath: config + "/_common.session.tmsg") {
            for (name, from) in sessionResources {
                if let text = merged(session + "/" + from, messages: config + "/_common.session.tmsg") { try stage.write(text, to: l.config + "/\(lang)/Xresources.d/\(name)") }
            }
        }

        // palette names
        if fm.fileExists(atPath: here + "/palettes/Palettes.tmsg") {
            if let text = merged(session + "/Palettes", messages: here + "/palettes/Palettes.tmsg") { try stage.write(text, to: l.data + "/share/palettes/desc.\(lang)") }
        }

        // types and the application manager
        let types = here + "/types"
        if fm.fileExists(atPath: types + "/_common.dt.tmsg") {
            for name in localizedTypes {
                let from = gen + "/types/" + name
                guard fm.fileExists(atPath: from) else { throw Step(description: "missing type file \(name)") }
                if let text = merged(from, messages: types + "/_common.dt.tmsg") { try stage.write(text, to: l.data + "/appconfig/types/\(lang)/\(name)") }
            }
        }
        if fm.fileExists(atPath: types + "/action.tmsg") {
            if let action = merged(gen + "/types/action", messages: types + "/action.tmsg") {
            for (group, names) in appManager {
                for name in names {
                    try stage.write(action, to: l.data + "/appconfig/appmanager/\(lang)/\(group)/\(name)", mode: 0o755)
                }
            }
            }
        }

        try stage.link(l.data + "/app-defaults/en_US.UTF-8", to: "C")
        try stage.link(l.data + "/appconfig/appmanager/en_US.UTF-8", to: "C")
        try stage.link(l.config + "/en_US.UTF-8", to: "C")
        try stage.link(l.data + "/share/palettes/desc.en_US.UTF-8", to: "desc.C")
        try stage.link(l.data + "/appconfig/types/en_US.UTF-8", to: "C")
    }
}
