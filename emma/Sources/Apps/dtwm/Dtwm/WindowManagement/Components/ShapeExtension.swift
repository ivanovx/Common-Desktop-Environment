import CX11
import CXext

/// SHAPE: frames have rounded top corners, and the frame of a client that is
/// not a rectangle (xeyes, oclock, splash screens) follows the client.
struct ShapeExtension {
    private enum Kind {
        static let bounding: Int32 = 0
    }

    private enum Operation {
        static let set: Int32 = 0
        static let union: Int32 = 1
    }

    private let display: OpaquePointer
    private let firstEvent: Int32

    /// Nil when the server does not have it.
    init?(display: OpaquePointer) {
        var eventBase: Int32 = 0, errorBase: Int32 = 0
        guard XShapeQueryExtension(display, &eventBase, &errorBase) != 0 else { return nil }
        self.display = display
        firstEvent = eventBase
    }

    /// Asks for the changes of the shape of `client`; true when it has one.
    func follow(_ client: Window) -> Bool {
        XShapeSelectInput(display, client, 1 /* ShapeNotifyMask */)
        var isBoundingShaped: Int32 = 0, isClipShaped: Int32 = 0
        var x: Int32 = 0, y: Int32 = 0, clipX: Int32 = 0, clipY: Int32 = 0
        var width: UInt32 = 0, height: UInt32 = 0, clipWidth: UInt32 = 0, clipHeight: UInt32 = 0
        return XShapeQueryExtents(display, client, &isBoundingShaped, &x, &y, &width, &height,
                                  &isClipShaped, &clipX, &clipY, &clipWidth, &clipHeight) != 0 && isBoundingShaped != 0
    }

    func isNotice(_ event: XEvent) -> Bool { event.type == firstEvent }

    /// The window whose outline changed and whether it still has a shape;
    /// nil for a notice about something else.
    func change(in event: inout XEvent) -> (window: Window, isShaped: Bool)? {
        let notice = withUnsafePointer(to: &event) {
            $0.withMemoryRebound(to: XShapeEvent.self, capacity: 1) { $0.pointee }
        }
        return notice.kind == Kind.bounding ? (notice.window, notice.shaped != 0) : nil
    }

    /// Gives the frame rounded top corners. For a shaped client only the
    /// title bar, joined with the client's own shape.
    func apply(to managed: ManagedWindow) {
        let layout = managed.layout
        let rounded = managed.roundedCorners
        let previous = managed.appliedFrameShape
        managed.appliedFrameShape = FrameShape(width: layout.frameWidth, height: layout.frameHeight, rounded: rounded)
        if managed.shaped {
            XShapeCombineShape(display, managed.frame, Kind.bounding, Int32(layout.clientX), Int32(layout.clientY),
                               managed.client, Kind.bounding, Operation.set)
            guard layout.clientY > 0 else { return }
            combine(managed.frame, width: layout.frameWidth, height: layout.clientY, rounded: rounded,
                    operation: Operation.union)
        } else if rounded {
            combine(managed.frame, width: layout.frameWidth, height: layout.frameHeight, rounded: true,
                    operation: Operation.set)
        } else if previous != nil {
            // Back to a plain rectangle; a new frame already is one.
            XShapeCombineMask(display, managed.frame, Kind.bounding, 0, 0, 0, Operation.set)
        }
    }

    private func combine(_ frame: Window, width: Int, height: Int, rounded: Bool, operation: Int32) {
        let insets = rounded ? FrameCorner.insets.filter { $0 * 2 < width }.prefix(height) : []
        var rectangles = insets.enumerated().map { row, inset in
            XRectangle(x: Int16(inset), y: Int16(row), width: UInt16(clamping: width - inset * 2), height: 1)
        }
        if height > insets.count {
            rectangles.append(XRectangle(x: 0, y: Int16(insets.count), width: UInt16(clamping: width),
                                         height: UInt16(clamping: height - insets.count)))
        }
        XShapeCombineRectangles(display, frame, Kind.bounding, 0, 0, &rectangles, Int32(rectangles.count),
                                operation, 3 /* YXBanded */)
    }
}
