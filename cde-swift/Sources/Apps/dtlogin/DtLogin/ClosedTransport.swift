import DtLoginCore

/// Мястото на порта за заявки, докато демонът не отвори сокета си.
final class ClosedTransport: DatagramTransport {
    func receive() -> (data: [UInt8], from: NetAddress)? { nil }
    func send(_ data: [UInt8], to: NetAddress) -> Bool { false }
}
