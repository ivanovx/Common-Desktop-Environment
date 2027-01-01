// Порт на dtlogin/xdmcp.c.
// Оригинал: (c) 1988 MIT, (c) 1993-2012 The Open Group, LGPL-2.0-or-later
// (производно произведение).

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
