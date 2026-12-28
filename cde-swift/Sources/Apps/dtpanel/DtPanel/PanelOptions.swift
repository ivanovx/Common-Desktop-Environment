import Foundation
#if canImport(Glibc)
import Glibc
#endif

struct Options {
    var fpFiles: [String] = []
    var iconDirs: [String] = []
    var displayName: String?
    var dump = false
    var demo = false
    var noWM = false          // не публикува EWMH strut; панелът остава фиксиран
    var workspaces: Int?
    var screenshotAfter: Double?   // за автоматични тестове: след N секунди излиза

    /// Nil when the command line is wrong; the reason is already printed.
    static func parse() -> Options? {
        var o = Options()
        var args = Array(CommandLine.arguments.dropFirst())
        func next(_ flag: String) -> String? {
            guard !args.isEmpty else {
                FileHandle.standardError.write(Data("dtpanel: \(flag) очаква стойност\n".utf8))
                return nil
            }
            return args.removeFirst()
        }
        while !args.isEmpty {
            let a = args.removeFirst()
            switch a {
            case "--fp": guard let v = next(a) else { return nil }; o.fpFiles.append(v)
            case "--icons": guard let v = next(a) else { return nil }; o.iconDirs.append(v)
            case "--display": guard let v = next(a) else { return nil }; o.displayName = v
            case "--workspaces": guard let v = next(a), let n = Int(v), n > 0 else { return nil }; o.workspaces = n
            case "--exit-after": guard let v = next(a), let n = Double(v) else { return nil }; o.screenshotAfter = n
            case "--stats": break // от времето, когато панелът имаше долна лента
            case "--no-wm": o.noWM = true
            case "--demo": o.demo = true
            case "--dump": o.dump = true
            case "-h", "--help": printUsage(); exit(0)
            default:
                FileHandle.standardError.write(Data("dtpanel: непозната опция \(a)\n".utf8))
                printUsage()
                return nil
            }
        }
        return o
    }

    private static func printUsage() {
        print("""
        dtpanel – Front Panel на CDE, реализиран на Swift

        Употреба: dtpanel [опции]
          --fp FILE         чете само този .fp файл (може да се повтори)
          --demo            използва вградена примерна конфигурация
          --icons DIR       допълнителна директория с икони (може да се повтори)
          --display NAME    X дисплей (по подразбиране $DISPLAY)
          --workspaces N    принудителен брой работни пространства
          --no-wm           не резервира място за панела на екрана
          --dump            отпечатва разрешената конфигурация и излиза (не трябва X)
          -h, --help        тази помощ
        """)
    }
}
