// Порт на dtlogin/choose.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

#if canImport(Glibc)
import Glibc
#elseif canImport(Musl)
import Musl
#endif

public enum ChooserLauncher {
    /// FormatChooserArgument: "<семейство 2B><порт 2B><адрес 4B>" в hex.
    public static func formatChooserArgument(chooserAddress: NetAddress?, localAddress: [UInt8],
                                             logger: Logger) -> String? {
        guard let chooser = chooserAddress else {
            logger.error("Cannot get return address for chooser socket\n")
            logger.debug("Cannot get chooser socket address\n")
            return nil
        }
        guard chooser.family == AF_INET else {
            logger.debug("Chooser family \(chooser.family) isn't known\n")
            return nil
        }
        guard chooser.port.count == 2, localAddress.count == 4 else { return nil }
        let family = Int(AF_INET)
        let bytes: [UInt8] = [UInt8(family >> 8), UInt8(family & 0xFF)] + chooser.port + localAddress
        return hexString(bytes)
    }

    /// Всичко от RunChooser() до execute(): аргументи и среда.
    /// `systemEnvironment` е резултатът на systemEnv() от session.c.
    /// nil, ако за дисплея няма зададена chooser програма.
    public static func makeCommand(
        display d: ManagedDisplay,
        access: AccessControl,
        chooserAddress: NetAddress?,
        systemEnvironment: ProcessEnvironment,
        languageList: String,
        logger: Logger = .shared
    ) -> ChooserCommand? {
        logger.debug("RunChooser \(d.name)\n")
        let r = d.resources
        guard let chooser = r.chooser, !chooser.isEmpty else { return nil }

        var args = ProcessEnvironment.parseArgs([], chooser)
        if let xdm = formatChooserArgument(chooserAddress: chooserAddress,
                                           localAddress: access.localAddress, logger: logger) {
            args = ProcessEnvironment.parseArgs(args, "-xdmaddress " + xdm)
        }
        args = ProcessEnvironment.parseArgs(args, "-clientaddress " + hexString(d.clientAddr))
        args = ProcessEnvironment.parseArgs(args, "-connectionType \(d.connectionType)")

        let broadcast = Array("BROADCAST".utf8)
        access.forEachChooserHost(address: d.clientAddr, connectionType: d.connectionType) { _, addr in
            // AddChooserHost
            if addr == broadcast {
                args = ProcessEnvironment.parseArgs(args, "BROADCAST")
            } else if addr.count * 2 + 1 <= 1024 {
                args = ProcessEnvironment.parseArgs(args, hexString(addr))
            }
        }

        var env = systemEnvironment
        if let v = r.authFile { env.set("XAUTHORITY", v) }
        if let v = r.pmSearchPath { env.set("XMICONSEARCHPATH", v) }
        if let v = r.bmSearchPath { env.set("XMICONBMSEARCHPATH", v) }
        if !d.language.isEmpty { env.set("LANG", d.language) }
        if let v = r.langList, !v.isEmpty {
            env.set("LANGLIST", v)
        } else if !languageList.isEmpty {
            env.set("LANGLIST", languageList)
        }
        if let v = r.setup { env.set("XSETUP", v) }
        env.set("DTXSERVERLOCATION", d.displayType.location == .local ? "local" : "remote")

        logger.debug("Running \(args.first ?? "")\n")
        return ChooserCommand(argv: args, environment: env)
    }
}
