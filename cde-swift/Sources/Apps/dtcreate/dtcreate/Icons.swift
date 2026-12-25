import CCairo
import DtCreateCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics

/// The icons of the program, loaded off the main thread.
final class IconShelf {
    let cache: DesktopIconCache
    let directories: [String]
    private let deliver: (@escaping () -> Void) -> Void
    private var waiting: [() -> Void] = []

    init(directories: [String], deliver: @escaping (@escaping () -> Void) -> Void) {
        self.directories = directories
        self.deliver = deliver
        cache = DesktopIconCache(cdeIconDirectories: directories)
    }

    /// An icon chosen as a file is shown from the file, a name through the search path.
    func surface(_ icon: String, size: Int, loaded: @escaping () -> Void) -> OpaquePointer? {
        let key = Self.key(icon)
        if let surface = cache.surface(for: key, size: size) { return surface }
        cache.preload([key], sizes: [size], deliver: deliver, completion: loaded)
        return nil
    }

    static func key(_ icon: String) -> String {
        guard icon.hasPrefix("/") else { return icon + "|" + ActionDefinition.defaultIcon }
        let folder = (icon as NSString).deletingLastPathComponent
        let base = folder + "/" + IconFiles.baseName(icon)
        return [icon, base + ".m.pm", base + ".l.pm", base + ".svg", base + ".png"].joined(separator: "|")
    }

    /// The file of an icon, for the icon editor.
    func file(of icon: String) -> String? {
        if icon.hasPrefix("/") { return icon }
        for directory in directories {
            for suffix in [".m.pm", ".l.pm", ".t.pm", ".pm", ".m.bm", ".svg", ".png"] {
                let path = directory + "/" + icon + suffix
                if FileManager.default.fileExists(atPath: path) { return path }
            }
        }
        return nil
    }
}

/// The icon of an action or a datatype in its sizes, with "Find Set..."
/// and "Edit Icon..." under it.
final class IconWell {
    let canvas: FormCanvas
    var icon: String { didSet { canvas.redraw() } }
    private let sizes: [Int]
    private let shelf: IconShelf

    init(_ form: FormWindow, shelf: IconShelf, x: Int, y: Int, width: Int, sizes: [Int], icon: String,
         find: @escaping () -> Void, edit: @escaping () -> Void) {
        self.icon = icon
        self.sizes = sizes
        self.shelf = shelf
        canvas = form.add(FormCanvas(PixelRect(x: x, y: y, width: width, height: 64)))
        let half = (width - 10) / 2
        form.add(FormButton(PixelRect(x: x, y: y + 70, width: half, height: 25), "Find Set...", action: find))
        form.add(FormButton(PixelRect(x: x + half + 10, y: y + 70, width: half, height: 25), "Edit Icon...", action: edit))
        canvas.onDraw = { [unowned self] context, _ in draw(context) }
    }

    private func draw(_ context: OpaquePointer) {
        let frame = canvas.frame
        cairo_set_source_rgba(context, 0, 0, 0, 0.12)
        cairo_rectangle(context, Double(frame.x) + 0.5, Double(frame.y) + 0.5, Double(frame.width - 1), Double(frame.height - 1))
        cairo_set_line_width(context, 1)
        cairo_stroke(context)
        let total = sizes.reduce(0, +) + (sizes.count - 1) * 18
        var x = frame.x + (frame.width - total) / 2
        for size in sizes {
            let y = frame.y + (frame.height - size) / 2
            if let surface = shelf.surface(icon, size: size, loaded: { [weak self] in self?.canvas.redraw() }) {
                cairo_set_source_surface(context, surface, Double(x), Double(y))
                cairo_paint(context)
            }
            x += size + 18
        }
    }
}

/// "Find Set": the icon folders of the search path and their icons
/// (`icon_selection_dialog`).
final class IconChooser: FormWindow {
    private let shelf: IconShelf
    private var folders: [String]
    private var names: [String] = []
    private let folderList: FormList, nameList: FormList
    private let field: FormField
    private let preview: FormCanvas
    private var retained: IconChooser?

