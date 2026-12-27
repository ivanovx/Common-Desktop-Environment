struct EditRecord {
    var location: Int
    var removed: [Unicode.Scalar]
    var inserted: [Unicode.Scalar]
    var cursorBefore: Int
    var cursorAfter: Int
    var revisionBefore: Int
    var revisionAfter: Int
    var kind: EditKind
}
