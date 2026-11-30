// SPDX-License-Identifier: GPL-3.0-or-later
import CoreGraphics
import TileLayout

struct SpaceLayouts {
    private struct Snapshot {
        let members: Set<TileID>
        let layout: Layout
        let availableSize: CGSize
        let gap: CGFloat
    }

    private var snapshots: [Snapshot] = []

    mutating func remember(_ layout: Layout, members: Set<TileID>, in area: CGRect, gap: CGFloat) {
        guard !layout.ids.isEmpty else { return }
        snapshots.removeAll { $0.members == members }
        snapshots.append(Snapshot(members: members, layout: layout, availableSize: area.size, gap: gap))
        if snapshots.count > 16 { snapshots.removeFirst() }
    }

    func exact(_ ids: Set<TileID>) -> Layout? {
        snapshots.last { $0.members == ids }?.layout
    }

    func isPartialMatch(_ ids: Set<TileID>) -> Bool {
        !ids.isEmpty && exact(ids) == nil && snapshots.contains { ids.isStrictSubset(of: $0.members) }
    }

    func untiledMembers(_ ids: Set<TileID>, in area: CGRect, gap: CGFloat) -> Set<TileID> {
        guard let snapshot = snapshots.last(where: { $0.members == ids }),
              snapshot.gap == gap, snapshot.availableSize.isNear(area.size) else { return [] }
        return ids.subtracting(snapshot.layout.ids)
    }

    func bestMatch(_ ids: Set<TileID>) -> Layout? {
        if let match = exact(ids) { return match }
        var best: Layout?
        var bestOverlap = 0
        for snapshot in snapshots.reversed() {
            let overlap = ids.intersection(snapshot.members).count
            if overlap > bestOverlap {
                bestOverlap = overlap
                best = snapshot.layout
            }
        }
        return best
    }
}
