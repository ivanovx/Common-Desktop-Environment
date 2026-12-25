// Порт на dtlogin/xdmcp.c: обработка на XDMCP заявки
// (Query, BroadcastQuery, IndirectQuery, ForwardQuery, Request, Manage, KeepAlive)
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).
//
// Протоколът е в XdmcpWire.swift (без libXdmcp). Зависимостите към access.c,
// dm.c и auth.c са протоколи (XdmcpAccess, XdmcpHost), докато не се портнат.
//
// Разлики от C:
//  - ПОПРАВКА: SelectConnectionTypeIndex връща броя адреси, когато всички са
//    loopback, а C кодът проверяваше само `< 0` и четеше извън масива.
//    Тук такава заявка се отхвърля с "No valid address".
//  - forward_respond с непознато семейство (напр. IPv6) в C ползваше неинициализиран
//    адрес; тук се игнорира.
//  - NameToNetworkAddress (статична, никога не извиквана, със безкраен цикъл) не е портната.
//  - Дължината на съобщението се сравнява с реално прочетените байтове
//    (в C: ръчно пресметната формула с същия резултат).
//  - NetworkAddressToName ползва getnameinfo (HostResolver) вместо gethostbyaddr;
//    поддържа само IPv4 адреси, както в C.

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

// MARK: зависимости

/// Функциите на access.c, които xdmcp.c ползва.
public protocol XdmcpAccess {
    func rememberIndirectClient(address: [UInt8], connectionType: UInt16)
    func forgetIndirectClient(address: [UInt8], connectionType: UInt16)
    func isIndirectClient(address: [UInt8], connectionType: UInt16) -> Bool
    func useChooser(address: [UInt8], connectionType: UInt16) -> Bool
    /// ForEachMatchingIndirectHost: вика `body` за всеки хост; true, ако и локалният
    /// хост е в списъка.
    func forEachMatchingIndirectHost(address: [UInt8], connectionType: UInt16,
                                     _ body: (_ connectionType: UInt16, _ address: [UInt8]) -> Void) -> Bool
}

/// Функциите на dm.c и auth.c.
public protocol XdmcpHost: AnyObject {
    func startDisplay(_ d: ManagedDisplay)
    func stopDisplay(_ d: ManagedDisplay)
    func setProtoDisplayAuthorization(_ pdpy: ProtoDisplay, authorizationName: [UInt8])
}

public protocol HostResolver {
    func hostName(forIPv4 address: [UInt8]) -> String?
}

public struct SystemHostResolver: HostResolver {
    public init() {}
    public func hostName(forIPv4 address: [UInt8]) -> String? {
        guard address.count == 4 else { return nil }
        var sin = sockaddr_in()
        #if os(FreeBSD) || os(OpenBSD) || os(NetBSD)
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        sin.sin_family = sa_family_t(AF_INET)
        withUnsafeMutableBytes(of: &sin.sin_addr) { $0.copyBytes(from: address) }

        var host = [CChar](repeating: 0, count: 1025)
        let hostLength = host.count  // socklen_t on Linux, size_t on FreeBSD
        let rc = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                getnameinfo($0, socklen_t(MemoryLayout<sockaddr_in>.size),
                            &host, .init(hostLength), nil, 0, NI_NAMEREQD)
            }
        }
        guard rc == 0 else { return nil }
        return String(cString: host)
    }
}

// MARK: услуга

public final class XdmcpService {
    public let logger: Logger
    public let displays: DisplayList
    public let protoDisplays: ProtoDisplayList
    public var policy: XdmcpPolicy
    public var access: XdmcpAccess
    public weak var host: XdmcpHost?
    public var transport: DatagramTransport
    public var resolver: HostResolver
    public var localHostname: String
    public var removeDomainname: Bool
    public var now: () -> Int

    private var hostnameBytes: [UInt8] = []
    private var globalSessionID: UInt32 = 0

