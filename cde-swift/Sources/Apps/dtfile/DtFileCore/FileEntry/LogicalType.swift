import Foundation

/// Логически тип на файл (Main.h: LT_DIRECTORY, LT_DATA, LT_BROKEN_LINK, ...).
public enum LogicalType: String, Sendable, CaseIterable {
    case folder = "FOLDER"
    case data = "DATA"
    case executable = "EXECUTABLE"
    case brokenLink = "BROKEN_LINK"
    case recursiveLink = "RECURSIVE_LINK"
    case nonWritableFolder = "NON_WRITABLE_FOLDER"
    case trash = "TRASH_FOLDER"
    /// "." и ".." имат собствени типове, за да могат да се филтрират (Filter.h).
    case currentFolder = "CURRENT_FOLDER"
    case dotFolder = "DOT_FOLDER"
    /// Скрит файл/папка (име, започващо с точка).
    case dotFile = "DOT_FILE"
}
