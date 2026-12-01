// SPDX-License-Identifier: GPL-3.0-or-later
// Split-tree layout adapted from NexTile by Erik Le Blansch.
import CoreGraphics
import Foundation

public typealias TileID = UInt32

public enum SplitDirection: String, CaseIterable {
    case automatic, sideBySide, stacked

    fileprivate func axis(in area: CGRect) -> Axis {
        switch self {
        case .automatic: area.width >= area.height ? .horizontal : .vertical
        case .sideBySide: .horizontal
        case .stacked: .vertical
        }
    }
}

private enum Axis: CaseIterable {
    case horizontal, vertical

    func length(_ size: CGSize) -> CGFloat { self == .horizontal ? size.width : size.height }
    func start(_ rect: CGRect) -> CGFloat { self == .horizontal ? rect.minX : rect.minY }
    func end(_ rect: CGRect) -> CGFloat { start(rect) + length(rect.size) }
    func span(_ rect: CGRect, start: CGFloat, length: CGFloat) -> CGRect {
        switch self {
        case .horizontal: CGRect(x: start, y: rect.minY, width: length, height: rect.height)
        case .vertical: CGRect(x: rect.minX, y: start, width: rect.width, height: length)
        }
    }
}

private indirect enum Node {
    case tile(TileID, CGSize)
    case split(Axis, CGFloat, Node, Node)

    var ids: [TileID] {
        switch self {
        case let .tile(id, _): [id]
        case let .split(_, _, first, second): first.ids + second.ids
        }
    }

    func minimum(gap: CGFloat) -> CGSize {
        switch self {
        case let .tile(_, size): return size
        case let .split(axis, _, first, second):
            let a = first.minimum(gap: gap)
            let b = second.minimum(gap: gap)
            switch axis {
            case .horizontal: return CGSize(width: a.width + b.width + gap, height: max(a.height, b.height))
            case .vertical: return CGSize(width: max(a.width, b.width), height: a.height + b.height + gap)
            }
        }
    }

    func divide(_ area: CGRect, axis: Axis, ratio: CGFloat, gap: CGFloat,
                first: Node, second: Node) -> (CGRect, CGRect) {
        let available = axis.length(area.size) - gap
        let preferred = floor(available * ratio + 0.0000001)
        let lower = axis.length(first.minimum(gap: gap))
        let upper = available - axis.length(second.minimum(gap: gap))
        let length = lower <= upper ? min(upper, max(lower, preferred)) : preferred
        let start = axis.start(area)
        return (axis.span(area, start: start, length: length),
                axis.span(area, start: start + length + gap, length: available - length))
    }

    func frames(in area: CGRect, gap: CGFloat) -> [TileID: CGRect] {
        var frames: [TileID: CGRect] = [:]
        collectFrames(in: area, gap: gap, into: &frames)
        return frames
    }

    private func collectFrames(in area: CGRect, gap: CGFloat, into frames: inout [TileID: CGRect]) {
        switch self {
        case let .tile(id, _):
            if frames[id] == nil { frames[id] = area }
        case let .split(axis, ratio, first, second):
            let (a, b) = divide(area, axis: axis, ratio: ratio, gap: gap, first: first, second: second)
            first.collectFrames(in: a, gap: gap, into: &frames)
            second.collectFrames(in: b, gap: gap, into: &frames)
        }
    }

    func replacing(_ id: TileID, with replacement: Node) -> Node {
        switch self {
        case let .tile(key, _): return id == key ? replacement : self
        case let .split(axis, ratio, first, second):
            return .split(axis, ratio, first.replacing(id, with: replacement), second.replacing(id, with: replacement))
        }
    }

    func removing(_ id: TileID) -> Node? {
        switch self {
        case let .tile(key, _): return id == key ? nil : self
        case let .split(axis, ratio, first, second):
            let a = first.removing(id)
            let b = second.removing(id)
            guard let a, let b else { return a ?? b }
            return .split(axis, ratio, a, b)
        }
    }

    func resizing(_ change: EdgeChange, in area: CGRect, gap: CGFloat) -> Node? {
        guard case let .split(axis, ratio, first, second) = self else { return nil }
        let (a, b) = divide(area, axis: axis, ratio: ratio, gap: gap, first: first, second: second)
        let isFirst = first.ids.contains(change.id)
        if isFirst, let resized = first.resizing(change, in: a, gap: gap) {
            return .split(axis, ratio, resized, second)
        }
        if !isFirst, let resized = second.resizing(change, in: b, gap: gap) {
            return .split(axis, ratio, first, resized)
        }
        guard axis == change.axis, isFirst == change.trailing else { return nil }
        let edge = isFirst ? axis.end(a) : axis.start(b)
        guard abs(edge - change.old) <= 2 else { return nil }
        let available = axis.length(area.size) - gap
        let lower = axis.length(first.minimum(gap: gap))
        let upper = available - axis.length(second.minimum(gap: gap))
        guard lower <= upper else { return nil }
        let length = min(upper, max(lower, (axis.length(a.size) + change.delta).rounded()))
        return .split(axis, length / available, first, second)
    }

    func tile(_ id: TileID) -> Node? {
        switch self {
        case let .tile(key, _): return id == key ? self : nil
        case let .split(_, _, first, second): return first.tile(id) ?? second.tile(id)
        }
    }
}

