import XCTest
@testable import DtwmCore

final class FrameGeometryTests: XCTestCase {
    func testFrameAndClientGeometryIncludeMotifDecorationMetrics() {
        let layout = FrameLayout(clientWidth: 640, clientHeight: 480)

        XCTAssertEqual(layout.frameWidth, 648)
        XCTAssertEqual(layout.frameHeight, 518)
        XCTAssertEqual(layout.clientX, 4)
        XCTAssertEqual(layout.clientY, 34)
    }

    func testWindowControlsOccupyDistinctRightAlignedPositions() {
        let layout = FrameLayout(clientWidth: 400, clientHeight: 300)
        let minimize = layout.controlRect(.minimize)
        let maximize = layout.controlRect(.maximize)
        let close = layout.controlRect(.close)

        XCTAssertLessThan(minimize.x, maximize.x)
        XCTAssertLessThan(maximize.x, close.x)
        XCTAssertEqual(layout.control(at: close.x + 2, y: close.y + 2), .close)
        XCTAssertNil(layout.control(at: 20, y: 10))
    }

    func testTitleBarIsThirtyPixelsWithCenteredSquareButtons() {
        let metrics = MotifWindowPolicy().metrics
        let layout = FrameLayout(clientWidth: 312, clientHeight: 200, metrics: metrics)
        XCTAssertEqual(layout.clientY, 30)
        XCTAssertEqual(layout.controlRect(.close), FrameRect(x: 293, y: 6, width: 21, height: 21))
        XCTAssertEqual(layout.controlRect(.maximize).x, 270)
        XCTAssertEqual(layout.controlRect(.minimize).x, 247)
    }

    func testResizingFromLeftAndTopKeepsOppositeEdgesAnchored() {
        let original = FrameRect(x: 20, y: 30, width: 300, height: 200)
        let resized = FrameGeometry.resized(
            from: original,
            deltaX: 25,
            deltaY: 15,
            edges: ResizeEdges(left: true, right: false, top: true, bottom: false)
        )

        XCTAssertEqual(resized, FrameRect(x: 45, y: 45, width: 275, height: 185))
        XCTAssertEqual(resized.maxX, original.maxX)
        XCTAssertEqual(resized.maxY, original.maxY)
    }

    func testResizeNeverCrossesMinimumClientDimensions() {
        let original = FrameRect(x: 20, y: 30, width: 160, height: 100)
        let resized = FrameGeometry.resized(
            from: original,
            deltaX: 500,
            deltaY: 500,
            edges: ResizeEdges(left: true, right: false, top: true, bottom: false),
            minimumWidth: 100,
            minimumHeight: 70
        )

        XCTAssertEqual(resized.width, 100)
        XCTAssertEqual(resized.height, 70)
        XCTAssertEqual(resized.maxX, original.maxX)
        XCTAssertEqual(resized.maxY, original.maxY)
    }

    func testMotifPolicyAppliesFrameAndResizeBorderResourcesSeparately() {
        let policy = MotifWindowPolicy(frameBorderWidth: 7, resizeBorderWidth: 11)
        XCTAssertEqual(policy.metrics.border, 7)
        XCTAssertEqual(policy.metrics.resizeBorder, 11)
        XCTAssertEqual(FrameLayout(clientWidth: 100, clientHeight: 80, metrics: policy.metrics).frameWidth, 114)
    }
}

final class WorkspaceStateTests: XCTestCase {
    func testWorkspaceSelectionIsBoundedAndUsesZeroBasedIndices() {
        var state = WorkspaceState(count: 3, current: 1)

        XCTAssertEqual(state.current, 1)
        XCTAssertTrue(state.select(2))
        XCTAssertEqual(state.current, 2)
        XCTAssertFalse(state.select(3))
        XCTAssertEqual(state.current, 2)
        XCTAssertEqual(state.name(for: 0), "Workspace 1")
        XCTAssertNil(state.name(for: 3))
    }

