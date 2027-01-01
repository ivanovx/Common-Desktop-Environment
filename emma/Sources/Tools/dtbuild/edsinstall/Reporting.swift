import DtBuildCore
import Foundation

func fail(_ text: String) -> Never {
    FileHandle.standardError.write(Data("edsinstall: \(text)\n".utf8))
    exit(1)
}

func say(_ text: String) {
    print(text)
    fflush(stdout)
}
