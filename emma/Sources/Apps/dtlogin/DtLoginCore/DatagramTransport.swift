// Порт на dtlogin/socket.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

/// Датаграмен транспорт: истински UDP сокет или фалшив в тестовете.
public protocol DatagramTransport: AnyObject {
    func receive() -> (data: [UInt8], from: NetAddress)?
    @discardableResult func send(_ data: [UInt8], to: NetAddress) -> Bool
}
