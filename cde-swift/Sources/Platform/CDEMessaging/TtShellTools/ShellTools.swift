// ttcp, ttmv, ttrm, ttrmdir: cp(1), mv(1), rm(1) and rmdir(1) that also
// copy, move or destroy the ToolTalk objects of the files
// (bin/shell/copier.C, mover.C, remover.C). ttrcp is not ported: it was
// never built (rcp(1) is gone).
//
// Differences from C: the file commands are run without a shell, so names
// with blanks or shell characters work; `ttrm -r` and `ttrmdir` do destroy
// the objects (in C `can_rm` refused every path in those modes).

import Foundation
import ToolTalkCore
import ToolTalkSwift
import ToolTalkTools
#if canImport(Glibc)
import Glibc
#endif

public enum ShellTool {
    // MARK: shared helpers

    static func programName(_ argv0: String) -> String { (argv0 as NSString).lastPathComponent }

    /// Runs `argv` (searched in PATH), returning its exit status (`system()`).
    static func run(_ argv: [String], quiet: Bool = false, program: String) -> Int32 {
        var pid: pid_t = 0
        let cArgs = argv.map { strdup($0) } + [nil]
        defer { cArgs.forEach { free($0) } }
        let rc = posix_spawnp(&pid, argv[0], nil, nil, cArgs, environ)
        guard rc == 0 else {
            if !quiet { err("\(program): \(argv[0]): \(String(cString: strerror(rc)))") }
            return 1
        }
        var status: Int32 = 0
        while waitpid(pid, &status, 0) < 0 && errno == EINTR {}
        if status & 0x7f == 0 { return (status >> 8) & 0xff }
        if !quiet { err("\(program): \(argv.joined(separator: " ")): \(status)") }
        return 1
    }

    static func isDirectory(_ path: String) -> Bool { ToolFiles.isDirectory(path) }

    static func lstatMode(_ path: String) -> mode_t? {
        var st = stat()
        return lstat(path, &st) == 0 ? st.st_mode & S_IFMT : nil
    }

    static func status(_ error: Error) -> TtStatus { (error as? TtStatus) ?? .errInternal }

    static func isError(_ s: TtStatus) -> Bool { s.rawValue > TtStatus.wrnLast.rawValue }

    /// `tt_open`: a failure other than a warning is reported.
    static func openToolTalk(_ program: String) -> TtStatus {
        do {
            _ = try ToolTalkClient.shared.open()
            return .ok
        } catch {
            let s = status(error)
            if isError(s) { err("\(program): tt_open(): \(s.message)") }
            return s
        }
    }

    static func closeToolTalk(_ program: String) {
        do { try ToolTalkClient.shared.close() } catch {
            let s = status(error)
            if isError(s) { err("\(program): tt_close(): \(s.message)") }
        }
    }

    static func destroy(_ path: String) -> TtStatus {
        do { try ToolTalkClient.shared.destroyFile(path); return .ok } catch { return status(error) }
    }

    static func move(_ path: String, to target: String) -> TtStatus {
        do { try ToolTalkClient.shared.moveFile(path, to: target); return .ok } catch { return status(error) }
    }

    /// Errors after which the remaining paths are still tried.
    static func isRecoverable(_ s: TtStatus) -> Bool { s == .errDBAvail || s == .errPath }

    static func quoted(_ s: String) -> String { "'" + s.replacingOccurrences(of: "'", with: "'\\''") + "'" }

    /// The archiver ttcp pipes through: the Swift tttar next to this
    /// program, otherwise `tttar` from PATH.
    static var archiver: String {
        let own = URL(fileURLWithPath: CommandLine.arguments[0]).resolvingSymlinksInPath().deletingLastPathComponent()
        let sibling = own.appendingPathComponent("tttar-swift").path
        return access(sibling, X_OK) == 0 ? sibling : "tttar"
    }

    // MARK: - ttcp