    private static let reasonNoValidAddr = Array("No valid address".utf8)
    private static let reasonNoValidAuth = Array("No valid authorization".utf8)
    private static let reasonNoAuthentic = Array("Server authentication failed".utf8)

    public init(logger: Logger = .shared, displays: DisplayList, protoDisplays: ProtoDisplayList,
                policy: XdmcpPolicy, access: XdmcpAccess, host: XdmcpHost?,
                transport: DatagramTransport, resolver: HostResolver = SystemHostResolver(),
                localHostname: String = LocalHost.name, removeDomainname: Bool = true,
                now: @escaping () -> Int = { Int(time(nil)) }) {
        self.logger = logger
        self.displays = displays
        self.protoDisplays = protoDisplays
        self.policy = policy
        self.access = access
        self.host = host
        self.transport = transport
        self.resolver = resolver
        self.localHostname = localHostname
        self.removeDomainname = removeDomainname
        self.now = now
        initSessionID()
    }

    /// registerHostname
    public func registerHostname(_ name: String) {
        hostnameBytes = Array(name.utf8)
    }

    /// init_session_id: започва от (време & 0x7fff) * 16000.
    public func initSessionID() {
        globalSessionID = UInt32(now() & 0x7fff) &* 16000
    }

    private func nextSessionID() -> UInt32 {
        globalSessionID &+= 1
        return globalSessionID
    }

    private func send(_ packet: [UInt8], to: NetAddress) {
        if !transport.send(packet, to: to) { logger.debug("XdmcpFlush failed\n") }
    }

    // MARK: вход

    /// ProcessRequestSocket: чете един датаграм и отговаря.
    public func processRequestSocket() {
        logger.debug("ProcessRequestSocket\n")
        guard let (data, from) = transport.receive() else {
            logger.debug("XdmcpFill failed\n")
            return
        }
        var reader = XdmcpReader(data)
        guard let header = reader.readHeader() else {
            logger.debug("XdmcpReadHeader failed\n")
            return
        }
        if header.version != xdmProtocolVersion {
            logger.debug("XDMCP header version read was \(header.version), expected \(xdmProtocolVersion)\n")
            return
        }
        logger.debug("Received opcode \(header.opcode) length \(header.length)\n")

        let length = Int(header.length)
        guard let opcode = XdmcpOpcode(rawValue: header.opcode) else { return }
        switch opcode {
        case .broadcastQuery, .query, .indirectQuery, .forwardQuery:
            queryRespond(opcode, &reader, from, length)
        case .request: requestRespond(&reader, from, length)
        case .manage: manageRespond(&reader, from, length)
        case .keepAlive: sendAlive(&reader, from, length)
        default: break   // willing, accept и т.н. са отговори, не заявки
        }
    }

    private func queryRespond(_ op: XdmcpOpcode, _ r: inout XdmcpReader, _ from: NetAddress,
                              _ length: Int) {
        let mark = r.position
        switch op {
        case .broadcastQuery, .query:
            guard let names = r.readArrayOfArray8() else { return }
            if r.position - mark == length { allQueryRespond(from, names, op) }
        case .indirectQuery:
            guard let names = r.readArrayOfArray8() else { return }
            if r.position - mark == length { indirectRespond(from, names) }
        case .forwardQuery:
            forwardRespond(&r, from, length)
        default: break
        }
    }

    // MARK: Query / Indirect / Forward

    private func clientAddress(_ from: NetAddress) -> (address: [UInt8], port: [UInt8], type: UInt16) {
        (from.address, from.port, UInt16(truncatingIfNeeded: from.xFamily))
    }

