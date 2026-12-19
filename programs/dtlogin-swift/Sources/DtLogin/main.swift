// dtlogin: демонът за вход (dtlogin_main.c, main() от dm.c).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif
import DtLoginCore
import DtLoginX11

/// Мястото на порта за заявки, докато демонът не отвори сокета си.
final class ClosedTransport: DatagramTransport {
    func receive() -> (data: [UInt8], from: NetAddress)? { nil }
    func send(_ data: [UInt8], to: NetAddress) -> Bool { false }
}

let logger = Logger.shared
let loader = ResourceLoader(argv: CommandLine.arguments)
let displays = DisplayList()
let access = AccessControl(accessFile: nil)
let authorization = Authorization(authDir: nil)
let xserver = XServerManager(connector: XlibConnector(), pseudoUser: PseudoUser(uid: 0, gid: 0))

let manager = DisplayManager(
    loader: loader, displays: displays, sockets: XdmcpSockets(), access: access,
    authorization: authorization, xserver: xserver,
    chooserService: ChooserService(registry: access.registry),
    makeRunner: { SessionController(manager: $0) })
manager.setXAuthorization = XlibConnector.setAuthorization
manager.xdmcp = XdmcpService(
    displays: displays, protoDisplays: ProtoDisplayList(),
    policy: XdmcpPolicy(
        supportsXdmAuth: false,
        isValidAuthorization: { authorization.isValid($0) },
        acceptableDisplayAddress: { address, type, opcode in
            access.acceptableDisplayAddress(address: address, connectionType: type, opcode: opcode)
        }),
    access: access, host: manager, transport: ClosedTransport())
access.clientHostname = { [weak manager] type, address in
    manager?.xdmcp?.networkAddressToHostname(connectionType: type, address: address)
}

exit(manager.run(program: CommandLine.arguments.first ?? "dtlogin"))