    public static func copy(_ arguments: [String]) -> Never {
        let program = programName(arguments.first ?? "ttcp")
        func usage() -> Never {
            err("Usage: \(program) [-pL] file1 file2\n       \(program) [-prRL] path1 [path2 ...] dir\n       \(program) -v\n       \(program) -h")
            err("\t-L      do not perform a cp(1)\n\t-v      print the version number and quit\n\t-h      print this message")
            exit(1)
        }
        var args: [String] = [], from: [String] = [], to = ""
        var shouldCopy = true, recurse = false, preserve = false
        for (index, arg) in arguments.enumerated().dropFirst() {
            args.append(arg)
            if arg.hasPrefix("-") {
                for (n, c) in arg.enumerated() {
                    switch c {
                    case "-": if n != 0 { usage() }
                    case "L": shouldCopy = false
                    case "p": preserve = true
                    case "r", "R": recurse = true
                    case "v": ToolVersion.print(program); exit(0)
                    default: usage()
                    }
                }
            } else if index == arguments.count - 1 {
                to = arg
            } else {
                from.append(arg)
            }
        }
        if to.isEmpty || from.isEmpty { usage() }
        var toIsDirectory = false, cloneDirectory = false
        if from.count > 1 {
            var st = stat()
            if stat(to, &st) != 0 {
                err("\(program): \(to): \(ToolLog.errnoText)")
                exit(2)
            }
            if (st.st_mode & S_IFMT) != S_IFDIR {
                err("\(program): \(to): \(String(cString: strerror(ENOTDIR)))")
                usage()
            }
            toIsDirectory = true
        } else if ToolFiles.exists(to) {
            toIsDirectory = isDirectory(to)
        } else if isDirectory(from[0]) {
            // "cp -r dir1 dir2" with no dir2 makes dir2 a copy of dir1.
            cloneDirectory = true
            toIsDirectory = true
        }

        if shouldCopy {
            let rc = run(["cp"] + args, program: program)
            if rc != 0 { exit(rc) }
        }
        var result = openToolTalk(program)
        if result == .ok {
            result = copyObjects(from: from, to: to, toIsDirectory: toIsDirectory, clone: cloneDirectory,
                                 recurse: recurse, preserve: preserve, program: program)
        }
        closeToolTalk(program)
        exit(isError(result) ? 1 : 0)
    }

    /// `do_ttcp`: `tttar cfhL - paths | (cd to; tttar xfL - -rename from to ...)`.
    static func copyObjects(from: [String], to: String, toIsDirectory: Bool, clone: Bool,
                            recurse: Bool, preserve: Bool, program: String) -> TtStatus {
        var paths: [String] = []
        for path in from {
            var st = stat()
            guard stat(path, &st) == 0, recurse || (st.st_mode & S_IFMT) != S_IFDIR else { continue }
            paths.append(path)
            let target = toIsDirectory ? to + "/" + (path as NSString).lastPathComponent : to
            let s = destroy(target)
            if isError(s) {
                err("\(program): Could not remove ToolTalk objects of \(target) because \(s.message)")
            }
        }
        guard !paths.isEmpty else { return .ok }
        let tar = quoted(archiver)
        var command = clone ? "cd \(quoted(paths[0])) ; " : ""
        command += "\(tar) cfhL -"
        command += clone ? " ." : paths.map { " " + quoted($0) }.joined()
        command += " |"
        if toIsDirectory {
            var destination = to
            if clone {
                guard let real = realpath(to, nil) else {
                    err("\(program): \(to): \(ToolLog.errnoText)")
                    return .errPath
                }
                destination = String(cString: real)
                free(real)
            }
            command += " ( cd \(quoted(destination)) ;"
        }
        command += " \(tar) xfL\(preserve ? "p" : "") -"
        for path in paths {
            var target = to
            if toIsDirectory && !clone { target += "/" + (path as NSString).lastPathComponent }
            command += " -rename \(quoted(path)) \(quoted(target))"
        }
        if toIsDirectory { command += " )" }
        let rc = run(["/bin/sh", "-c", command], program: program)
        return rc == 0 ? .ok : .errInternal
    }

    // MARK: - ttmv

