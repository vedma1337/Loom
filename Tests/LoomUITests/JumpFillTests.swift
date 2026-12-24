import AppKit
import LoomCompiler
@testable import LoomCore
@testable import LoomUI
import XCTest

final class JumpFillTests: XCTestCase {
    private func list(rows: Int, tall: String, small: String) throws -> LoomView {
        let source = """
        ScrollView {
            List(spacing: 8) {
                for i in range(\(rows)) key i {
                    VStack(spacing: 4, alignment: .leading) {
                        Text("Row \\(i)").font(size: 13)
                        if \(tall) { for j in range(8) { Text("Line \\(j)").font(size: 40) } }
                    }.padding(\(small)).fillWidth()
                }
            }
        }
        """
        let view = LoomView(document: try LoomCompiler.compile(source, trust: .app), frame: NSRect(x: 0, y: 0, width: 300, height: 900), trust: .app)
        view.updateNow()
        return view
    }

    private func gaps(_ view: LoomView, jumps: Int, step: Int) throws -> (gaps: [Int], rows: [Int]) {
        let scroll = try XCTUnwrap(view.firstScroll()), list = try XCTUnwrap(view.runtime.lazyForEaches.first)
        var gaps: [Int] = [], rows: [Int] = []
        for jump in 0..<jumps {
            let before = Set((list.lazyRows ?? []).indices.filter { list.isLazyRowRealized($0) })
            view.scroll(scroll, toOffset: scroll.maxScrollOffset * CGFloat(jump * step % 1000) / 1000, animated: false)
            let made = (list.lazyRows ?? []).compactMap { $0 }
            let top = scroll.scrollOffset.y, bottom = min(top + 900, scroll.contentSize.height)
            let frames = made.compactMap { $0.layoutChildren.first?.frame }.filter { $0.maxY > top && $0.minY < bottom }.sorted { $0.minY < $1.minY }
            var covered = top
            for frame in frames where frame.minY <= covered + 9 { covered = max(covered, frame.maxY) }
            if bottom - covered > 10 { gaps.append(Int(bottom - covered)) }
            rows.append((list.lazyRows ?? []).indices.filter { list.isLazyRowRealized($0) && !before.contains($0) }.count)
        }
        return (gaps, rows)
    }

    private func check(tall: String, jumps: Int = 200, most: Int, file: StaticString = #filePath, line: UInt = #line) throws {
        let result = try gaps(list(rows: 1000, tall: tall, small: "8"), jumps: jumps, step: 7919)
        XCTAssertEqual(result.gaps, [], file: file, line: line)
        XCTAssertLessThanOrEqual(result.rows.max() ?? 0, most, file: file, line: line)
    }

    func testAJumpFillsTheViewWhenTheRowsAreLowerThanExpected() throws { try check(tall: "i < 14", most: 50) }

    func testAJumpFillsTheViewAmongMixedRows() throws { try check(tall: "i % 9 == 0", most: 50) }

    func testAJumpAmongEqualRowsMakesNoMoreRowsThanBefore() throws { try check(tall: "false", jumps: 60, most: 35) }
}
