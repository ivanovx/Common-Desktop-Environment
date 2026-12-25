import MotifGraphics
import Foundation
#if canImport(Glibc)
import Glibc
#endif

/// What a file selection shows: the folders and the files of one directory
/// that match a pattern (the part of XmFileSelectionBox that knows no X11).
public struct FileListing: Equatable, Sendable {
    public var directory: String
    public var pattern: String
    public private(set) var folders: [String] = []
    public private(set) var files: [String] = []

    /// `filter` is "directory/pattern" as in the Filter field; a leading
    /// "~" is the home directory.
    public init(filter: String, home: String = NSHomeDirectory()) {
        var text = filter.trimmingCharacters(in: .whitespaces)
        if text == "~" || text.hasPrefix("~/") { text = home + text.dropFirst() }
        if text.isEmpty { text = FileManager.default.currentDirectoryPath + "/*" }
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: text, isDirectory: &isDirectory), isDirectory.boolValue {
            directory = text
            pattern = "*"
        } else {
            directory = (text as NSString).deletingLastPathComponent
            pattern = (text as NSString).lastPathComponent
            if directory.isEmpty { directory = "/" }
            if pattern.isEmpty { pattern = "*" }
        }
        directory = (directory as NSString).standardizingPath
        read()
    }

    public var filter: String { (directory as NSString).appendingPathComponent(pattern) }

    /// The path of `name` in this directory.
    public func path(_ name: String) -> String {
        ((directory as NSString).appendingPathComponent(name) as NSString).standardizingPath
    }

    /// The listing of the folder `name` ("..": the parent) with the same pattern.
    public func entering(_ name: String) -> FileListing {
        FileListing(filter: (path(name) as NSString).appendingPathComponent(pattern))
    }

    public static func matches(_ name: String, _ pattern: String) -> Bool {
        fnmatch(pattern, name, 0) == 0
    }

    private mutating func read() {
        let fileManager = FileManager.default
        let names = ((try? fileManager.contentsOfDirectory(atPath: directory)) ?? []).sorted()
        folders = directory == "/" ? [] : [".."]
        files = []
        for name in names where !name.hasPrefix(".") {
            var isDirectory: ObjCBool = false
            guard fileManager.fileExists(atPath: path(name), isDirectory: &isDirectory) else { continue }
            if isDirectory.boolValue {
                folders.append(name)
            } else if Self.matches(name, pattern) {
                files.append(name)
            }
        }
    }
}

/// The dialog that asks for a file: Filter, Folders, Files, Selection,
/// and OK, Filter, Cancel (XmFileSelectionDialog).
public final class FileSelectionForm: FormWindow {
    private var listing: FileListing
    private let filterField: FormField, selectionField: FormField
    private let folderList: FormList, fileList: FormList
    private let chosen: (String) -> Void

    /// `chosen` gets the full path of the file; the dialog then goes away.
    public init(_ context: FormContext, owner: FormWindow?, title: String, filter: String, selection: String = "",
                chosen: @escaping (String) -> Void) {
        listing = FileListing(filter: filter)
        self.chosen = chosen
        let width = 480, height = 430, half = (width - 42) / 2
        filterField = FormField(PixelRect(x: 14, y: 32, width: width - 28, height: 26), listing.filter)
        folderList = FormList(PixelRect(x: 14, y: 88, width: half, height: 200), [])
        fileList = FormList(PixelRect(x: 28 + half, y: 88, width: half, height: 200), [])
        selectionField = FormField(PixelRect(x: 14, y: 318, width: width - 28, height: 26), selection)
        super.init(context, title: title, width: width, height: height, owner: owner)
        add(FormLabel(PixelRect(x: 14, y: 12, width: 200, height: 18), "Filter"))
        add(filterField)
        add(FormLabel(PixelRect(x: 14, y: 68, width: half, height: 18), "Folders"))
        add(FormLabel(PixelRect(x: 28 + half, y: 68, width: half, height: 18), "Files"))
        add(folderList)
        add(fileList)
        add(FormLabel(PixelRect(x: 14, y: 298, width: 200, height: 18), "Selection"))
        add(selectionField)
        let buttonWidth = 92, gap = (width - 3 * buttonWidth) / 4, y = height - 44
        let ok = add(FormButton(PixelRect(x: gap, y: y, width: buttonWidth, height: 25), "OK") { [unowned self] in accept() })
        add(FormButton(PixelRect(x: 2 * gap + buttonWidth, y: y, width: buttonWidth, height: 25), "Filter") { [unowned self] in
            display(FileListing(filter: filterField.text))
        })
        add(FormButton(PixelRect(x: 3 * gap + 2 * buttonWidth, y: y, width: buttonWidth, height: 25), "Cancel") { [unowned self] in close() })

        filterField.onReturn = { [unowned self] in display(FileListing(filter: filterField.text)) }
        selectionField.onReturn = { _ = ok.activate() }
        folderList.onActivate = { [unowned self] index in
            guard listing.folders.indices.contains(index) else { return }
            display(listing.entering(listing.folders[index]))
        }
        fileList.onChange = { [unowned self] index in
            guard listing.files.indices.contains(index) else { return }
            selectionField.text = listing.path(listing.files[index])
        }
        fileList.onActivate = { [unowned self] index in
            guard listing.files.indices.contains(index) else { return }
            selectionField.text = listing.path(listing.files[index])
            accept()
        }
        defaultAction = { _ = ok.activate() }
        cancelAction = { [unowned self] in close() }
        display(listing)
        if selection.isEmpty { selectionField.text = listing.directory + "/" }
        if let owner, owner.isShown {
            place(x: owner.position.x + (owner.surface.width - width) / 2, y: owner.position.y + 40)
        }
        show()
        focus(on: selectionField)
        retained = self
    }

    /// The dialog lives until it is answered.
    private var retained: FileSelectionForm?

    private func display(_ listing: FileListing) {
        self.listing = listing
        filterField.text = listing.filter
        folderList.replace(listing.folders, selected: [])
        fileList.replace(listing.files, selected: [])
    }

    private func accept() {
        let text = selectionField.text.trimmingCharacters(in: .whitespaces)
        var isDirectory: ObjCBool = false
        if FileManager.default.fileExists(atPath: text, isDirectory: &isDirectory), isDirectory.boolValue {
            display(FileListing(filter: (text as NSString).appendingPathComponent(listing.pattern)))
            return
        }
        guard !text.isEmpty else { return }
        let path = text.hasPrefix("/") ? text : listing.path(text), chosen = chosen
        close()
        chosen(path)
    }

    private func close() {
        hide()
        (defaultAction, cancelAction) = ({}, {})
        surface.destroy()
        retained = nil // The caller still holds this dialog until it returns.
    }
}
