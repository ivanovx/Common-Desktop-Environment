public enum XdmcpOpcode: UInt16 {
    case broadcastQuery = 1, query, indirectQuery, forwardQuery
    case willing, unwilling, request, accept, decline
    case manage, refuse, failed, keepAlive, alive
}