private struct EdgeChange {
    let id: TileID
    let axis: Axis
    let trailing: Bool
    let old: CGFloat
    let delta: CGFloat
}

public struct Layout {
    private var root: Node?
    public init() {}
    public var ids: [TileID] { root?.ids ?? [] }

    public static func inset(_ area: CGRect, gap: CGFloat) -> CGRect {
        let limit = max(0, floor((min(area.width, area.height) - 1) / 2))
        let margin = min(gap, limit)
        return area.insetBy(dx: margin, dy: margin)
    }

    public func frames(in area: CGRect, gap: CGFloat) -> [TileID: CGRect] {
        guard area.width > 0, area.height > 0 else { return [:] }
        return root?.frames(in: area, gap: gap) ?? [:]
    }

    public func canFit(in area: CGRect, gap: CGFloat) -> Bool {
        guard let root else { return true }
        return fits(root, in: area, gap: gap)
    }

    public mutating func insert(_ id: TileID, in area: CGRect, gap: CGFloat, direction: SplitDirection,
                                minimumSize: CGSize = CGSize(width: 120, height: 80)) -> Bool {
        let tile = Node.tile(id, minimumSize)
        guard let root else {
            guard fits(tile, in: area, gap: gap) else { return false }
            self.root = tile
            return true
        }
        guard !ids.contains(id) else { return false }
        let tiles = frames(in: area, gap: gap)
        let sorted = ids.sorted { weight(tiles[$0]) > weight(tiles[$1]) }
        for target in sorted {
            guard let frame = tiles[target], let targetTile = root.tile(target) else { continue }
            let preferred = direction.axis(in: frame)
            let axes = direction == .automatic
                ? [preferred, preferred == .horizontal ? .vertical : .horizontal]
                : [preferred]
            for axis in axes {
                let replacement = Node.split(axis, 0.5, targetTile, tile)
                let candidate = root.replacing(target, with: replacement)
                guard fits(candidate, in: area, gap: gap) else { continue }
                self.root = candidate
                return true
            }
        }
        return false
    }

    public mutating func setMinimumSize(_ size: CGSize, for id: TileID) {
        root = root?.replacing(id, with: .tile(id, size))
    }

    public static func packing(_ ids: [TileID], minimumSizes: [TileID: CGSize],
                               in area: CGRect, gap: CGFloat) -> Layout? {
        guard !ids.isEmpty else { return nil }
        let tiles = ids.map { Node.tile($0, minimumSizes[$0] ?? CGSize(width: 120, height: 80)) }
        var best: (layout: Layout, smallestTile: CGFloat)?
        for axis in Axis.allCases {
            let cross: Axis = axis == .horizontal ? .vertical : .horizontal
            for count in 1...tiles.count {
                var groups: [Node] = []
                var start = 0
                for index in 0..<count {
                    let size = tiles.count / count + (index < tiles.count % count ? 1 : 0)
                    groups.append(join(tiles[start..<(start + size)], along: cross))
                    start += size
                }
                var candidate = Layout()
                candidate.root = join(groups[...], along: axis)
                guard candidate.canFit(in: area, gap: gap),
                      let smallest = candidate.frames(in: area, gap: gap).values.map({ $0.width * $0.height }).min()
                else { continue }
                if smallest > (best?.smallestTile ?? 0) { best = (candidate, smallest) }
            }
        }
        return best?.layout
    }

