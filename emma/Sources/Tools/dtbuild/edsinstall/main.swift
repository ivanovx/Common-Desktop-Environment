import EDSVersion
import DtBuildCore
import Foundation

// edsinstall: builds, tests and installs the whole desktop. It takes the
// place of configure and make: it builds the Swift packages, makes the data
// files from their templates into a staging tree (build/root), and copies
// that tree to the system.
//
//   edsinstall build    [options]   Swift programs and data into build/root
//   edsinstall install  [options]   build, then copy into DESTDIR/
//   edsinstall uninstall [options]  remove what install put in DESTDIR/
//   edsinstall check    [options]   the tests of every package
//   edsinstall clean    [options]   remove the build directory

let options = Options(Array(CommandLine.arguments.dropFirst()))
let builder = Builder(options)
do {
    switch options.command {
    case "build": try builder.buildAll()
    case "install": try builder.install()
    case "uninstall": try builder.uninstall()
    case "check": try builder.check()
    case "clean":
        try? fm.removeItem(atPath: builder.build)
        say("Removed \(builder.build)")
    default: break
    }
} catch {
    fail("\(error)")
}
