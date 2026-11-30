// SPDX-License-Identifier: GPL-3.0-or-later
import TileLayout

struct SpaceLayouts {
    private struct Snapshot {
        let members: Set<TileID>
        let layout: Layout
    }

    private var snapshots: [Snapshot] = []

    mutating func remember(_ layout: Layout, members: Set<TileID>) {
        guard !layout.ids.isEmpty else { return }
        snapshots.removeAll { $0.members == members }
        snapshots.append(Snapshot(members: members, layout: layout))
        if snapshots.count > 16 { snapshots.removeFirst() }
    }

    func exact(_ ids: Set<TileID>) -> Layout? {
        snapshots.last { $0.members == ids }?.layout
    }

    func isPartialMatch(_ ids: Set<TileID>) -> Bool {
        !ids.isEmpty && exact(ids) == nil && snapshots.contains { ids.isStrictSubset(of: $0.members) }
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
