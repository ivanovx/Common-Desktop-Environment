// Порт на езиковите функции от dtlogin/util.c:
// MakeLangList, ScanNLSDir, setLang
// Оригинал: (c) 1993-2012 The Open Group, LGPL-2.0-or-later (производно произведение).
//
// Махнати: SetDefaultLanguage() (само за AIX), MatchesFileSuffix() (никъде не се
// викаше), ограничението от 2048 байта за списъка.
// sigsetjmp/alarm таймаутът на сканирането е заменен с отделна нишка и
// семафор (Swift няма siglongjmp).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import EDSWork
import Dispatch

public enum LanguageList {
    private final class Box: @unchecked Sendable { var names: [String] = [] }

    /// ScanNLSDir: имената на поддиректориите на `dir` (без започващите с '.').
    public static func localeNames(in dir: String) -> [String] {
        guard let dirp = opendir(dir) else { return [] }
        defer { closedir(dirp) }

        var names: [String] = []
        while let entry = readdir(dirp) {
            let name = withUnsafePointer(to: &entry.pointee.d_name) {
                $0.withMemoryRebound(to: CChar.self, capacity: 256) { String(cString: $0) }
            }
            if name.hasPrefix(".") { continue }

            var st = stat()
            if stat("\(dir)/\(name)", &st) == 0, (st.st_mode & 0o170000) == 0o040000 {
                names.append(name)
            }
        }
        return names
    }

    /// MakeLangList: "C" плюс всички локали в `nlsDir`, без повторения, подредени
    /// по байтове (като strcmp). При изтекъл `timeout` (секунди; <= 0 значи без
    /// ограничение) се вика `onTimeout` и остава само "C".
    public static func make(
        nlsDir: String,
        timeout: Int,
        onTimeout: () -> Void = {}
    ) -> [String] {
        var found: [String] = []

        if timeout > 0 {
            let box = Box()
            let done = DispatchSemaphore(value: 0)
            WorkerThread.start {
                box.names = LanguageList.localeNames(in: nlsDir)
                done.signal()
            }
            if done.wait(timeout: .now() + .seconds(timeout)) == .success {
                found = box.names
            } else {
                onTimeout()
            }
        } else {
            found = localeNames(in: nlsDir)
        }

        return Set(found + ["C"])
            .sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
    }

    /// setLang: ако езикът на дисплея е в списъка, LANG се задава на него,
    /// иначе (или при празен списък) на "C" и езикът на дисплея става "C".
    /// Списъкът е `langList`, а ако е nil, променливата LANGLIST от `env`.
    public static func setLang(
        displayLanguage: inout String,
        env: inout ProcessEnvironment,
        langList: String? = nil
    ) {
        let list = langList ?? env.get("LANGLIST") ?? ""
        if ProcessEnvironment.words(list).contains(displayLanguage) {
            env.set("LANG", displayLanguage)
        } else {
            env.set("LANG", "C")
            displayLanguage = "C"
        }
    }
}
