import Foundation
import XCTest

/// The desktop speaks English; only the keyboard has other languages.
final class LanguageTests: XCTestCase {
    /// The letters that a key of a Cyrillic keyboard types.
    private static let keyboard: Set<String> = ["KeyText.swift", "KeySymbolText.swift"]

    func testTextsAreEnglish() throws {
        var root = URL(fileURLWithPath: #filePath)
        for _ in 0..<3 { root.deleteLastPathComponent() }
        let files = try XCTUnwrap(FileManager.default.enumerator(at: root.appendingPathComponent("Sources"), includingPropertiesForKeys: nil))
        for case let file as URL in files where file.pathExtension == "swift" && !Self.keyboard.contains(file.lastPathComponent) {
            let text = try String(contentsOf: file, encoding: .utf8)
            for (number, line) in text.split(separator: "\n", omittingEmptySubsequences: false).enumerated() {
                let code = line.range(of: "//").map { line[..<$0.lowerBound] } ?? line[...]
                XCTAssertFalse(code.unicodeScalars.contains { (0x400..<0x530).contains($0.value) },
                               "\(file.lastPathComponent):\(number + 1): \(line)")
            }
        }
    }
}
