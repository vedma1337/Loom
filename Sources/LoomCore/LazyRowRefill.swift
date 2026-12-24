import Foundation

package struct LoomRowRefill {
    package private(set) var first: Int
    package private(set) var limit: CGFloat

    package init(_ rows: Element, offsets: [CGFloat], first: Int, lower: CGFloat, limit: CGFloat) {
        self.first = first
        self.limit = limit
        guard limit.isFinite, offsets.indices.contains(first) else { return }
        var made = first
        while made < offsets.count, offsets[made] <= limit, !rows.isLazyRowRealized(made) { made += 1 }
        let next = min(rows.firstUnrealizedLazyRow(from: made, offsets: offsets, limit: limit, forward: true), offsets.count - 1)
        let heights = rows.rowHeightList
        guard next > made, offsets[next] > offsets[made], heights.count == offsets.count else { return }
        let height = (offsets[next] - offsets[made]) / CGFloat(next - made), most = max(32, next - made)
        var room: CGFloat = 0, guesses = 0
        func fits(_ row: Int) -> Bool {
            let step = offsets[row + 1] - offsets[row]
            guard !LayoutEngine.measured(heights[row]) else { room -= step; return room >= 0 }
            guesses += 1
            room -= min(step, height)
            return room >= 0 && guesses <= most
        }
        if offsets[next] <= limit {
            var last = next
            room = limit - offsets[next]
            while last + 1 < offsets.count, fits(last) { last += 1 }
            self.limit = max(limit, offsets[last])
        }
        guard made > first else { return }
        var start = made
        (room, guesses) = (offsets[made] - lower, 0)
        while start > first || start > 0 && room > 0 && guesses < most {
            start -= 1
            _ = fits(start)
        }
        self.first = start
    }
}
