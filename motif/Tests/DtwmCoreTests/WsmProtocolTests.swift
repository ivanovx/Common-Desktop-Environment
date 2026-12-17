import DtwmCore
import XCTest

final class WsmProtocolTests: XCTestCase {
    private var formats: WSMProtocol.ConfigFormats {
        WSMProtocol.ConfigFormats(
            acceptsDiffs: true,
            global: [
                .init(name: "currentWorkspace", size: 32, isList: false),
                .init(name: "workspaceCount", size: 32, isList: false),
            ],
            window: [.init(name: "workspace", size: 32, isList: false)],
            icon: [.init(name: "workspace", size: 32, isList: false)]
        )
    }

    func testNegotiatedWorkspaceStateRoundTripsWithGlobalAndWindowFormats() throws {
        let global = WSMProtocol.WindowInfo(window: 0, data: [
            .init(name: "currentWorkspace", value: .scalar(2)),
            .init(name: "workspaceCount", value: .scalar(4)),
        ])
        let window = WSMProtocol.WindowInfo(window: 0x1234, data: [
            .init(name: "workspace", value: .scalar(2)),
        ])
        let request = WSMProtocol.Request.getState(window: 0, diffsAllowed: true)
        let reply = WSMProtocol.Reply.getState([global, window])
        let encoded = try WSMProtocol.encode(reply, for: request, formats: formats)

        XCTAssertEqual(
            try WSMProtocol.decodeReply(encoded, for: request, formats: formats),
            reply
        )
    }

    func testWindowListRequestPreservesLocationAndPropertyFilters() throws {
        let request = WSMProtocol.Request.windows(
            locationFlags: 7,
            properties: [0x100, 0x101],
            matches: [
                .init(allowed: [1, 2], prohibited: [3, 4]),
                .init(allowed: [6], prohibited: [5]),
            ]
        )
        let encoded = try WSMProtocol.encode(request)
        XCTAssertEqual(
            try WSMProtocol.decodeRequest(encoded, type: .windows),
            request
        )
    }

    func testConnectAndWindowQueryMatchCWMsmPackWireLayout() throws {
        let connect = try WSMProtocol.encode(.connect(versions: [1, 2]))
        XCTAssertEqual(Array(connect), [0x00, 0x02, 0x01, 0x02])

        let query = WSMProtocol.Request.windows(
            locationFlags: 7,
            properties: [0x100],
            matches: [.init(allowed: [1], prohibited: [2])]
        )
        let queryBytes = try WSMProtocol.encode(query)
        XCTAssertEqual(Array(queryBytes), [
            0x00, 0x00, 0x00, 0x07, // CARD32 location_flag
            0x00, 0x01,             // CARD16 property count
            0x00, 0x00, 0x01, 0x00, // CARD32 property atom
            0x00, 0x01,             // CARD16 match count
            0x00, 0x01,             // CARD16 attributes in pair
            0x00, 0x00, 0x00, 0x01, // allowed property value
            0x00, 0x00, 0x00, 0x02, // prohibited property value
        ])
    }

    func testSelectionNamesAreScreenLocalAndDifferByRole() throws {
        XCTAssertEqual(try WSMProtocol.selectionName(screen: 1, client: .windowManager), "WM_S1")
        XCTAssertEqual(try WSMProtocol.selectionName(screen: 1, client: .workspaceManager), "WSM_S1")
        XCTAssertEqual(
            WSMProtocol.ConfigFormats().format(for: WSMProtocol.iconWindowTag | 0x1234),
            .icon
        )
    }

    func testNegotiationResetAndLegacyErrorCodesMatchWsmPackRules() throws {
        var session = WSMProtocol.Session()
        XCTAssertThrowsError(try session.encode(.getState(window: 0, diffsAllowed: false))) { error in
            XCTAssertEqual((error as? WSMProtocol.CodecError)?.legacyErrorCode, .noConfigFormat)
        }

        session.accept(.configFormat(formats))
        XCTAssertThrowsError(try session.encode(.connect(versions: [1]))) { error in
            XCTAssertEqual((error as? WSMProtocol.CodecError)?.legacyErrorCode, .configFormatAlreadySet)
        }

        _ = try session.encode(.extensions([]))
        XCTAssertTrue(session.formats.global.isEmpty)
        XCTAssertThrowsError(try session.encode(.registerWindow(0x1234))) { error in
            XCTAssertEqual((error as? WSMProtocol.CodecError)?.legacyErrorCode, .noConfigFormat)
        }
    }
}