    /// all_query_respond
    private func allQueryRespond(_ from: NetAddress, _ authenticationNames: [[UInt8]],
                                 _ type: XdmcpOpcode) {
        let family = from.xFamily
        guard family >= 0 else { return }
        let connectionType = UInt16(family)
        let address = from.address
        logger.debug("all_query_respond: conntype=\(connectionType), len=\(address.count)\n")

        if type == .indirectQuery {
            access.rememberIndirectClient(address: address, connectionType: connectionType)
        } else {
            access.forgetIndirectClient(address: address, connectionType: connectionType)
        }

        let authName = policy.chooseAuthentication(authenticationNames)
        let verdict = policy.willing(addr: address, connectionType: connectionType,
                                     opcode: Int(type.rawValue))
        let status = Array(verdict.status.utf8)

        if verdict.accepted {
            send(XdmcpWriter.packet(.willing) {
                $0.writeArray8(authName); $0.writeArray8(hostnameBytes); $0.writeArray8(status)
            }, to: from)
        } else if type == .query {
            send(XdmcpWriter.packet(.unwilling) {
                $0.writeArray8(hostnameBytes); $0.writeArray8(status)
            }, to: from)
        }
    }

    /// indirect_respond
    private func indirectRespond(_ from: NetAddress, _ authenticationNames: [[UInt8]]) {
        let client = clientAddress(from)
        let forward = XdmcpWriter.packet(.forwardQuery) {
            $0.writeArray8(client.address)
            $0.writeArray8(client.port)
            $0.writeArrayOfArray8(authenticationNames)
        }
        let localHostAsWell = access.forEachMatchingIndirectHost(
            address: client.address, connectionType: client.type
        ) { type, address in
            sendForward(forward, connectionType: type, address: address)
        }
        if localHostAsWell { allQueryRespond(from, authenticationNames, .indirectQuery) }
    }

    /// send_forward: само IPv4, на порт 177.
    private func sendForward(_ packet: [UInt8], connectionType: UInt16, address: [UInt8]) {
        guard Int(connectionType) == XFamily.internet, address.count == 4 else { return }
        let to = NetAddress(family: AF_INET, port: [UInt8(xdmUDPPort >> 8), UInt8(xdmUDPPort & 0xFF)],
                            address: address)
        send(packet, to: to)
    }

    /// forward_respond
    private func forwardRespond(_ r: inout XdmcpReader, _ from: NetAddress, _ length: Int) {
        let mark = r.position
        guard let clientAddress = r.readArray8(),
              let clientPort = r.readArray8(),
              let names = r.readArrayOfArray8(),
              r.position - mark == length else { return }

        let client: NetAddress
        switch from.family {
        case AF_INET:
            guard clientAddress.count == 4, clientPort.count == 2 else {
                logger.debug("Forward: bad address length\n"); return
            }
            client = NetAddress(family: AF_INET, port: clientPort, address: clientAddress)
        case AF_UNIX:
            client = NetAddress(family: AF_UNIX, port: [], address: clientAddress)
        default:
            logger.debug("Forward: unsupported address family\n")
            return
        }
        allQueryRespond(client, names, .forwardQuery)
    }

    // MARK: Request

