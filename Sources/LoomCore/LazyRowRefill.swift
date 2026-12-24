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
        guard next > made, offsets[next] > offsets[made] else { return }
        let height = (offsets[next] - offsets[made]) / CGFloat(next - made)
        func step(_ row: Int, guess: CGFloat) -> CGFloat {
            let step = offsets[row + 1] - offsets[row]
            return abs(step - guess) < 0.01 ? min(step, height) : step
        }
        if next + 1 < offsets.count, offsets[next] <= limit {
            let guess = offsets[next + 1] - offsets[next]
            var last = next, room = limit - offsets[next]
            while last + 1 < offsets.count {
                room -= step(last, guess: guess)
                guard room >= 0 else { break }
                last += 1
            }
            self.limit = max(limit, offsets[last])
        }
        guard made > first else { return }
        let guess = offsets[made] - offsets[made - 1]
        var start = made, room = offsets[made] - lower
        while start > 0, room > 0 {
            start -= 1
            room -= step(start, guess: guess)
        }
        self.first = min(first, start)
    }
}
