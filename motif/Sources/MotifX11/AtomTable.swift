import CX11
#if canImport(Glibc)
import Glibc
#endif

/// Interns many atoms in one server round trip.
///
/// XInternAtom is synchronous: the window manager used to intern ~90 atoms
/// one by one at startup, i.e. ~90 round trips before it could manage a
/// window. XInternAtoms batches them into a single request/reply exchange.
public struct AtomTable {
    private var atoms: [String: Atom]

    public init(display: OpaquePointer, names: [String]) {
        var unique: [String] = []
        var seen = Set<String>()
        for name in names where seen.insert(name).inserted { unique.append(name) }
        var result = [Atom](repeating: 0, count: unique.count)
        var cStrings = unique.map { strdup($0) }
        defer { cStrings.forEach { free($0) } }
        let status = cStrings.withUnsafeMutableBufferPointer { names in
            result.withUnsafeMutableBufferPointer { output in
                XInternAtoms(display, names.baseAddress, Int32(names.count), 0, output.baseAddress)
            }
        }
        var table: [String: Atom] = [:]
        table.reserveCapacity(unique.count)
        for (index, name) in unique.enumerated() {
            // Fall back to individual interning if the batch failed.
            table[name] = status != 0 ? result[index] : XInternAtom(display, name, 0)
        }
        atoms = table
    }

    /// The atom for `name`; names must have been listed at construction.
    public subscript(_ name: String) -> Atom {
        guard let atom = atoms[name] else {
            preconditionFailure("atom \(name) was not interned by AtomTable")
        }
        return atom
    }

    public func atom(_ name: String) -> Atom? { atoms[name] }
}