    init(_ context: FormContext, owner: FormWindow, shelf: IconShelf, current: String, chosen: @escaping (String) -> Void) {
        self.shelf = shelf
        folders = shelf.directories.filter { FileManager.default.fileExists(atPath: $0) }
        let width = 560, height = 440, listWidth = 200
        folderList = FormList(PixelRect(x: 14, y: 34, width: listWidth, height: 280), folders.map(tilde))
        nameList = FormList(PixelRect(x: 28 + listWidth, y: 34, width: listWidth, height: 280), [])
        preview = FormCanvas(PixelRect(x: 42 + 2 * listWidth, y: 34, width: width - 56 - 2 * listWidth, height: 120))
        field = FormField(PixelRect(x: 14, y: 344, width: width - 28, height: 26), current)
        super.init(context, title: "Create Action - Find Set", width: width, height: height, owner: owner)
        add(FormLabel(PixelRect(x: 14, y: 12, width: listWidth, height: 18), "Icon Folders"))
        add(FormLabel(PixelRect(x: 28 + listWidth, y: 12, width: listWidth, height: 18), "Icon Files"))
        add(folderList)
        add(nameList)
        add(preview)
        add(FormLabel(PixelRect(x: 14, y: 324, width: 300, height: 18), "Enter Icon Filename"))
        add(field)
        let ok = add(FormButton(PixelRect(x: 14, y: height - 40, width: 92, height: 25), "OK") { [unowned self] in
            let text = field.text.trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty, text.hasPrefix("/") ? FileManager.default.fileExists(atPath: text) : shelf.file(of: text) != nil else {
                MessageForm(context, owner: self, title: "Create Action - Error",
                            text: "The Icon Filename is invalid.\nPlease enter a valid icon file name in the\n'Enter Icon Filename' field.")
                return
            }
            close()
            chosen(text)
        })
        add(FormButton(PixelRect(x: width - 106, y: height - 40, width: 92, height: 25), "Cancel") { [unowned self] in close() })
        defaultAction = { ok.activate() }
        cancelAction = { [unowned self] in close() }
        field.onReturn = { ok.activate() }
        field.onChange = { [unowned self] in preview.redraw() }
        folderList.onChange = { [unowned self] index in open(index) }
        nameList.onChange = { [unowned self] index in
            guard names.indices.contains(index) else { return }
            field.text = pick(names[index])
            preview.redraw()
        }
        nameList.onActivate = { _ in ok.activate() }
        preview.onDraw = { [unowned self] context, _ in
            let frame = preview.frame
            for (size, y) in [(48, 8), (32, 64), (16, 104)] {
                if let surface = shelf.surface(field.text, size: size, loaded: { [weak self] in self?.preview.redraw() }) {
                    cairo_set_source_surface(context, surface, Double(frame.x + (frame.width - size) / 2), Double(frame.y + y))
                    cairo_paint(context)
                }
            }
        }
        if !folders.isEmpty {
            folderList.replace(folders.map(tilde), selected: [0])
            open(0)
        }
        place(x: owner.position.x + 30, y: owner.position.y + 30)
        show()
        focus(on: field)
        retained = self
    }

    /// A name when the folder is in the search path, otherwise the file.
    private var selectedFolder: String?

    private func pick(_ name: String) -> String {
        guard let folder = selectedFolder else { return name }
        if shelf.directories.contains(folder) { return name }
        return shelf.file(of: folder + "/" + name) ?? folder + "/" + name
    }

    private func open(_ index: Int) {
        guard folders.indices.contains(index) else { return }
        selectedFolder = folders[index]
        let files = (try? FileManager.default.contentsOfDirectory(atPath: folders[index])) ?? []
        names = IconFiles.names(in: files)
        nameList.replace(names.isEmpty ? ["[Empty]"] : names, selected: [])
        if names.isEmpty { names = [] }
    }

    private func close() {
        hide()
        (defaultAction, cancelAction) = ({}, {})
        surface.destroy()
        retained = nil
    }
}

/// A folder in the home folder as "~/...".
func tilde(_ path: String) -> String {
    let home = NSHomeDirectory()
    return path == home ? "~" : path.hasPrefix(home + "/") ? "~" + path.dropFirst(home.count) : path
}
