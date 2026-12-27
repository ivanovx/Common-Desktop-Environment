import CDEVersion
import DtBuildCore
import Foundation

extension Builder {
    // MARK: Languages

    func merge(_ template: String, messages: String) throws -> String {
        let primary = MessageSource(try text(messages))
        return try MessageMerge.merge(try text(template), primary: primary, fallback: nil) { n in
            FileHandle.standardError.write(Data("cdeinstall: \(messages): missing message #\(n)\n".utf8))
        }
    }

    /// As in the Makefiles (`gencat $@ $^ || rm $@`): a catalog that does not
    /// compile, usually for a locale the system lacks, is left out.
    func gencat(_ catalog: String, _ messages: String, lang: String) throws {
        try makeDirectory((catalog as NSString).deletingLastPathComponent)
        try? fm.removeItem(atPath: catalog)
        let status = try run(["gencat", catalog, messages], env: ["LANG": lang, "LC_ALL": lang])
        if status != 0 {
            try? fm.removeItem(atPath: catalog)
            warn("gencat \(messages) failed; \((catalog as NSString).lastPathComponent) left out")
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

    var locales: [String] {
        let dir = src("cde/programs/localized")
        let all = files(in: dir).filter { $0.contains(".") && fm.fileExists(atPath: dir + "/" + $0 + "/app-defaults") }
        let wanted = o.allLanguages ? all : o.languages
        for name in wanted where !all.contains(name) {
            FileHandle.standardError.write(Data("cdeinstall: no translations for \(name)\n".utf8))
        }
        return ["C"] + wanted.filter { all.contains($0) && $0 != "C" }
    }

    func stageLocale(_ lang: String) throws {
        let here = src("cde/programs/localized/" + lang)
        let session = gen + "/session-files"
        let out = gen + "/" + lang
        try makeDirectory(out)
        func origin(_ name: String) -> String {
            name.hasPrefix("gen:") ? session + "/" + name.dropFirst(4) : src(name)
        }

        // Message catalogs
        if lang == "C" {
            for (name, file) in catalogs {
                try gencat(stage.path(l.data + "/lib/nls/msg/C/\(name).cat"), origin(file), lang: "C")
            }
        } else {
            for name in files(in: here + "/msg") where name.hasSuffix(".msg") {
                try gencat(stage.path(l.data + "/lib/nls/msg/\(lang)/" + name.dropLast(4) + ".cat"),
                           here + "/msg/" + name, lang: lang)
            }
        }

        // app-defaults
        for (name, from) in appDefaults where fm.fileExists(atPath: here + "/app-defaults/\(name).tmsg") {
            if let text = merged(origin(from), messages: here + "/app-defaults/\(name).tmsg") { try stage.write(text, to: l.data + "/app-defaults/\(lang)/\(name)") }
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

        if lang == "C" {
            try stage.link(l.data + "/app-defaults/en_US.UTF-8", to: "C")
            try stage.link(l.data + "/appconfig/appmanager/en_US.UTF-8", to: "C")
            try stage.link(l.config + "/en_US.UTF-8", to: "C")
            try stage.link(l.data + "/lib/nls/msg/en_US.UTF-8", to: "C")
            try stage.link(l.data + "/share/palettes/desc.en_US.UTF-8", to: "desc.C")
            try stage.link(l.data + "/appconfig/types/en_US.UTF-8", to: "C")
        }
    }
}
