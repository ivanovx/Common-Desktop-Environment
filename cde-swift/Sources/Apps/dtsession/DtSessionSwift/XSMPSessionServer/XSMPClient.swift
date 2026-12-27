import Dispatch
import CICE
import CSM
import Foundation

/// One XSMP client: its libSM connection and the properties it has set.
final class XSMPClient {
    unowned let server: XSMPSessionServer
    var sms: SmsConn?
    var ice: IceConn?
    var clientID: String?
    var active = false
    var saveDone = false
    var phase2Requested = false
    var properties: [XSMPPropertySnapshot] = []

    init(server: XSMPSessionServer, sms: SmsConn?) {
        self.server = server
        self.sms = sms
        ice = sms.flatMap { SmsGetIceConnection($0) }
    }

    var opaque: UnsafeMutableRawPointer { Unmanaged.passUnretained(self).toOpaque() }

    static func from(_ data: SmPointer?) -> XSMPClient? {
        data.map { Unmanaged<XSMPClient>.fromOpaque($0).takeUnretainedValue() }
    }
}
