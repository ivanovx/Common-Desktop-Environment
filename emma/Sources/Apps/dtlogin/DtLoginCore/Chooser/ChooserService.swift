// Порт на dtlogin/choose.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public final class ChooserService {
    public let registry: IndirectRegistry
    private let logger: Logger
    /// Колко милисекунди чакаме клиента след accept().
    public var readTimeoutMs: Int32 = 5000

    public init(registry: IndirectRegistry, logger: Logger = .shared) {
        self.registry = registry
        self.logger = logger
    }

    /// ProcessChooserSocket: приема връзка и записва избора. false при грешка в accept().
    @discardableResult
    public func processChooserSocket(listenFd fd: Int32) -> Bool {
        logger.debug("Process chooser socket\n")
        let client = accept(fd, nil, nil)
        if client == -1 {
            logger.error("Cannot accept chooser connection\n")
            return false
        }
        defer { close(client) }
        logger.debug("Accepted \(client)\n")

        var pfd = pollfd(fd: client, events: Int16(POLLIN), revents: 0)
        guard poll(&pfd, 1, readTimeoutMs) > 0 else {
            logger.error("Choice response read error: timeout\n")
            return true
        }

        var buffer = [UInt8](repeating: 0, count: 1024)
        let n = buffer.withUnsafeMutableBytes { read(client, $0.baseAddress, $0.count) }
        logger.debug("Read returns \(n)\n")
        guard n > 0 else {
            logger.error("Choice response read error \(String(cString: strerror(errno)))\n")
            return true
        }

        var reader = XdmcpReader(Array(buffer[0..<n]))
        if let address = reader.readArray8(),
           let type = reader.readCard16(),
           let choice = reader.readArray8() {
            logger.debug("Read from chooser successfully\n")
            if !registry.registerChoice(client: address, type: type, choice: choice) {
                logger.debug("Invalid chooser reply\n")
            }
        }
        return true
    }
}
