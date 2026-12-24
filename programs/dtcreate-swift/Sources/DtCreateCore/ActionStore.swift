import Foundation

/// Where an action goes and how it gets there (`CreateFiles`): the
/// definition in ~/.dt/types, the executable file in the home folder, the
/// icons in ~/.dt/icons.
public struct ActionStore {
    public let home: String
    public let iconDirectories: [String]

    public init(home: String, iconDirectories: [String]) {
        self.home = home
        self.iconDirectories = iconDirectories
    }

    public var typesDirectory: String { home + "/.dt/types" }
    public var iconsDirectory: String { home + "/.dt/icons" }

    /// `GetDefinitionFileName`.
    public func definitionPath(_ action: ActionDefinition) -> String { typesDirectory + "/" + action.fileName + ".dt" }

    /// The file that the user double-clicks.
    public func actionPath(_ action: ActionDefinition) -> String { home + "/" + action.fileName }

    public enum SaveError: Error {
        case cannotCreate(String)

        public var message: String {
            switch self {
            case .cannotCreate(let path): "Could not create the following file:\n   " + path
            }
        }
    }

    /// Writes everything; returns the definition file.
    @discardableResult
    public func save(_ action: ActionDefinition) throws -> String {
        let fileManager = FileManager.default
        for directory in [typesDirectory, iconsDirectory] {
            do { try fileManager.createDirectory(atPath: directory, withIntermediateDirectories: true) } catch {
                throw SaveError.cannotCreate(directory)
            }
        }
        let exists = { fileManager.fileExists(atPath: $0) }
        var actionIcon: String?, datatypeIcons: [String: String] = [:]
        if IconFiles.iconName(for: action.icon, directories: iconDirectories) == nil {
            actionIcon = try copy(action.icon, as: action.fileName, sizes: IconFiles.actionSizes, exists: exists)
        } else {
            actionIcon = IconFiles.iconName(for: action.icon, directories: iconDirectories)
        }
        for datatype in action.datatypes {
            if let name = IconFiles.iconName(for: datatype.icon, directories: iconDirectories) {
                datatypeIcons[datatype.name] = name
            } else {
                datatypeIcons[datatype.name] = try copy(datatype.icon, as: datatype.name, sizes: IconFiles.datatypeSizes, exists: exists)
            }
        }

        let definition = definitionPath(action)
        let text = DefinitionFile.text(action, actionIcon: actionIcon, datatypeIcons: datatypeIcons)
        guard fileManager.createFile(atPath: definition, contents: Data(text.utf8), attributes: [.posixPermissions: 0o644]) else {
            throw SaveError.cannotCreate(definition)
        }
        let script = actionPath(action)
        guard fileManager.createFile(atPath: script, contents: Data(DefinitionFile.actionFileText.utf8),
                                     attributes: [.posixPermissions: 0o755]) else {
            throw SaveError.cannotCreate(script)
        }
        try? fileManager.setAttributes([.posixPermissions: 0o755], ofItemAtPath: script)
        try? fileManager.setAttributes([.posixPermissions: 0o644], ofItemAtPath: definition)
        return definition
    }

    /// Copies the icon files; the new ICON is `newName`, or the old one when
    /// there was nothing to copy.
    private func copy(_ icon: String, as newName: String, sizes: [String], exists: (String) -> Bool) throws -> String {
        let copies = IconFiles.copies(of: icon, as: newName, into: iconsDirectory, sizes: sizes, exists: exists)
        guard !copies.isEmpty else { return IconFiles.baseName(icon) }
        let fileManager = FileManager.default
        for (from, to) in copies where from != to {
            try? fileManager.removeItem(atPath: to)
            do { try fileManager.copyItem(atPath: from, toPath: to) } catch { throw SaveError.cannotCreate(to) }
        }
        return newName
    }
}