    func testWorkspaceCountCannotBeEmpty() {
        XCTAssertEqual(WorkspaceState(count: 0).count, 1)
        XCTAssertEqual(WorkspaceState(count: 100).count, WorkspaceState.maximumCount)
    }

    func testResourceWorkspaceNamesAndCountPreserveConfiguredValues() {
        let state = WorkspaceState(count: 4, current: 0, names: ["Main", "Mail"])
        XCTAssertEqual(state.names, ["Main", "Mail", "Workspace 3", "Workspace 4"])
        XCTAssertEqual(state.index(named: "mail"), 1)
    }

    func testDeletingCurrentWorkspaceSelectsFollowingWorkspaceAndWraps() {
        var state = WorkspaceState(count: 4, current: 3)

        XCTAssertTrue(state.delete(at: 3))
        XCTAssertEqual(state.names, ["Workspace 1", "Workspace 2", "Workspace 3"])
        XCTAssertEqual(state.current, 0)
    }

    func testDeletingOtherWorkspacePreservesCurrentWorkspaceIdentity() {
        var state = WorkspaceState(count: 4, current: 3)

        XCTAssertTrue(state.delete(at: 1))
        XCTAssertEqual(state.current, 2)
        XCTAssertEqual(state.name(for: state.current), "Workspace 4")
    }

    func testWorkspaceCreationStopsAtLegacyCDELimit() {
        var state = WorkspaceState(count: WorkspaceState.maximumCount)
        XCTAssertNil(state.create(named: "Overflow"))
        XCTAssertEqual(state.count, WorkspaceState.maximumCount)
    }
}

final class WindowLifecycleTests: XCTestCase {
    func testNormalIconicWithdrawRestoreTransitions() {
        var lifecycle = WindowLifecycle(state: .withdrawn)
        XCTAssertTrue(lifecycle.manage(initialState: .normal))
        XCTAssertEqual(lifecycle.state, .normal)
        XCTAssertTrue(lifecycle.minimize())
        XCTAssertEqual(lifecycle.state, .iconic)
        XCTAssertTrue(lifecycle.restore())
        XCTAssertEqual(lifecycle.state, .normal)
        XCTAssertTrue(lifecycle.withdraw())
        XCTAssertEqual(lifecycle.state, .withdrawn)
    }

    func testRestartAdoptionCanBeginIconic() {
        var lifecycle = WindowLifecycle(state: .withdrawn)
        XCTAssertTrue(lifecycle.manage(initialState: .iconic))
        XCTAssertTrue(lifecycle.isManaged)
        XCTAssertTrue(lifecycle.isIconic)
    }

    func testIllegalAndRepeatedTransitionsAreRejected() {
        var lifecycle = WindowLifecycle(state: .withdrawn)
        XCTAssertFalse(lifecycle.minimize())
        XCTAssertFalse(lifecycle.restore())
        XCTAssertTrue(lifecycle.mapRequested())
        XCTAssertFalse(lifecycle.mapRequested())
        XCTAssertTrue(lifecycle.destroy())
        XCTAssertFalse(lifecycle.restore())
        XCTAssertFalse(lifecycle.withdraw())
        XCTAssertFalse(lifecycle.destroy())
    }

    func testDestroyIsTerminalFromIconicState() {
        var lifecycle = WindowLifecycle(state: .iconic)
        XCTAssertTrue(lifecycle.destroy())
        XCTAssertTrue(lifecycle.isTerminal)
        XCTAssertFalse(lifecycle.isManaged)
        XCTAssertFalse(lifecycle.minimize())
    }
}

final class WorkspaceActionParsingTests: XCTestCase {
    func testWorkspaceOccupancyActionsParse() {
        XCTAssertEqual(MwmConfiguration.parseAction(["f.occupy_all"]), .occupyAllWorkspaces)
        XCTAssertEqual(MwmConfiguration.parseAction(["f.remove"]), .removeFromWorkspace)
    }
}
