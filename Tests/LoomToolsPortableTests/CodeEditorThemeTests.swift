import LoomApp
import LoomCompiler
import LoomCore
import LoomNavigation
@testable import LoomTools
@_spi(LoomTools) import LoomUI
import XCTest

final class CodeEditorThemeTests: XCTestCase {
    func testTheCodeAndThePreviewFollowTheThemeOfThePageAroundThem() throws {
        let compilers = (LoomCompilation.compile, LoomCompilation.compileWithModules)
        LoomCompilation.useCompiler { _ in nil }
        defer { (LoomCompilation.compile, LoomCompilation.compileWithModules) = compilers }
        let frame = CGRect(x: 0, y: 0, width: 400, height: 200), editor = LoomCodeEditorView(frame: frame)
        func context(_ theme: LoomTheme) -> LoomUIContext { LoomUIContext(theme: theme, localize: { $0 }) }
        let source = "state count = 0\nText(\"\\(count)\").id(\"title\")"
        let configuration = LoomEditorConfiguration(title: "Preview", source: source, context: context(.dark)), pane = LoomPreviewPane(configuration: configuration)
        defer { pane.release() }
        pane.apply(Result { try EditorCompilation(source, configuration: configuration) })
        try pane.setState("count", literal: "5")
        let page = LoomApplicationPage(id: "editor.theme", document: try LoomCompiler.compile("HStack { for name in [\"code\", \"preview\"] { Media(name).frame(width: 200, height: 200) } }", trust: .app), context: context(.dark),
                                       initialState: [:], frame: frame, media: { slot, _ in LoomHostedControl(slot.image == "code" ? editor : pane) }, trust: .app)
        let view = try XCTUnwrap(page.platformView)
        view.updateNow()
        XCTAssertTrue(editor.page.platformView.theme.isDark)
        for theme in [LoomTheme.light, .dark] {
            page.update(context: context(theme), themeOnly: true)
            view.updateNow()
            XCTAssertEqual([editor.page.platformView.theme.isDark, pane.preview?.theme.isDark], [theme.isDark, theme.isDark])
            XCTAssertEqual(pane.stateSlots.map(\.value), ["5"])
        }
    }
}
