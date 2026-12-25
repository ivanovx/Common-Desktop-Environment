// dtchooser: избор на хост за X терминал (chooser.c, dtchooser.c).
//
//   dtchooser [-xdmaddress HEX] [-clientaddress HEX] [-connectionType N] хост...
//
// Хостовете са имена, адреси в hex или BROADCAST. На всеки се праща XDMCP Query и
// се показват отговорилите с Willing. Изборът отива на dtlogin през -xdmaddress.

import CCairo
import DtLoginCore
import DtPanelCore
import Foundation
import MotifGraphics
import MotifX11
#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

struct ChooserArguments: Equatable {
    /// Адресът и портът на dtlogin за отговора.
    var manager: (address: [UInt8], port: UInt16)?
    var client: [UInt8] = []
    var connectionType: UInt16 = 0
    var hosts: [String] = []

    static func == (a: Self, b: Self) -> Bool {
        a.manager?.address == b.manager?.address && a.manager?.port == b.manager?.port && a.client == b.client
            && a.connectionType == b.connectionType && a.hosts == b.hosts
    }

    static func bytes(hex: String) -> [UInt8]? {
        let digits = Array(hex)
        guard digits.count % 2 == 0, !digits.isEmpty else { return nil }
        var out: [UInt8] = []
        for i in stride(from: 0, to: digits.count, by: 2) {
            guard let byte = UInt8(String(digits[i...i + 1]), radix: 16) else { return nil }
            out.append(byte)
        }
        return out
    }

    init(_ arguments: [String]) {
        var i = arguments.startIndex
        func value() -> String { i += 1; return i < arguments.count ? arguments[i] : "" }
        while i < arguments.count {
            switch arguments[i] {
            case "-xdmaddress":
                // семейство (2), порт (2), IPv4 адрес (4)
                if let bytes = Self.bytes(hex: value()), bytes.count == 8, bytes[0] == 0, bytes[1] == UInt8(AF_INET) {
                    manager = (Array(bytes[4...]), UInt16(bytes[2]) << 8 | UInt16(bytes[3]))
                }
            case "-clientaddress": client = Self.bytes(hex: value()) ?? []
            case "-connectionType": connectionType = UInt16(value()) ?? 0
            case "-render", "-size": _ = value()
            default: hosts.append(arguments[i])
            }
            i += 1
        }
    }
}

struct FoundHost: Equatable {
    var name: String
    var status: String
    var address: [UInt8]
}

/// Заявките по XDMCP, само IPv4.
final class HostQuery {
    let fd: Int32
    private let targets: [[UInt8]]

    init?(_ hosts: [String], interfaces: [[UInt8]] = SystemNetworkInterfaces().ipv4Addresses()) {
        #if os(Linux)
        fd = socket(AF_INET, Int32(SOCK_DGRAM.rawValue), 0)
        #else
        fd = socket(AF_INET, SOCK_DGRAM, 0)
        #endif
        guard fd >= 0 else { return nil }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, 4)
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        let resolver = SystemHostAddressResolver()
        targets = hosts.flatMap { host -> [[UInt8]] in
            if host == "BROADCAST" { return [[255, 255, 255, 255]] }
            if host.count == 8, let bytes = ChooserArguments.bytes(hex: host) { return [bytes] }
            return resolver.ipv4Address(ofHost: host).map { [$0] } ?? []
        }
    }

    deinit { close(fd) }

    private static func address(_ bytes: [UInt8], port: UInt16) -> sockaddr_in {
        var sin = sockaddr_in()
        #if os(FreeBSD) || os(OpenBSD) || os(NetBSD)
        sin.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        #endif
        sin.sin_family = sa_family_t(AF_INET)
        sin.sin_port = port.bigEndian
        withUnsafeMutableBytes(of: &sin.sin_addr) { $0.copyBytes(from: bytes.prefix(4)) }
        return sin
    }

    func send(port: UInt16 = 177) {
        for target in targets {
            let opcode: XdmcpOpcode = target == [255, 255, 255, 255] ? .broadcastQuery : .query
            let packet = XdmcpWriter.packet(opcode) { $0.writeArrayOfArray8([]) }
            var sin = Self.address(target, port: port)
            withUnsafePointer(to: &sin) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    _ = sendto(fd, packet, packet.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    static func decode(_ packet: [UInt8], from address: [UInt8]) -> FoundHost? {
        var reader = XdmcpReader(packet)
        guard let header = reader.readHeader(), header.opcode == XdmcpOpcode.willing.rawValue,
              reader.readArray8() != nil, let name = reader.readArray8(), let status = reader.readArray8() else { return nil }
        func text(_ bytes: [UInt8]) -> String {
            String(String(decoding: bytes, as: UTF8.self).unicodeScalars.filter { $0.value >= 32 }.map(Character.init))
        }
        return FoundHost(name: name.isEmpty ? address.map(String.init).joined(separator: ".") : text(name),
                         status: text(status), address: address)
    }

    /// Всички чакащи отговори.
    func receive() -> [FoundHost] {
        var found: [FoundHost] = []
        while true {
            var buffer = [UInt8](repeating: 0, count: 8192)
            var sin = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &sin) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { recvfrom(fd, &buffer, buffer.count, 0, $0, &length) }
            }
            guard count >= 0 else { return found }
            let address = withUnsafeBytes(of: sin.sin_addr) { Array($0) }
            if let host = Self.decode(Array(buffer[0..<count]), from: address) { found.append(host) }
        }
    }

    /// Изборът към ProcessChooserSocket.
    static func reply(_ choice: [UInt8], _ arguments: ChooserArguments) -> Bool {
        guard let manager = arguments.manager else { return false }
        #if os(Linux)
        let fd = socket(AF_INET, Int32(SOCK_STREAM.rawValue), 0)
        #else
        let fd = socket(AF_INET, SOCK_STREAM, 0)
        #endif
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var sin = address(manager.address, port: manager.port)
        let connected = withUnsafePointer(to: &sin) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size)) }
        }
        guard connected == 0 else { return false }
        var writer = XdmcpWriter()
        writer.writeArray8(arguments.client)
        writer.writeCard16(arguments.connectionType)
        writer.writeArray8(choice)
        return write(fd, writer.bytes, writer.bytes.count) == writer.bytes.count
    }
}

