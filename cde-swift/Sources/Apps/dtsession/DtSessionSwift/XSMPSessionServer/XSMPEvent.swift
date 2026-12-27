import CICE
import CSM

/// What the XSMP server reports to the session manager.
enum XSMPEvent: Int32 {
    case accepted = 1
    case registered
    case saveRequest
    case saveDone
    case phase2Request
    case interactRequest
    case interactDone
    case closed
    case propertiesChanged
    case shutdownCancelled
}
