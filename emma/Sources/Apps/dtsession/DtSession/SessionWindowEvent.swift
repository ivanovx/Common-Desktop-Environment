import DtSvcCore
import CX11

enum SessionWindowEvent {
    case windowManagerReady
    case exitSession
    case lockDisplay
    case windowAcknowledged
    /// dtstyle: save the session as home; the start state and confirmation
    /// to use for it.
    case saveToHome(startState: Int, confirmMode: Int)
    /// dtstyle: the given _DT_SM_*_INFO is back to its default.
    case restoreDefault(CustomizedSettings)
    /// dtstyle changed _DT_SM_STATE_INFO; `flags` says which fields.
    case stateChanged(SessionStateInfo, flags: SessionStateInfo.Flags)
    case saverListChanged(String)
    /// A _DT_SM_*_INFO property got a new value.
    case settingsChanged(CustomizedSettings)
}