    /// request_respond
    private func requestRespond(_ r: inout XdmcpReader, _ from: NetAddress, _ length: Int) {
        logger.debug("Request\n")
        let mark = r.position
        guard let displayNumber = r.readCard16(),
              let connectionTypes = r.readArray16(),
              let connectionAddresses = r.readArrayOfArray8(),
              let authenticationName = r.readArray8(),
              let authenticationData = r.readArray8(),
              let authorizationNames = r.readArrayOfArray8(),
              let manufacturerDisplayID = r.readArray8() else { return }
        guard r.position - mark == length else {
            logger.debug("Request length error\n")
            return
        }

        func decline(_ reason: [UInt8], _ pdpy: ProtoDisplay?,
                     authName: [UInt8] = [], authData: [UInt8] = []) {
            send(XdmcpWriter.packet(.decline) {
                $0.writeArray8(reason); $0.writeArray8(authName); $0.writeArray8(authData)
            }, to: from)
            if let p = pdpy { protoDisplays.dispose(p) }
        }

        guard !connectionTypes.isEmpty, connectionAddresses.count == connectionTypes.count else {
            return decline(Self.reasonNoValidAddr, nil)
        }

        var pdpy = protoDisplays.find(address: from, displayNumber: displayNumber)
        if pdpy == nil {
            if let reason = policy.accept(displayNumber: displayNumber) {
                return decline(reason, nil)
            }
            let i = policy.selectConnectionTypeIndex(connectionAddresses: connectionAddresses)
            guard i >= 0, i < connectionAddresses.count else {
                return decline(Self.reasonNoValidAddr, nil)
            }
            pdpy = protoDisplays.new(
                address: from, displayNumber: displayNumber, connectionType: connectionTypes[i],
                connectionAddress: connectionAddresses[i], sessionID: nextSessionID(),
                now: now())
        }
        guard let proto = pdpy else {
            return decline(Array("Out of memory".utf8), nil)
        }

        let j = authorizationNames.isEmpty
            ? 0
            : policy.selectAuthorizationTypeIndex(authenticationName: authenticationName,
                                                  authorizationNames: authorizationNames)
        if j < 0 { return decline(Self.reasonNoValidAuth, proto) }

        if !policy.checkAuthentication(pdpy: proto, displayID: manufacturerDisplayID,
                                       name: authenticationName, data: authenticationData) {
            return decline(Self.reasonNoAuthentic, proto)
        }

        var authorizationName: [UInt8] = []
        var authorizationData: [UInt8] = []
        if j < authorizationNames.count {
            host?.setProtoDisplayAuthorization(proto, authorizationName: authorizationNames[j])
            if let auth = proto.xdmcpAuthorization ?? proto.fileAuthorization {
                authorizationName = auth.name
                authorizationData = auth.data
            }
        }

        send(XdmcpWriter.packet(.accept) {
            $0.writeCard32(proto.sessionID)
            $0.writeArray8(proto.authenticationName)
            $0.writeArray8(proto.authenticationData)
            $0.writeArray8(authorizationName)
            $0.writeArray8(authorizationData)
        }, to: from)
    }

    // MARK: Manage

    /// manage
    private func manageRespond(_ r: inout XdmcpReader, _ from: NetAddress, _ length: Int) {
        logger.debug("Manage\n")
        let mark = r.position
        guard let sessionID = r.readCard32(),
              let displayNumber = r.readCard16(),
              let displayClass = r.readArray8(),
              r.position - mark == length else { return }

        let pdpy = protoDisplays.find(address: from, displayNumber: displayNumber)
        logger.debug("Manage: session \(sessionID) pdpy \(pdpy == nil ? "nil" : "found")\n")

        guard let proto = pdpy, proto.sessionID == sessionID else {
            if pdpy == nil,
               let existing = displays.find(address: from, displayNumber: displayNumber),
               existing.sessionID == sessionID {
                logger.debug("Manage: duplicate Manage for a running session\n")
                return
            }
            send(XdmcpWriter.packet(.refuse) { $0.writeCard32(sessionID) }, to: from)
            return
        }

        guard let name = networkAddressToName(connectionType: proto.connectionType,
                                              address: proto.connectionAddress,
                                              displayNumber: proto.displayNumber) else {
            sendFailed(to: from, name: "(no name)", sessionID: sessionID, reason: "out of memory")
            return
        }
        logger.debug("Manage: display name \(name)\n")

        if let old = displays.find(name: name) {
            logger.debug("Manage: stopping existing display \(name)\n")
            host?.stopDisplay(old)
        }

        let cls = displayClass.isEmpty ? nil : String(decoding: displayClass, as: UTF8.self)
        guard let d = displays.new(name: name, displayClass: cls) else {
            sendFailed(to: from, name: name, sessionID: sessionID, reason: "out of memory")
            return
        }
        d.displayType = DisplayType(location: .foreign, lifetime: .transient, origin: .fromXDMCP)
        d.sessionID = proto.sessionID
        d.from = from
        d.displayNumber = proto.displayNumber

        let client = clientAddress(from)
        d.useChooser = false
        if access.isIndirectClient(address: client.address, connectionType: client.type) {
            access.forgetIndirectClient(address: client.address, connectionType: client.type)
            if access.useChooser(address: client.address, connectionType: client.type) {
                d.useChooser = true
                logger.debug("Use chooser for \(name)\n")
            }
        }
        d.clientAddr = client.address
        d.connectionType = client.type

        if let file = proto.fileAuthorization {
            d.authorizations = [file]
            proto.fileAuthorization = nil
        }
        protoDisplays.dispose(proto)
        host?.startDisplay(d)
    }

