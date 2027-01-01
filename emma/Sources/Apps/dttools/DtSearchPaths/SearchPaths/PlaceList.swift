import DtSvcCore
import Foundation

/// A list as it is written: `host:/path`, `host:`, `/path` or `host`,
/// separated by commas.
struct PlaceList {
    private(set) var places: [Place] = []

    /// A host without a path stands for its `configuration` directory.
    init(_ text: String, configuration: String) {
        var host: String?
        func add(_ place: Place) { if !places.contains(place) { places.append(place) } }
        for part in text.split(omittingEmptySubsequences: false, whereSeparator: { $0 == ":" || $0 == "," }) {
            let word = part.trimmingCharacters(in: .whitespaces)
            if word.hasPrefix("/") {
                add(Place(host: host ?? Place.localHost, path: word))
                host = nil
            } else {
                // `host:,` and `host,host`: the one before has no path.
                if let host { add(Place(host: host, path: configuration)) }
                host = word.isEmpty ? nil : word
            }
        }
        if let host { add(Place(host: host, path: configuration)) }
    }
}