    public static func moveFiles(_ arguments: [String]) -> Never {
        let program = programName(arguments.first ?? "ttmv")
        func usage() -> Never {
            err("Usage: \(program) [-] [-fL] path1 path2\n       \(program) [-] [-fL] path1 [path2 ...] dir\n       \(program) -v\n       \(program) -h")
            err("\t-L      do not perform a mv(1)\n\t-v      print the version number and quit\n\t-h      print this message")
            exit(1)
        }
        var args: [String] = [], from: [String] = [], to = ""
        var shouldMove = true, force = false, noMoreOptions = false
        for (index, arg) in arguments.enumerated().dropFirst() {
            args.append(arg)
            if arg.hasPrefix("-") && !noMoreOptions {
                if arg == "-" { noMoreOptions = true; continue }
                for c in arg.dropFirst() {
                    switch c {
                    case "f": force = true
                    case "L": shouldMove = false
                    case "v": ToolVersion.print(program); exit(0)
                    default: usage()
                    }
                }
            } else if index == arguments.count - 1 {
                to = arg
            } else {
                from.append(arg)
            }
        }
        if to.isEmpty || from.isEmpty { usage() }
        var toIsDirectory = false
        if from.count > 1 {
            var st = stat()
            if stat(to, &st) != 0 {
                err("\(program): \"\(to)\": \(ToolLog.errnoText)")
                exit(2)
            }
            if (st.st_mode & S_IFMT) != S_IFDIR {
                err("\(program): \"\(to)\": \(String(cString: strerror(ENOTDIR)))")
                usage()
            }
            toIsDirectory = true
        } else {
            toIsDirectory = isDirectory(to)
        }

        var worst = openToolTalk(program)
        if worst == .ok {
            var index = 0
            var aborted = false
            while index < from.count && !aborted {
                let path = from[index]
                index += 1
                // A symlink is not moved: TT would move the file it names.
                if let mode = lstatMode(path) {
                    if mode == S_IFLNK { continue }
                } else if shouldMove {
                    continue
                }
                let target = toIsDirectory ? to + "/" + path : to
                let destroyed = destroy(target)
                if isError(destroyed) && !force {
                    err("\(program): Could not remove ToolTalk objects of \(target) because \(destroyed.message)")
                }
                let moved = move(path, to: target)
                if isError(moved) {
                    worst = moved
                    if !force {
                        err("\(program): Could not move ToolTalk objects of \"\(path)\" to \"\(target)\" because \(moved.message)")
                    }
                    if !isRecoverable(moved) { aborted = true }
                }
            }
            if aborted && index < from.count && !force {
                err("\(program): Will not attempt to move the ToolTalk objects of:")
                for path in from[index...] { err("\t\(path)") }
            }
        }
        if shouldMove && (!isError(worst) || force) {
            let rc = run(["mv"] + args, quiet: force, program: program)
            if rc != 0 {
                closeToolTalk(program)
                exit(rc)
            }
        }
        closeToolTalk(program)
        exit(isError(worst) && !force ? 1 : 0)
    }

    // MARK: - ttrm, ttrmdir

    public static func remove(_ arguments: [String], directories: Bool) -> Never {
        let program = programName(arguments.first ?? (directories ? "ttrmdir" : "ttrm"))
        func usage() -> Never {
            err("Usage: \(program) [-] [-\(directories ? "L" : "fLrR")] \(directories ? "file" : "dir") ...\n       \(program) -v\n       \(program) -h")
            exit(1)
        }
        var args: [String] = [], paths: [String] = []
        var shouldRemove = true, force = false, recurse = false, noMoreOptions = false
        func option(_ arg: String) {
            for (n, c) in arg.enumerated() {
                switch c {
                case "-": if n != 0 { usage() }
                case "f": if directories { usage() }; force = true
                case "r", "R": if directories { usage() }; recurse = true
                case "L": shouldRemove = false
                case "v": ToolVersion.print(program); exit(0)
                default: usage()
                }
            }
        }
        for arg in arguments.dropFirst() {
            args.append(arg)
            if directories {
                if arg.hasPrefix("-") { option(arg) } else { paths.append(arg) }
            } else if !arg.hasPrefix("-") || noMoreOptions {
                paths.append(arg)
            } else if arg == "-" {
                noMoreOptions = true
            } else {
                option(arg)
            }
        }
        if paths.isEmpty { usage() }

        func canRemove(_ path: String) -> Bool {
            guard let mode = lstatMode(path) else { return false }
            if mode == S_IFLNK { return false } // TT would destroy the linked file
            if directories { return mode == S_IFDIR }
            if mode == S_IFDIR && !recurse {
                if !force { err("\(program): \(path): \(String(cString: strerror(EISDIR)))") }
                return false
            }
            return true
        }
        func children(_ path: String) -> [String] {
            guard lstatMode(path) == S_IFDIR,
                  let names = try? FileManager.default.contentsOfDirectory(atPath: path) else { return [] }
            return names.map { path + "/" + $0 }
        }
        var aborted = false
        func destroyAll(_ list: [String]) -> TtStatus {
            var worst = TtStatus.ok
            for path in list where !aborted {
                guard canRemove(path) else { continue }
                if recurse {
                    let s = destroyAll(children(path))
                    if isError(s) && !isRecoverable(s) { aborted = true }
                }
                if aborted { break }
                let s = destroy(path)
                if isError(s) {
                    worst = s
                    if !force { err("\(program): Could not remove ToolTalk objects of \(path) because \(s.message)") }
                    if !isRecoverable(s) { aborted = true }
                }
            }
            return worst
        }

        var worst = openToolTalk(program)
        if worst == .ok { worst = destroyAll(paths) }
        if shouldRemove && (!isError(worst) || force) {
            let rc = run([directories ? "rmdir" : "rm"] + args, program: program)
            if rc != 0 {
                closeToolTalk(program)
                exit(rc)
            }
        }
        closeToolTalk(program)
        exit(isError(worst) && !force ? 1 : 0)
    }
}