final class ChooserDialog: ScreenDialog {
    enum Action: Equatable { case accept(FoundHost), update, cancel }

    private static let titles = [("Accept", 0), ("Update", 0), ("Cancel", 0)]
    private static let lines = 10
    private static let lineHeight = 22

    private(set) var hosts: [FoundHost] = []
    private(set) var selected = 0
    private var offset = 0
    private var hovered: Int?
    private var lastPress: (line: Int, time: Date)?
    var needsDisplay = true
    var message = "" { didSet { needsDisplay = true } }
    var perform: (Action) -> Void = { _ in }

    let size = DialogFrame.size(client: 440, 376)
    private var origin: Area { DialogFrame.client(width: size.width, height: size.height) }
    private var list: Area { Area(x: origin.x + 14, y: origin.y + 50, width: 412, height: Self.lines * Self.lineHeight + 4) }
    private func line(_ i: Int) -> Area {
        Area(x: list.x + 2, y: list.y + 2 + i * Self.lineHeight, width: list.width - 16, height: Self.lineHeight)
    }
    func button(_ i: Int) -> Area { Area(x: origin.x + 14 + i * 100, y: origin.y + 336, width: 94, height: 28) }

    func add(_ host: FoundHost) {
        needsDisplay = true
        if let i = hosts.firstIndex(where: { $0.address == host.address }) { hosts[i] = host; return }
        let current = hosts.indices.contains(selected) ? hosts[selected].address : nil
        hosts.append(host)
        hosts.sort { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        selected = hosts.firstIndex { $0.address == current } ?? 0
        reveal()
    }

    private func reveal() { offset = min(max(offset, selected - Self.lines + 1), max(0, selected)) }

    func draw(_ context: OpaquePointer) {
        let p = Painter(context)
        p.window(Area(x: 0, y: 0, width: size.width, height: size.height), title: "Login Host Chooser")
        p.font(20, bold: true, family: "Serif")
        p.label("Choose a host to log in to", in: Area(x: origin.x + 14, y: origin.y + 10, width: 412, height: 32), align: .center)
        p.sunken(list, focused: true)
        for i in 0..<min(Self.lines, hosts.count - offset) {
            let host = hosts[offset + i], area = line(i)
            let isSelected = offset + i == selected
            if isSelected { p.selection(area) }
            p.font()
            p.label(host.name, in: Area(x: area.x + 6, y: area.y, width: 180, height: area.height), color: isSelected ? Painter.white : Painter.text)
            p.label(host.status, in: Area(x: area.x + 194, y: area.y, width: area.width - 200, height: area.height),
                    color: isSelected ? Painter.white : Painter.disabled)
        }
        p.scrollBar(Area(x: list.maxX - 12, y: list.y + 2, width: 10, height: list.height - 4),
                    offset: offset, visible: Self.lines, total: hosts.count)
        p.font(12, bold: true)
        let text = !message.isEmpty ? message : hosts.isEmpty ? "Looking for hosts…" : ""
        p.label(text, in: Area(x: origin.x + 14, y: list.maxY + 8, width: 412, height: 20), align: .center,
                color: message.isEmpty ? Painter.text : Painter.error)
        for (i, (title, mnemonic)) in Self.titles.enumerated() {
            p.button(title, in: button(i), style: i == 0 ? .launch : .normal, mnemonic: mnemonic, pressed: false,
                     hovered: hovered == i, focused: false, enabled: i != 0 || !hosts.isEmpty)
        }
    }

    private func activate(_ i: Int) {
        switch i {
        case 0: if hosts.indices.contains(selected) { perform(.accept(hosts[selected])) }
        case 1:
            hosts = []
            selected = 0
            offset = 0
            message = ""
            perform(.update)
        default: perform(.cancel)
        }
    }

    func key(_ key: KeyInput) {
        needsDisplay = true
        switch key.symbol {
        case KeySymbol.up: selected = max(0, selected - 1)
        case KeySymbol.down: selected = max(0, min(hosts.count - 1, selected + 1))
        case KeySymbol.pageUp: selected = max(0, selected - Self.lines)
        case KeySymbol.pageDown: selected = max(0, min(hosts.count - 1, selected + Self.lines))
        case KeySymbol.enter, KeySymbol.keypadEnter: return activate(0)
        case KeySymbol.escape: return activate(2)
        default:
            let letter = KeySymbol.character(key.symbol)?.lowercased()
            if let i = Self.titles.firstIndex(where: { $0.0.prefix(1).lowercased() == letter }) { activate(i) }
            return
        }
        reveal()
    }

    func pointer(_ event: PointerEvent, x: Int, y: Int) {
        let target = (0..<3).first { button($0).contains(x: x, y: y) }
        switch event {
        case .motion: if target != hovered { hovered = target; needsDisplay = true }
        case .release: if let target { activate(target) }
        case .scrollUp, .scrollDown:
            offset = max(0, min(hosts.count - Self.lines, offset + (event == .scrollUp ? -3 : 3)))
            needsDisplay = true
        case .press:
            guard let i = (0..<Self.lines).first(where: { line($0).contains(x: x, y: y) }), offset + i < hosts.count else { return }
            needsDisplay = true
            let isDouble = lastPress.map { $0.line == offset + i && Date().timeIntervalSince($0.time) < 0.4 } ?? false
            selected = offset + i
            lastPress = (selected, Date())
            if isDouble { activate(0) }
        }
    }
}

public enum ChooserApp {
    public static func main(_ arguments: [String]) -> Int32 {
        let parsed = ChooserArguments(Array(arguments.dropFirst()))
        let environment = ProcessInfo.processInfo.environment
        let background = Background.stored(in: environment[GreeterVariable.background])
        let dialog = ChooserDialog()
        if let request = RenderRequest(arguments) {
            return render(dialog, background: background, width: request.width, height: request.height, to: request.path) ? 0 : 1
        }
        guard let query = HostQuery(parsed.hosts.isEmpty ? ["BROADCAST"] : parsed.hosts),
              let display = ScreenWindow.openDisplay() else { return 1 }
        let window = ScreenWindow(display: display, dialog: dialog, background: background)
        do { try window.grab(server: false, seconds: 3) } catch { return 1 }

        var exitCode: Int32?
        // Заявката може да се изгуби: повтаря се няколко пъти, както в C.
        func ask() {
            for i in 0..<4 { window.scheduler.schedule("query\(i)", after: Double(i) * 2) { query.send() } }
            window.scheduler.schedule("nobody", after: 10) {
                if dialog.hosts.isEmpty { dialog.message = "No hosts answered." }
            }
        }
        dialog.perform = { action in
            switch action {
            case .update: ask()
            case .cancel: exitCode = 0
            case .accept(let host):
                if parsed.manager == nil {
                    print(host.name)
                    exitCode = 0
                } else if HostQuery.reply(host.address, parsed) {
                    exitCode = 0
                } else {
                    dialog.message = "The login manager did not accept the choice."
                }
            }
        }
        ask()
        window.run(sources: [X11EventLoop.Source(fileDescriptor: query.fd) {
            query.receive().forEach(dialog.add)
            return true
        }]) { exitCode == nil }
        window.close()
        return exitCode ?? 1
    }
}
