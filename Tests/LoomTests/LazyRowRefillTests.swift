import LoomCompiler
import LoomCore
import XCTest

final class LazyRowRefillTests: XCTestCase {
    private final class LineMeasurer: TextMeasurer {
        func measureText(_ element: Element, maxWidth: CGFloat) -> CGSize { CGSize(width: 40, height: (element.style.font.size ?? 13)) }
        func imageSize(_ element: Element) -> CGSize { .zero }
    }

    private struct Jumps {
        var layouts = 0
        var rows = 0
        var gaps: [Int] = []
    }

    private func scroll(in element: Element) -> Element? {
        element.kind == .scroll ? element : element.children.lazy.compactMap(scroll).first
    }

    private func jumps(tall: String) throws -> Jumps {
        let session = LoomLayoutSession(document: try LoomCompiler.compile("""
        ScrollView { List(spacing: 8) { for i in range(1000) key i {
            VStack(spacing: 4, alignment: .leading) {
                Text("Row \\(i)").font(size: 13)
                if \(tall) { for j in range(8) { Text("Line \\(j)").font(size: 40) } }
            }.padding(8).fillWidth()
        } } }
        """, trust: .app), measurer: LineMeasurer(), trust: .app, visibleRowsOnly: true)
        let size = CGSize(width: 300, height: 900)
        session.layout(in: size)
        let scroll = try XCTUnwrap(scroll(in: session.runtime.root)), list = try XCTUnwrap(session.runtime.lazyForEaches.first)
        var result = Jumps()
        for jump in 0..<100 {
            let layouts = session.rowGeneration, old = Set((0..<list.rowCount).filter(list.isLazyRowRealized))
            scroll.scrollOffset.y = (scroll.contentSize.height - size.height) * CGFloat(jump * 7919 % 1000) / 1000
            session.layout(in: size)
            result.layouts += session.rowGeneration - layouts
            let shown = (0..<list.rowCount).filter(list.isLazyRowRealized), top = scroll.scrollOffset.y
            result.rows = max(result.rows, shown.filter { !old.contains($0) }.count)
            var covered = top
            for row in shown where list.rowOffsets[row] <= covered + 9 { covered = max(covered, list.rowOffsets[row] + list.rowHeightList[row]) }
            if min(top + size.height, scroll.contentSize.height) - covered > 10 { result.gaps.append(jump) }
        }
        return result
    }

    func testJumpsIntoLowerRowsNeedFewLayouts() throws { try check(tall: "i < 14", layouts: 150) }

    func testJumpsAmongMixedRowsNeedFewLayouts() throws { try check(tall: "i % 9 == 0", layouts: 210) }

    func testJumpsAmongEqualRowsNeedOneLayoutEach() throws { try check(tall: "false", layouts: 100) }

    private func check(tall: String, layouts: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let jumps = try jumps(tall: tall)
        XCTAssertEqual(jumps.gaps, [], file: file, line: line)
        XCTAssertLessThanOrEqual(jumps.layouts, layouts, file: file, line: line)
        XCTAssertLessThanOrEqual(jumps.rows, 50, file: file, line: line)
    }
}
