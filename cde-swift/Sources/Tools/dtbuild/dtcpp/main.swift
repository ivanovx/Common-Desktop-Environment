import DtBuildCore
import Foundation

// dtcpp [-P] [-C] [-Dname[=value]] [-Uname] [-Idir] [input [output]]
//
// The preprocessor of the CDE build, in place of util/tradcpp: the same
// options as tradcpp for what the build uses, the same output.

func usage(_ text: String) -> Never {
    FileHandle.standardError.write(Data("dtcpp: \(text)\nusage: dtcpp [-P] [-C] [-Dname[=value]] [-Uname] [-Idir] [input [output]]\n".utf8))
    exit(1)
}

let cpp = Preprocessor()
var commandMacros: [(String, String?)] = []
var args = Array(CommandLine.arguments.dropFirst())
var i = 0

func value(_ option: String) -> String {
    let arg = args[i]
    if arg.count > option.count + 1 { return String(arg.dropFirst(option.count + 1)) }
    i += 1
    guard i < args.count else { usage("Option \(arg) needs an argument") }
    return args[i]
}

while i < args.count, args[i].hasPrefix("-"), args[i] != "-" {
    let arg = args[i]
    switch arg {
    case "-P", "-traditional", "-m32", "-w", "-undef":
        break
    case "-C", "-CC":
        cpp.retainComments = true
    default:
        if arg.hasPrefix("-D") {
            let text = value("D")
            if text.isEmpty { usage("-D: macro name expected") }
            if let eq = text.firstIndex(of: "=") {
                commandMacros.append((String(text[..<eq]), String(text[text.index(after: eq)...])))
            } else {
                commandMacros.append((text, "1"))
            }
        } else if arg.hasPrefix("-U") {
            let text = value("U")
            if text.isEmpty { usage("-U: macro name expected") }
            commandMacros.append((text, nil))
        } else if arg.hasPrefix("-I") {
            cpp.includePath.append(value("I"))
        } else {
            usage("Invalid option \(arg)")
        }
    }
    i += 1
}

var input: String?
var output: String?
if i < args.count { input = args[i] == "-" ? nil : args[i]; i += 1 }
if i < args.count { output = args[i] == "-" ? nil : args[i]; i += 1 }
if i < args.count { usage("Extra non-option argument \(args[i])") }

cpp.defineBuiltins()
for (name, value) in commandMacros {
    if let value { cpp.define(name, value) } else { cpp.undefine(name) }
}

let result: [UInt8]
if let input {
    guard let r = cpp.process(file: input) else {
        cpp.messages.forEach { FileHandle.standardError.write(Data("dtcpp: \($0)\n".utf8)) }
        exit(1)
    }
    result = r
} else {
    result = cpp.process(Array(FileHandle.standardInput.readDataToEndOfFile()))
}
for message in cpp.messages {
    FileHandle.standardError.write(Data("\(message)\n".utf8))
}

if let output {
    guard FileManager.default.createFile(atPath: output, contents: Data(result)) else {
        FileHandle.standardError.write(Data("dtcpp: \(output): cannot write\n".utf8))
        exit(1)
    }
} else {
    FileHandle.standardOutput.write(Data(result))
}
exit(cpp.failed ? 1 : 0)
