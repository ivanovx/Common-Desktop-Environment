import CCairo
import CX11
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
}
