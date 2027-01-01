import EDSGeometry
import DesktopModel
import EDSWork
import EDSText
import CCairo
import CX11
import DtFileCore
import Foundation
import MotifControls
import MotifDesktop
import MotifGraphics
import MotifTheme
import MotifX11

/// Name, kind, size, dates and permissions of one file.
final class PropertiesWindow: ToolWindow {
    private var entry: FileEntry
    let home: String
    private let changed: () -> Void
    private var contents: String?
    private var error: String?
    private let cancelled = CancelFlag()

    private final class CancelFlag: @unchecked Sendable {
        private let lock = NSLock()
        private var value = false
        var isSet: Bool { lock.withLock { value } }
        func set() { lock.withLock { value = true } }
    }

    init(context: AppContext, entry: FileEntry, home: String, changed: @escaping () -> Void) {
        self.entry = entry
        self.home = home
        self.changed = changed
        super.init(context: context, title: "Properties: \(entry.name)", width: 400, height: 372)
        buttons = [PushButton(label: "Close", rect: PixelRect(x: 290, y: 335, width: 96, height: 25),
                              action: { [unowned self] in close() })]
        context.iconsChanged.append { [weak self] in self?.surface.redraw() }
        if entry.isDirectory { countContents() }
    }

    override func close() {
        cancelled.set()
        super.close()
    }

    private func countContents() {
        contents = "counting…"
        let path = entry.path, flag = cancelled, mailbox = context.mailbox
        BackgroundWork.run { [weak self] in
            var files = 0, folders = 0
            var bytes: UInt64 = 0
            let all = FileManager.default.enumerator(atPath: path)
            while !flag.isSet, let name = all?.nextObject() as? String {
                var status = stat()
                guard lstat(path + "/" + name, &status) == 0 else { continue }
                if status.st_mode & S_IFMT == S_IFDIR { folders += 1 } else {
                    files += 1
                    bytes += UInt64(max(0, status.st_size))
                }
            }
            let text = "\(Self.size(bytes)), \(files) files, \(folders) folders"
            mailbox.post {
                self?.contents = text
                self?.surface.redraw()
            }
        }
    }

    static func size(_ bytes: UInt64) -> String {
        guard bytes >= 1024 else { return "\(bytes) bytes" }
        var value = Double(bytes)
        var unit = 0
        while value >= 1024, unit < 4 { value /= 1024; unit += 1 }
        return String(format: "%.1f %@", value, ["", "KB", "MB", "GB", "TB"][unit])
    }

    private var kind: String {
        if let target = entry.linkTarget { return "Link to \(target)" }
        if entry.isDirectory { return "Folder" }
        if entry.type == .executable { return "Program" }
        let suffix = (entry.name as NSString).pathExtension
        return suffix.isEmpty ? "File" : "\(suffix.uppercased()) file"
    }

    private var canChangeMode: Bool {
        var status = stat()
        return lstat(entry.path, &status) == 0 && (geteuid() == 0 || status.st_uid == geteuid()) && !entry.isSymlink
    }

    private static let bits: [(String, [WritableKeyPath<Permissions, Bool>])] = [
        ("Owner", [\.ownerRead, \.ownerWrite, \.ownerExecute]),
        ("Group", [\.groupRead, \.groupWrite, \.groupExecute]),
        ("Others", [\.otherRead, \.otherWrite, \.otherExecute]),
    ]

    private func boxOrigin(row: Int, column: Int) -> (x: Int, y: Int) { (130 + column * 80, 240 + row * 22) }

    override func paint(_ cairo: OpaquePointer) {
        if let icon = context.icon(FileIcon.key(for: entry, home: home), size: 48) {
            cairo_set_source_surface(cairo, icon, 16, 12)
            cairo_paint(cairo)
        }
        Controls.label(cairo, TextLayout.fit(entry.name, width: 310, size: 14, bold: true), x: 78, y: 42, size: 14,
                       bold: true)
        let rule = RGBColor(hex: 0xACA899)
        Controls.horizontalRule(cairo, x: 14, y: 72.5, width: 372, color: rule)
        let rows = [
            ("Type:", kind),
            ("Location:", (entry.path as NSString).deletingLastPathComponent),
            ("Size:", contents ?? "\(Self.size(entry.size)) (\(entry.size) bytes)"),
            ("Modified:", TimeText.string(entry.modified.timeIntervalSince1970, "%-d %B %Y, %H:%M:%S")),
            ("Owner:", "\(entry.owner), group \(entry.group)"),
        ]
        for (index, row) in rows.enumerated() {
            let y = Double(94 + index * 22)
            Controls.label(cairo, row.0, x: 18, y: y, size: 12, bold: true)
            Controls.label(cairo, TextLayout.fit(row.1, width: 280, size: 12), x: 106, y: y, size: 12)
        }
        Controls.horizontalRule(cairo, x: 14, y: 198.5, width: 372, color: rule)
        Controls.label(cairo, "Permissions", x: 18, y: 222, size: 12, bold: true)
        let columns = entry.isDirectory ? ["List", "Change", "Enter"] : ["Read", "Write", "Execute"]
        for (column, name) in columns.enumerated() {
            Controls.label(cairo, name, x: Double(boxOrigin(row: 0, column: column).x), y: 222, size: 12)
        }
        let permissions = Permissions(mode: entry.mode)
        for (row, bits) in Self.bits.enumerated() {
            Controls.label(cairo, bits.0, x: 34, y: Double(boxOrigin(row: row, column: 0).y + 12), size: 12)
            for (column, bit) in bits.1.enumerated() {
                let origin = boxOrigin(row: row, column: column)
                Controls.checkBox(cairo, x: Double(origin.x) + 0.5, y: Double(origin.y) + 0.5,
                                  checked: permissions[keyPath: bit])
            }
        }
        if let error {
            Controls.label(cairo, TextLayout.fit(error, width: 260, size: 11), x: 18, y: 352, size: 11,
                           color: RGBColor(hex: 0xB00020))
        } else if !canChangeMode {
            Controls.label(cairo, "Only the owner can change these.", x: 18, y: 352, size: 11)
        }
    }

    override func clicked(x: Int, y: Int, button: UInt32) {
        guard button == 1, canChangeMode else { return }
        for (row, bits) in Self.bits.enumerated() {
            for (column, bit) in bits.1.enumerated() {
                let origin = boxOrigin(row: row, column: column)
                guard PixelRect(x: origin.x - 4, y: origin.y - 4, width: 22, height: 22).contains(x: x, y: y) else {
                    continue
                }
                var permissions = Permissions(mode: entry.mode)
                permissions[keyPath: bit].toggle()
                do {
                    try FileOps.setPermissions(permissions, at: entry.path)
                    error = nil
                } catch {
                    self.error = "\(error)"
                }
                if let current = FileClassifier.entry(atPath: entry.path) { entry = current }
                surface.redraw()
                changed()
                return
            }
        }
    }

    override func key(_ key: KeyStroke) {
        if key.symbol == XKey.enter { close() } else { super.key(key) }
    }
}
