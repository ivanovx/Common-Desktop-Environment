import MotifGraphics

/// Index of a widget in a WidgetTree. A plain integer: holding one costs no
/// reference counting and cannot form a retain cycle.
public struct WidgetID: Hashable, Sendable {
    public let index: UInt32

    public init(_ index: UInt32) { self.index = index }

    /// "No widget" in the parent and sibling links.
    public static let none = WidgetID(.max)
    public var isNone: Bool { index == .max }
}

/// Geometry, state and links of one widget, stored by value.
public struct WidgetNode: Sendable {
    public struct Flags: OptionSet, Sendable {
        public let rawValue: UInt8
        public init(rawValue: UInt8) { self.rawValue = rawValue }
        public static let alive = Flags(rawValue: 1 << 0)
        public static let hidden = Flags(rawValue: 1 << 1)
        public static let disabled = Flags(rawValue: 1 << 2)
    }

    public var frame: PixelRect
    public var flags: Flags
    public internal(set) var parent: WidgetID
    public internal(set) var firstChild: WidgetID
    public internal(set) var lastChild: WidgetID
    public internal(set) var nextSibling: WidgetID
    public internal(set) var previousSibling: WidgetID

    public var isHidden: Bool { flags.contains(.hidden) }
    public var isEnabled: Bool { !flags.contains(.disabled) }
}

/// The widgets of one window in one contiguous array (arena).
///
/// Parent, child and sibling relations are indices into `nodes`, so painting,
/// hit testing and focus traversal walk value types in cache order and touch
/// no reference counts. Behaviour stays in the widget objects; the tree only
/// says where they are and in which order they paint.
///
/// Paint order is depth-first: a parent paints before its children, earlier
/// siblings before later ones. A hidden widget hides its whole subtree; a
/// disabled one disables its subtree for input.
public struct WidgetTree: Sendable {
    public private(set) var nodes: ContiguousArray<WidgetNode> = []
    private var freeSlots: [UInt32] = []
    /// First and last top-level widget (children of the window itself).
    public private(set) var firstRoot = WidgetID.none
    private var lastRoot = WidgetID.none

    public init() {}

    public var count: Int { nodes.count - freeSlots.count }

    public subscript(id: WidgetID) -> WidgetNode {
        get { nodes[Int(id.index)] }
    }

    public func contains(_ id: WidgetID) -> Bool {
        !id.isNone && Int(id.index) < nodes.count && nodes[Int(id.index)].flags.contains(.alive)
    }

    // MARK: building

    /// Appends a widget as the last child of `parent` (or of the window).
    @discardableResult
    public mutating func add(frame: PixelRect, parent: WidgetID = .none) -> WidgetID {
        let parent = contains(parent) ? parent : .none
        var node = WidgetNode(frame: frame, flags: .alive, parent: parent, firstChild: .none, lastChild: .none,
                              nextSibling: .none, previousSibling: .none)
        let id: WidgetID
        if let slot = freeSlots.popLast() {
            id = WidgetID(slot)
        } else {
            id = WidgetID(UInt32(nodes.count))
            nodes.append(node)
        }
        let last = parent.isNone ? lastRoot : nodes[Int(parent.index)].lastChild
        node.previousSibling = last
        nodes[Int(id.index)] = node
        if last.isNone {
            if parent.isNone { firstRoot = id } else { nodes[Int(parent.index)].firstChild = id }
        } else {
            nodes[Int(last.index)].nextSibling = id
        }
        if parent.isNone { lastRoot = id } else { nodes[Int(parent.index)].lastChild = id }
        return id
    }

    /// Removes `id` and its subtree. Returns every removed id, so the owner
    /// can drop what it keeps for them.
    @discardableResult
    public mutating func remove(_ id: WidgetID) -> [WidgetID] {
        guard contains(id) else { return [] }
        var removed: [WidgetID] = []
        forEach(from: id, includeHidden: true) { child, _ in removed.append(child); return true }
        let node = nodes[Int(id.index)]
        if node.previousSibling.isNone {
            if node.parent.isNone { firstRoot = node.nextSibling } else { nodes[Int(node.parent.index)].firstChild = node.nextSibling }
        } else {
            nodes[Int(node.previousSibling.index)].nextSibling = node.nextSibling
        }
        if node.nextSibling.isNone {
            if node.parent.isNone { lastRoot = node.previousSibling } else { nodes[Int(node.parent.index)].lastChild = node.previousSibling }
        } else {
            nodes[Int(node.nextSibling.index)].previousSibling = node.previousSibling
        }
        for child in removed {
            nodes[Int(child.index)].flags = []
            freeSlots.append(child.index)
        }
        return removed
    }

    public mutating func setFrame(_ id: WidgetID, _ frame: PixelRect) {
        guard contains(id) else { return }
        nodes[Int(id.index)].frame = frame
    }

    public mutating func setHidden(_ id: WidgetID, _ hidden: Bool) {
        guard contains(id) else { return }
        if hidden { nodes[Int(id.index)].flags.insert(.hidden) } else { nodes[Int(id.index)].flags.remove(.hidden) }
    }

    public mutating func setEnabled(_ id: WidgetID, _ enabled: Bool) {
        guard contains(id) else { return }
        if enabled { nodes[Int(id.index)].flags.remove(.disabled) } else { nodes[Int(id.index)].flags.insert(.disabled) }
    }

    // MARK: traversal

    /// Depth-first walk in paint order without recursion or a stack: the
    /// links lead down, across and back up. `body` returns false to skip
    /// the subtree of the widget it was given. Hidden subtrees are skipped
    /// unless `includeHidden`.
    public func forEach(from start: WidgetID = .none, includeHidden: Bool = false,
                        _ body: (WidgetID, WidgetNode) -> Bool) {
        let top = start
        var current = start.isNone ? firstRoot : start
        while !current.isNone {
            let node = nodes[Int(current.index)]
            let descend = (includeHidden || !node.isHidden) && body(current, node)
            if descend, !node.firstChild.isNone {
                current = node.firstChild
                continue
            }
            // Next sibling, or the next sibling of the nearest ancestor that has one.
            var climb = current
            current = .none
            while !climb.isNone, climb != top {
                let next = nodes[Int(climb.index)].nextSibling
                if !next.isNone { current = next; break }
                climb = nodes[Int(climb.index)].parent
            }
        }
    }

    /// Visible widgets in paint order, optionally only those meeting `area`.
    public func paintOrder(intersecting area: PixelRect? = nil) -> [WidgetID] {
        var order: [WidgetID] = []
        order.reserveCapacity(count)
        forEach { id, node in
            if area.map({ node.frame.touches($0) }) ?? true { order.append(id) }
            return true
        }
        return order
    }

    /// The topmost visible, enabled widget under the point: the last one in
    /// paint order, so controls inside a box win over the box.
    public func hitTest(x: Int, y: Int) -> WidgetID? {
        var hit: WidgetID?
        forEach { id, node in
            guard node.isEnabled else { return false }
            if node.frame.contains(x: x, y: y) { hit = id }
            return true
        }
        return hit
    }

    /// True when `id` and all its ancestors are shown and enabled.
    public func isInteractive(_ id: WidgetID) -> Bool {
        var current = id
        while !current.isNone {
            guard contains(current) else { return false }
            let node = nodes[Int(current.index)]
            if node.isHidden || !node.isEnabled { return false }
            current = node.parent
        }
        return true
    }
}
