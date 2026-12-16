import Foundation

public struct PadMessage: Equatable, Sendable {
    public enum Severity: Sendable { case warning, error }
    public var text: String
    public var severity: Severity
}

public enum CloseDecision: Equatable, Sendable {
    case close
    /// Има незаписани промени – потребителят трябва да реши (Save / Don't save / Cancel).
    case askUser
    /// Автоматичният запис (saveOnClose) е неуспешен – прозорецът остава отворен.
    case stay(String)
}

/// Логиката на един прозорец на dtpad (fileIo.c, fileCB.c, dtpad.c): име на файл, само за четене,
/// заглавие, зареждане/запис, Include, saveOnClose, предупреждения според ресурсите.
public final class PadSession {
    public var options: PadOptions
    public let doc = TextDocument()
    public private(set) var fileName: String?
    public private(set) var pathDir = ""
    public private(set) var readOnly = false
    public private(set) var fileExists = false
    /// Записване на меките нови редове като твърди (Save диалогът при wrapToFit).
    public var saveWithNewlines = false
    /// Ширина в колони на визуалния ред при wrapToFit (задава се от UI).
    public var wrapColumns = 80
    public private(set) var messages: [PadMessage] = []

    public init(options: PadOptions = PadOptions()) {
        self.options = options
        doc.overstrike = options.overstrike
        doc.viewOnly = options.viewOnly
    }

    public func drainMessages() -> [PadMessage] { defer { messages = [] }; return messages }
    private func post(_ t: String, _ s: PadMessage.Severity) { messages.append(PadMessage(text: t, severity: s)) }

    // MARK: Заглавие и статус

    /// `ChangeMainWindowTitle`: "Text Editor - " + име или "(UNTITLED)".
    public var title: String {
        let name = fileName.flatMap { $0.isEmpty ? nil : ($0 as NSString).lastPathComponent } ?? "(UNTITLED)"
        return "Text Editor - " + name
    }

    /// `SetStatusLineMsg`.
    public var statusMessage: String {
        options.viewOnly ? "View Only" : (readOnly ? "Read Only" : "")
    }

    // MARK: Зареждане

    /// `LoadFile` без `include`: зарежда файла в документа. Връща статуса.
    @discardableResult
    public func load(_ path: String) -> LoadStatus {
        readOnly = false
        fileName = path
        let r = PadFileIO.load(path)
        var loaded = r.status.loaded
        var loadError = false

        switch r.status {
        case .ok, .nullsRemoved: break
        case .readOnlyFile:
            readOnly = true
            if options.readOnlyWarning && !options.statusLine && !options.viewOnly { post(r.status.message!, .warning) }
        case .nonexistentFile:
            if options.viewOnly { post(r.status.message!, .error) }
            else if options.missingFileWarning { post(r.status.message!, .warning) }
        default:
            post(r.status.message!, .error)
            loadError = true
        }
        if r.status == .nullsRemoved { post(r.status.message!, .warning) }

        if loaded, let t = r.text {
            doc.setContents(t)
            doc.encoding = r.encoding
            fileExists = true
        } else {
            loaded = false
            fileExists = false
            doc.setContents("")
            if loadError { fileName = nil; return r.status }
            // нов файл: запомняме директорията; имена, започващи с '-' или '*', се отхвърлят
            pathDir = (path as NSString).deletingLastPathComponent
            pathDir = pathDir.isEmpty ? "" : pathDir + "/"
            let base = (path as NSString).lastPathComponent
            if base.hasPrefix("-") || base.hasPrefix("*") { fileName = nil }
        }
        return r.status
    }

    /// Include: вмъква файла на курсора. Грешките се връщат и се публикуват като съобщения.
    @discardableResult
    public func include(_ path: String) -> LoadStatus {
        let r = PadFileIO.load(path)
        switch r.status {
        case .ok, .readOnlyFile: break
        case .nullsRemoved: post(r.status.message!, .warning)
        default: post(r.status.message!, .error)
        }
        if r.status.loaded, let t = r.text { doc.insertBlock(t) }
        return r.status
    }

    // MARK: Запис

    private var addNewlines: Bool { options.wrapToFit && saveWithNewlines }

    private func outputText() -> String {
        addNewlines ? LineLayout.textWithHardBreaks(doc, columns: wrapColumns) : doc.text
    }

    /// `FileSaveCB` без диалози: записва в текущото име.
    public func save() -> SaveStatus {
        guard let name = fileName, !name.isEmpty else { return .needsFileName }
        let st = PadFileIO.save(outputText(), to: name, overwrite: true, encoding: doc.encoding)
        if st == .ok { doc.markSaved(); fileExists = true; readOnly = false }
        else if let m = st.message { post(m, .error) }
        return st
    }

    /// `SaveAsOkCB`: ако файлът съществува и `overwrite` е false, връща `.fileExists` (UI пита).
    /// Името се сменя само ако `nameChange` е включено (-noNameChange го изключва).
    public func saveAs(_ path: String, overwrite: Bool = false) -> SaveStatus {
        let st = PadFileIO.save(outputText(), to: path, overwrite: overwrite, encoding: doc.encoding)
        if st == .ok {
            doc.markSaved()
            if options.nameChange || fileName == nil { fileName = path; fileExists = true; readOnly = false }
        } else if st != .fileExists, let m = st.message { post(m, .error) }
        return st
    }

    /// Файл > New: изчиства документа и името. Извикващият първо решава за неспасените промени.
    public func newDocument() {
        fileName = nil; fileExists = false; readOnly = false
        doc.setContents("")
    }

    // MARK: Затваряне

    /// `SaveUnsaved`/`FileExitCB`: какво да се направи при затваряне.
    public func closeDecision() -> CloseDecision {
        guard doc.modified else { return .close }
        if options.saveOnClose, let name = fileName, !name.isEmpty {
            let st = PadFileIO.save(outputText(), to: name, overwrite: true, encoding: doc.encoding)
            if st == .ok { doc.markSaved(); return .close }
            // като в C: saveOnClose се изключва, за да се наложи изричен избор
            options.saveOnClose = false
            return .stay(st.message ?? "Save failed")
        }
        return .askUser
    }

    /// Аварийно запазване на несъхранените промени в `#име#` (PanicSave). Връща пътя или nil.
    @discardableResult
    public func panicSave() -> String? {
        guard doc.modified, let path = PadFileIO.panicSavePath(for: fileName) else { return nil }
        return PadFileIO.save(outputText(), to: path, overwrite: false, encoding: doc.encoding) == .ok ? path : nil
    }
}
