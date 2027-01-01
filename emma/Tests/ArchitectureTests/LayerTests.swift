import Foundation
import XCTest

/// Dependencies go one way: Apps, Tools -> Kits -> Platform -> Core -> CShim.
/// A program never uses the code of another one; what two of them need is a kit.
final class LayerTests: XCTestCase {
    private struct Module {
        var path: String
        var dependencies: Set<String>
        var isSystemLibrary: Bool

        /// "Kits" of "Sources/Kits/DtSvc".
        var layer: String { component(1) }
        /// "dtfile" of "Sources/Apps/dtfile/DtFileCore".
        var program: String { component(2) }

        private func component(_ index: Int) -> String {
            let parts = path.split(separator: "/")
            return index < parts.count ? String(parts[index]) : ""
        }
    }

    private static let ranks = ["CShim": 0, "Core": 1, "Platform": 2, "Kits": 3, "Apps": 4, "Tools": 4]
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// The targets of Package.swift, one on each line, without the tests.
    private func modules() throws -> [String: Module] {
        let manifest = try String(contentsOf: Self.root.appendingPathComponent("Package.swift"), encoding: .utf8)
        var modules: [String: Module] = [:]
        for line in manifest.split(whereSeparator: \.isNewline) {
            let line = String(line)
            guard let kind = [".target(", ".executableTarget(", ".systemLibrary("].first(where: { line.contains($0) }),
                  let name = quoted(in: line, after: "name: ").first,
                  let path = quoted(in: line, after: "path: ").first else { continue }
            modules[name] = Module(path: path, dependencies: Set(quoted(in: line, after: "dependencies: [", until: "]")),
                                   isSystemLibrary: kind == ".systemLibrary(")
        }
        return modules
    }

    /// The strings in quotes between `start` and `end`.
    private func quoted(in line: String, after start: String, until end: String = ",") -> [String] {
        guard let from = line.range(of: start)?.upperBound else { return [] }
        let rest = line[from...]
        let part = rest[..<(rest.range(of: end)?.lowerBound ?? rest.endIndex)]
        return part.split(separator: "\"", omittingEmptySubsequences: false).enumerated()
            .filter { $0.offset % 2 == 1 }.map { String($0.element) }
    }

    /// The modules that the Swift files under `path` import.
    private func imports(under path: String) -> Set<String> {
        let folder = Self.root.appendingPathComponent(path)
        var names = Set<String>()
        for case let file as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
        where file.pathExtension == "swift" {
            let text = (try? String(contentsOf: file, encoding: .utf8)) ?? ""
            for line in text.split(whereSeparator: \.isNewline) {
                let words = line.split(separator: " ")
                guard let index = words.firstIndex(of: "import"), index + 1 < words.count,
                      words[..<index].allSatisfy({ $0.hasPrefix("@") }) else { continue }
                // "import enum DtSvcCore.ShortCommand" names the module second.
                let kinds: Set<Substring> = ["struct", "class", "enum", "protocol", "func", "var", "let", "typealias"]
                let next = kinds.contains(words[index + 1]) && index + 2 < words.count ? index + 2 : index + 1
                names.insert(String(words[next].prefix { $0 != "." }))
            }
        }
        return names
    }

    func testDependenciesPointDownwards() throws {
        let modules = try modules()
        XCTAssertGreaterThan(modules.count, 60, "the manifest was not understood")
        for (name, module) in modules {
            let rank = try XCTUnwrap(Self.ranks[module.layer], "\(name) is in no layer: \(module.path)")
            for dependency in module.dependencies {
                let other = try XCTUnwrap(modules[dependency], "\(name) depends on the unknown \(dependency)")
                XCTAssertLessThanOrEqual(try XCTUnwrap(Self.ranks[other.layer]), rank,
                                         "\(name) (\(module.layer)) depends on \(dependency) (\(other.layer))")
            }
        }
    }

    func testProgramsDoNotUseEachOther() throws {
        let modules = try modules()
        for (name, module) in modules where module.layer == "Apps" {
            for dependency in module.dependencies {
                guard let other = modules[dependency], other.layer == "Apps" || other.layer == "Tools" else { continue }
                XCTAssertEqual(other.program, module.program, "\(name) uses \(dependency) of another program")
            }
        }
    }

    /// SwiftPM lets a module import what only its dependencies declare.
    func testImportsAreDeclared() throws {
        let modules = try modules()
        for (name, module) in modules where !module.isSystemLibrary {
            let used = imports(under: module.path).intersection(modules.keys).subtracting([name])
            XCTAssertEqual(used.subtracting(module.dependencies), [], "\(name) imports what it does not declare")
            XCTAssertEqual(module.dependencies.subtracting(used), [], "\(name) declares what it does not import")
        }
    }

    /// A file is named after its one type; only nested types share it.
    func testEachTypeHasItsFile() throws {
        let type = #"(?m)^(?:(?:public|private|fileprivate|internal|open|final|indirect|@\w+(?:\([^)]*\))?) )*(?:class|struct|enum|protocol|actor) (\w+)"#
        let expression = try NSRegularExpression(pattern: type)
        let folder = Self.root.appendingPathComponent("Sources")
        for case let file as URL in FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil)!
        where file.pathExtension == "swift" {
            let text = try String(contentsOf: file, encoding: .utf8)
            let names = expression.matches(in: text, range: NSRange(text.startIndex..., in: text))
                .compactMap { Range($0.range(at: 1), in: text).map { String(text[$0]) } }
            XCTAssertLessThanOrEqual(names.count, 1, "\(file.lastPathComponent) holds \(names.joined(separator: ", "))")
        }
    }
}
