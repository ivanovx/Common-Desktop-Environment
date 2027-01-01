public protocol LoginSession: AnyObject {
    /// Името може да е променено от PAM модул.
    var userName: String { get }
    /// Подготвя сесията (като root). Връща средата за нея или nil при отказ.
    func open(identity: ProcessIdentity, environment: [String]) -> [String]?
    func close()
}