    private static func join(_ nodes: ArraySlice<Node>, along axis: Axis) -> Node {
        guard nodes.count > 1 else { return nodes[nodes.startIndex] }
        let count = nodes.count / 2
        let middle = nodes.index(nodes.startIndex, offsetBy: count)
        return .split(axis, CGFloat(count) / CGFloat(nodes.count),
                      join(nodes[..<middle], along: axis), join(nodes[middle...], along: axis))
    }

    public mutating func remove(_ id: TileID) { root = root?.removing(id) }

    public mutating func move(_ id: TileID, near point: CGPoint, in area: CGRect, gap: CGFloat) -> Bool {
        let sourceFrames = frames(in: area, gap: gap)
        guard let root, sourceFrames[id] != nil,
              let target = ids.first(where: { $0 != id && sourceFrames[$0]?.contains(point) == true }),
              let frame = sourceFrames[target], let sourceTile = root.tile(id), let targetTile = root.tile(target),
              let reduced = root.removing(id) else { return false }
        let axis = SplitDirection.automatic.axis(in: frame)
        let before = axis.length(frame.size) / 2 > (axis == .horizontal ? point.x - frame.minX : point.y - frame.minY)
        let replacement = Node.split(axis, 0.5, before ? sourceTile : targetTile, before ? targetTile : sourceTile)
        let candidate = reduced.replacing(target, with: replacement)
        guard fits(candidate, in: area, gap: gap) else { return false }
        self.root = candidate
        return true
    }

    public mutating func resize(_ id: TileID, to actual: CGRect, in area: CGRect, gap: CGFloat) -> Bool {
        guard var root, let expected = frames(in: area, gap: gap)[id] else { return false }
        var changed = false
        for axis in Axis.allCases where abs(axis.length(actual.size) - axis.length(expected.size)) > 2 {
            let leading = axis.start(actual) - axis.start(expected)
            let trailing = axis.end(actual) - axis.end(expected)
            let movesTrailing = abs(trailing) > abs(leading)
            let change = EdgeChange(id: id, axis: axis, trailing: movesTrailing,
                                    old: movesTrailing ? axis.end(expected) : axis.start(expected),
                                    delta: movesTrailing ? trailing : leading)
            if let candidate = root.resizing(change, in: area, gap: gap), fits(candidate, in: area, gap: gap) {
                root = candidate
                changed = true
            }
        }
        self.root = root
        return changed
    }

    public mutating func fitGrid(_ id: TileID, size: CGSize, in area: CGRect, gap: CGFloat,
                                 preservingSizesOf gridIDs: Set<TileID>) -> Bool {
        guard var root else { return false }
        var frames = root.frames(in: area, gap: gap)
        var changed = false
        for axis in Axis.allCases {
            guard let frame = frames[id] else { break }
            let length = axis.length(size)
            let slack = axis.length(frame.size) - length
            guard slack >= 1 else { continue }
            for trailing in [true, false] {
                let edge = trailing ? axis.end(frame) : axis.start(frame)
                let change = EdgeChange(id: id, axis: axis, trailing: trailing, old: edge,
                                        delta: trailing ? -slack : slack)
                guard let candidate = root.resizing(change, in: area, gap: gap) else { continue }
                let adjusted = candidate.frames(in: area, gap: gap)
                guard let target = adjusted[id], abs(axis.length(target.size) - length) < 0.5,
                      gridIDs.allSatisfy({ $0 == id || adjusted[$0]?.size == frames[$0]?.size }) else { continue }
                root = candidate
                frames = adjusted
                changed = true
                break
            }
        }
        self.root = root
        return changed
    }

    private func fits(_ node: Node, in area: CGRect, gap: CGFloat) -> Bool {
        let minimum = node.minimum(gap: gap)
        return area.width >= minimum.width && area.height >= minimum.height
    }

    private func weight(_ frame: CGRect?) -> CGFloat {
        guard let frame else { return 0 }
        return frame.width * frame.height
    }
}
