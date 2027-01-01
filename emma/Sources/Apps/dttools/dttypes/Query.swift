import DtSvcCore

struct Query {
    var database: String?
    var recordName: String?, fieldName: String?, fieldValue: String?
    /// fld_name with a pattern in -l: only those fields are shown.
    var shownField: String?
    var info = false, name = false, fields = false, values = false
}
