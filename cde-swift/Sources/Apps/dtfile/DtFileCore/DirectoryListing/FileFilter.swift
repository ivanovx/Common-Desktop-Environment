import Foundation

/// Филтър на файловете (Filter.c). Стойността по подразбиране на `hiddenTypes`
/// е `DEFAULT_FILTER` = "DOT_FILE,DOT_FOLDER,CURRENT_FOLDER".
public struct FileFilter: Equatable, Sendable {
    public static let defaultTypes: Set<LogicalType> = [.dotFile, .dotFolder, .currentFolder]

    /// Шаблон за имена (glob, като `fnmatch`); "*" = всички.
    public var pattern = "*"
    /// Покажи скритите (dot) файлове.
    public var showHidden = false
    /// `matchFlag == true`: типовете в `types` се СКРИВАТ; `false`: само те се показват.
    public var matchFlag = true
    public var types: Set<LogicalType> = FileFilter.defaultTypes

    public init() {}

    public func isVisible(_ e: FileEntry) -> Bool {
        // Класификация за филтриране: dot-записите имат предимство пред типа на файла.
        var filterTypes: Set<LogicalType> = [e.type]
        if e.name == "." { filterTypes.insert(.currentFolder) }
        else if e.name == ".." { filterTypes.insert(.dotFolder) }
        else if e.isDotEntry { filterTypes.insert(.dotFile) }

        if e.name == "." || e.name == ".." {
            // „.“ и „..“ се управляват само от списъка с типове
            let listed = !types.isDisjoint(with: filterTypes)
            return matchFlag ? !listed : listed
        }
        if e.isDotEntry && !showHidden { return false }

        let listed = !types.isDisjoint(with: filterTypes.subtracting(showHidden ? [.dotFile] : []))
        if matchFlag ? listed : !listed { return false }

        // Шаблонът важи за файловете; папките остават видими, за да може навигация.
        if !e.isDirectory, pattern != "*", !pattern.isEmpty {
            return fnmatch(pattern, e.name, 0) == 0
        }
        return true
    }
}
