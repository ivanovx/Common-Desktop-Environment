import DtsessionICE
import DtsessionSM
import Foundation
import XCTest
@testable import DtSessionSwift

/// What the test's libSM client has been told by the session manager.
private final class ClientState {
    var saveRequests = 0
    var saveCompletes = 0
    var dies = 0
}

/// The XSMP server written in Swift against a real libSM client in the same process.
final class XSMPServerTests: XCTestCase {
    private var events: [(XSMPEvent, String?, Int32, Int32)] = []
    private let lock = NSLock()

    private func recorded() -> [(XSMPEvent, String?, Int32, Int32)] {
        lock.lock(); defer { lock.unlock() }
        return events
    }

    /// Runs the client's side of the protocol until `done` holds or time runs out.
    private func pump(_ connection: SmcConn, until done: () -> Bool) -> Bool {
        let ice = SmcGetIceConnection(connection)!
        let deadline = Date().addingTimeInterval(5)
        while Date() < deadline {
            if done() { return true }
            var descriptor = pollfd(fd: IceConnectionNumber(ice), events: Int16(POLLIN), revents: 0)
            if poll(&descriptor, 1, 50) > 0 { _ = IceProcessMessages(ice, nil, nil) }
        }
        return done()
    }

    func testRegisterPropertiesSaveAndClose() throws {
        let home = FileManager.default.temporaryDirectory
            .appendingPathComponent("xsmp-test-\(getpid())")
        try FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: home) }
        setenv("ICEAUTHORITY", home.appendingPathComponent(".ICEauthority").path, 1)

        let server = try XSMPSessionServer { [weak self] event, _, value, first, second, _, _ in
            guard let self, let kind = XSMPEvent(rawValue: event) else { return }
            self.lock.lock(); self.events.append((kind, value, first, second)); self.lock.unlock()
        }
        defer { server.close() }
        XCTAssertFalse(server.networkIDs.isEmpty)

        let state = ClientState()
        let data = Unmanaged.passUnretained(state).toOpaque()
        var callbacks = SmcCallbacks()
        callbacks.save_yourself.callback = { connection, data, _, _, _, _ in
            Unmanaged<ClientState>.fromOpaque(data!).takeUnretainedValue().saveRequests += 1
            SmcSaveYourselfDone(connection, 1)
        }
        callbacks.save_yourself.client_data = data
        callbacks.die.callback = { _, data in
            Unmanaged<ClientState>.fromOpaque(data!).takeUnretainedValue().dies += 1
        }
        callbacks.die.client_data = data
        callbacks.save_complete.callback = { _, data in
            Unmanaged<ClientState>.fromOpaque(data!).takeUnretainedValue().saveCompletes += 1
        }
        callbacks.save_complete.client_data = data
        callbacks.shutdown_cancelled.callback = { _, _ in }
        callbacks.shutdown_cancelled.client_data = data
        let mask = UInt(SmcSaveYourselfProcMask | SmcDieProcMask |
                        SmcSaveCompleteProcMask | SmcShutdownCancelledProcMask)

        var error = [CChar](repeating: 0, count: 256)
        var clientID: UnsafeMutablePointer<CChar>?
        var networkIDs = Array(server.networkIDs.utf8CString)
        let connection = try XCTUnwrap(networkIDs.withUnsafeMutableBufferPointer {
            SmcOpenConnection($0.baseAddress, nil, SmProtoMajor, SmProtoMinor, mask, &callbacks,
                              nil, &clientID, Int32(error.count), &error)
        }, String(cString: error))
        let identifier = clientID.map { String(cString: $0) } ?? ""
        free(clientID)
        XCTAssertFalse(identifier.isEmpty)

        // A new client is asked for a local save right after it registers.
        XCTAssertTrue(pump(connection) { state.saveRequests == 1 && state.saveCompletes == 1 })

        var value = Array("xclient-test".utf8)
        try value.withUnsafeMutableBytes { bytes in
            var propValue = SmPropValue(length: Int32(bytes.count), value: bytes.baseAddress)
            try withUnsafeMutablePointer(to: &propValue) { valuePointer in
                var property = SmProp(name: strdup(SmProgram), type: strdup(SmARRAY8),
                                      num_vals: 1, vals: valuePointer)
                defer { free(property.name); free(property.type) }
                try withUnsafeMutablePointer(to: &property) { propertyPointer in
                    var list: [UnsafeMutablePointer<SmProp>?] = [propertyPointer]
                    SmcSetProperties(connection, 1, &list)
                    XCTAssertTrue(pump(connection) {
                        server.clientSnapshots().first?.property(SmProgram) != nil
                    })
                    _ = try XCTUnwrap(server.clientSnapshots().first)
                }
            }
        }
        let snapshot = try XCTUnwrap(server.clientSnapshots().first)
        XCTAssertEqual(snapshot.clientID, identifier)
        XCTAssertEqual(snapshot.property(SmProgram)?.type, SmARRAY8)
        XCTAssertEqual(snapshot.property(SmProgram)?.values, [Data("xclient-test".utf8)])
        XCTAssertEqual(server.connectedClientCount, 1)

        // A session save goes to the client and reports back without a client.
        XCTAssertTrue(server.startSave())
        XCTAssertTrue(pump(connection) { state.saveRequests == 2 && state.saveCompletes == 2 })
        XCTAssertTrue(pump(connection) {
            self.recorded().contains { $0.0 == .saveDone && $0.2 == 1 && $0.3 == 0 }
        })

        SmcCloseConnection(connection, 0, nil)
        let deadline = Date().addingTimeInterval(5)
        while server.connectedClientCount > 0, Date() < deadline { usleep(20_000) }
        XCTAssertEqual(server.connectedClientCount, 0)
        let kinds = recorded().map(\.0)
        XCTAssertTrue(kinds.contains(.accepted))
        XCTAssertTrue(kinds.contains(.registered))
        XCTAssertTrue(kinds.contains(.propertiesChanged))
        XCTAssertTrue(kinds.contains(.closed))

        // The cookies are in the authority file while the server runs.
        let authority = try Data(contentsOf: home.appendingPathComponent(".ICEauthority"))
        XCTAssertTrue(String(decoding: authority, as: UTF8.self).contains("MIT-MAGIC-COOKIE-1"))
    }
}
