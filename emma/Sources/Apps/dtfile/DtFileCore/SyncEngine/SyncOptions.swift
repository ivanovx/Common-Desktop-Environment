/// Опциите на копирането в dtcopy (main_dtcopy.c / dosync.c), които са реализирани тук.
public struct SyncOptions: Sendable {
    public var dryRun = false            // -n
    public var keepNew = false           // -kn: не заменяй по-нови целеви файлове
    public var keepOld: [String] = []    // -ko: шаблони за имена, които никога не се заменят
    public var dontDelete = false        // -nd: не трий излишното в целта (режим „merge“)
    public var dontAdd = false           // -na: не добавяй липсващи
    public var dontReplace = false       // -nr: не заменяй съществуващи
    public var forceCopies = false       // -fc: символичните връзки се копират като файлове
    public var copyTop = false           // -ct: копира самата папка в целта (target/<име>)
    public var move = false              // -move/-mv: след успешно копиране изтрива източника
    public var defaultOverwrite: OverwritePolicy = .overwrite
    public init() {}
}
