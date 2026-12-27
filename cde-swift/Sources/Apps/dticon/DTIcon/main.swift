import Foundation
import Glibc

guard let app = IconEditor() else {
    fputs("dticon-swift: cannot open X display\n", stderr)
    exit(1)
}
// "-f file", as the C dticon: open the icon to edit (Create Action uses it).
if let index = CommandLine.arguments.firstIndex(of: "-f"), index + 1 < CommandLine.arguments.count {
    app.open(CommandLine.arguments[index + 1])
}
app.run()
