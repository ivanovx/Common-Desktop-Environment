// Формат на XDMCP съобщенията (RFC "X Display Manager Control Protocol", версия 1).
// Замества XdmcpRead*/XdmcpWrite* от libXdmcp: чист Swift, без зависимост.
//
// Всички числа са big-endian.
//   ARRAY8        : CARD16 дължина, после байтове
//   ARRAY16       : CARD8 брой, после CARD16 стойности
//   ARRAYofARRAY8 : CARD8 брой, после ARRAY8
//   Заглавие      : CARD16 версия, CARD16 операция, CARD16 дължина на останалото
public let xdmProtocolVersion: UInt16 = 1

public let xdmUDPPort: UInt16 = 177

public let xdmMaxMessageLength = 8192