    // MARK: Failed / KeepAlive

    private func sendFailed(to: NetAddress, name: String, sessionID: UInt32, reason: String) {
        let text = "Session \(sessionID) failed for display \(name): \(reason)"
        send(XdmcpWriter.packet(.failed) {
            $0.writeCard32(sessionID)
            $0.writeArray8(Array(text.utf8.prefix(255)))
        }, to: to)
    }

    /// SendFailed (извиква се от dm.c за вече създаден дисплей)
    public func sendFailed(_ d: ManagedDisplay, reason: String) {
        logger.debug("Send failed \(d.name) \(d.sessionID) \(reason)\n")
        guard let to = d.from else { return }
        sendFailed(to: to, name: d.name, sessionID: d.sessionID, reason: reason)
    }

    /// send_alive
    private func sendAlive(_ r: inout XdmcpReader, _ from: NetAddress, _ length: Int) {
        let mark = r.position
        guard let displayNumber = r.readCard16(), let sessionID = r.readCard32(),
              r.position - mark == length else { return }

        var running: UInt8 = 0
        var reportedSession: UInt32 = 0
        let d = displays.find(sessionID: sessionID)
            ?? displays.find(address: from, displayNumber: displayNumber)
        if let d = d, d.status == .running {
            running = 1
            reportedSession = d.sessionID
        }
        logger.debug("send_alive: running \(running) session \(reportedSession)\n")
        send(XdmcpWriter.packet(.alive) {
            $0.writeCard8(running); $0.writeCard32(reportedSession)
        }, to: from)
    }

    // MARK: имена

    /// NetworkAddressToName: "хост:N" или ":N" за локалния хост; при неуспех
    /// "a.b.c.d:N". Само IPv4.
    public func networkAddressToName(connectionType: UInt16, address: [UInt8],
                                     displayNumber: UInt16) -> String? {
        guard Int(connectionType) == XFamily.internet, address.count == 4 else { return nil }

        if let name = resolver.hostName(forIPv4: address), !name.isEmpty, name.first != "." {
            if name == localHostname { return ":\(displayNumber)" }

            var short = name
            if removeDomainname,
               let localDot = localHostname.firstIndex(of: "."),
               let remoteDot = name.firstIndex(of: "."),
               localHostname[localHostname.index(after: localDot)...]
                == name[name.index(after: remoteDot)...] {
                short = String(name[..<remoteDot])
            }
            return "\(short):\(displayNumber)"
        }
        return "\(address[0]).\(address[1]).\(address[2]).\(address[3]):\(displayNumber)"
    }

    /// NetworkAddressToHostname (за access.c)
    public func networkAddressToHostname(connectionType: UInt16, address: [UInt8]) -> String? {
        guard Int(connectionType) == XFamily.internet, address.count == 4 else { return nil }
        if let name = resolver.hostName(forIPv4: address), !name.isEmpty { return name }
        let dotted = "\(address[0]).\(address[1]).\(address[2]).\(address[3])"
        logger.error("Cannot convert Internet address \(dotted) to host name\n")
        return dotted
    }
}
