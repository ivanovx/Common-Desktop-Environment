import DtSvcCore

/// What the user sees of an action. `ActionDialogs` in MotifDtSvc shows
/// windows. Called where the invoker delivers; each completion runs once,
/// there too.
public protocol ActionInterface: AnyObject {
    /// Nil when the user gives up.
    func ask(_ questions: [ActionQuestion], action: String, summary: String?, completion: @escaping ([String]?) -> Void)
    /// The action takes fewer arguments than it was given.
    func confirmExtraArguments(_ count: Int, action: String, completion: @escaping (Bool) -> Void)
    func report(_ error: String, action: String)
}
