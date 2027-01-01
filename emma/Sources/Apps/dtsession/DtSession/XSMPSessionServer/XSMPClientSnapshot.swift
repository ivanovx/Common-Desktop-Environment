import CICE
import CSM

struct XSMPClientSnapshot {
    let clientID: String
    let clientHost: String
    let properties: [XSMPPropertySnapshot]

    func property(_ name: String) -> XSMPPropertySnapshot? {
        properties.first { $0.name == name }
    }
}
