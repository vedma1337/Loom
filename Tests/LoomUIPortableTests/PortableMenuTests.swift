#if LOOM_PORTABLE
import Foundation
import LoomCompiler
import LoomCore
@testable import LoomNavigation
@testable import LoomUI
import XCTest

final class HostEvent: LoomInputEvent {
    let eventKind: LoomEventKind
    let eventWindow: LoomHostWindow?
    let eventPhase: LoomEventPhase, eventMomentum: LoomEventPhase = []
    let eventModifiers: LoomModifierFlags
    let rawScrollDelta: (x: Double, y: Double, count: Int) = (0, 0, 0)
    let timestamp = LoomHostClock.now
    let locationInWindow: CGPoint
    let eventNumber = 1, clickCount = 1
    let deltaX: CGFloat = 0, deltaY: CGFloat = 0, scrollingDeltaX: CGFloat = 0, scrollingDeltaY: CGFloat = 0
    let hasPreciseScrollingDeltas = true, isDirectionInvertedFromDevice = true, isARepeat = false
    let magnification: CGFloat, rotation: Float = 0
    let keyCode: UInt16
    let characters: String?
    var charactersIgnoringModifiers: String? { characters }

    init(_ kind: LoomEventKind, in window: LoomViewWindow, at point: CGPoint = .zero, key: UInt16 = 0, characters: String? = nil, modifiers: LoomModifierFlags = [], phase: LoomEventPhase = [], magnification: CGFloat = 0) {
        (eventKind, eventWindow, locationInWindow, keyCode, self.characters, eventModifiers, eventPhase, self.magnification) = (kind, window, point, key, characters, modifiers, phase, magnification)
    }
}

final class PortableMenuTests: XCTestCase {
    private static let source = """
    state items = []
    state selected = -1
    state hovered = -1
    state scrolls = false
    VStack(spacing: 0) { for item, i in items { Rect().frame(width: 160, height: 28).onTap { emit("menuPick", i) }.id("menu.\\(i)") } }.frame(width: 160)
    """
    private let window = LoomViewWindow(size: CGSize(width: 600, height: 400))
    private let owner = LoomHostView(frame: CGRect(x: 20, y: 20, width: 100, height: 40))
    private var picked: [[Int]] = [], closed = 0, held: [LoomMenuPresenter] = []

    override func setUp() {
        super.setUp()
        window.root.addSubview(owner)
    }

    override func tearDown() {
        LoomMenuPresenter.closeAll()
        super.tearDown()
    }

    private func open(_ entries: [LoomMenuEntry], at point: CGPoint = CGPoint(x: 40, y: 50)) throws -> LoomMenuPresenter {
        let document = try LoomCompiler.compile(Self.source)
        let menu = LoomMenuPresenter(entries: entries, style: .init(backdrop: .veil, dark: false, fill: .white)) { items in
            LoomView(document: document, context: LoomUIContext(theme: .light, localize: { $0 }), initialState: ["items": items], trust: .app, rendersInitially: false)
        }
        menu.onPick = { [weak self] in self?.picked.append($0) }
        menu.onClose = { [weak self] in self?.closed += 1 }
        menu.show(event: HostEvent(.secondaryDown, in: window, at: point), from: owner)
        held.append(menu)
        return menu
    }

    private func key(_ code: UInt16) -> Bool { window.send(HostEvent(.keyDown, in: window, key: code)) }
    private func shown(_ menu: LoomMenuPresenter, _ level: Int = 0) -> CGRect { menu.levels[level].surface.panel.convert(menu.levels[level].surface.panel.bounds, to: nil) }
    private var three: [LoomMenuEntry] { ["Reply", "Copy", "Delete"].map { LoomMenuEntry(title: $0) } }

    func testTheMenuOpensUnderThePointerInsideTheWindow() throws {
        let menu = try open(three)
        let rect = shown(menu)
        XCTAssertEqual(rect.size, CGSize(width: max(160, LoomMenuLayout.minWidth), height: 84))
        XCTAssertEqual(rect.minY, 50, accuracy: 0.5)
        XCTAssertEqual(rect.minX, 42, accuracy: 0.5)
        let low = try open(three, at: CGPoint(x: 590, y: 395))
        XCTAssertTrue(window.root.bounds.contains(shown(low)), "\(shown(low))")
    }

    func testArrowsAndReturnPickARow() throws {
        let menu = try open(three)
        XCTAssertTrue(key(125))
        XCTAssertTrue(key(125))
        XCTAssertEqual(menu.levels[0].selected, 1)
        XCTAssertEqual(menu.levels[0].content.runtime.value(of: "selected"), .int(1))
        XCTAssertTrue(key(36))
        XCTAssertEqual(picked, [[1]])
        XCTAssertEqual(closed, 1)
        XCTAssertFalse(key(125), "a closed menu takes no keys")
    }

    func testEscapeAndAClickOutsideClose() throws {
        _ = try open(three)
        XCTAssertTrue(key(53))
        XCTAssertEqual(closed, 1)
        _ = try open(three)
        for kind in [LoomEventKind.primaryDown, .primaryUp] { _ = window.send(HostEvent(kind, in: window, at: CGPoint(x: 500, y: 300))) }
        XCTAssertEqual(closed, 2)
        XCTAssertTrue(picked.isEmpty)
    }

    func testThePointerHighlightsARowAndAClickPicksIt() throws {
        let menu = try open(three)
        let point = CGPoint(x: shown(menu).midX, y: shown(menu).minY + 70)
        _ = window.send(HostEvent(.moved, in: window, at: point))
        XCTAssertEqual(menu.levels[0].hovered, 2)
        XCTAssertFalse(window.send(HostEvent(.primaryDown, in: window, at: point)), "the row's document gets the press")
        XCTAssertFalse(menu.isClosed)
        menu.levels[0].content.click(at: menu.levels[0].content.convert(point, from: nil))
        XCTAssertEqual(picked, [[2]])
    }

    func testASubmenuOpensBesideItsRowAndClosesWithTheMenu() throws {
        let menu = try open([LoomMenuEntry(title: "Mute", submenu: three), LoomMenuEntry(title: "Pin")])
        menu.presentSubmenu(from: menu.levels[0], row: 0)
        XCTAssertEqual(menu.levels.count, 2)
        let parent = shown(menu), child = shown(menu, 1)
        XCTAssertGreaterThan(child.minX, parent.midX)
        XCTAssertEqual(child.minY, parent.minY, accuracy: 30)
        menu.activate(menu.levels[1], row: 2, byMouse: true)
        XCTAssertEqual(picked, [[0, 2]])
        XCTAssertTrue(menu.isClosed)
    }

    func testLosingTheWindowClosesTheMenu() throws {
        _ = try open(three)
        window.isKeyWindow = false
        XCTAssertEqual(closed, 1)
        window.isKeyWindow = true
        _ = try open(three)
        LoomPortableInput.shared.isActive = false
        XCTAssertEqual(closed, 2)
        LoomPortableInput.shared.isActive = true
    }
}

final class PortableDocumentModalTests: XCTestCase {
    private final class Content: LoomDocumentModalContent {
        let view: LoomPlatformView = LoomHostView(frame: CGRect(x: 0, y: 0, width: 300, height: 200))
        let chrome: Document
        var modalFrame = CGRect(x: 0, y: 0, width: 300, height: 200)
        var modalSize = CGSize(width: 300, height: 200)
        var modalTraits = LoomDocumentModal.Traits()
        var modalCornerRadius: CGFloat = 10
        var modalBackgroundColor: LoomColor?
        var events: [String] = []
        weak var modal: LoomDocumentModal?

        init(_ chrome: Document) { self.chrome = chrome }

        func modalChrome(bounds: CGSize) -> LoomDocumentModal.Chrome {
            .init(document: chrome, state: ["requested": LoomDocumentModal.requested(modalSize), "bw": .double(bounds.width), "bh": .double(bounds.height)], context: LoomUIContext(theme: .light, localize: { $0 }))
        }

        func modalAttach(_ modal: LoomDocumentModal?, window: LoomHostWindow) { self.modal = modal; events.append(modal == nil ? "detach" : "attach") }
        func modalLoad() { events.append("load") }
        func modalWhenReady(_ ready: @escaping () -> Void) -> () -> Void { ready(); return {} }
        func modalWillAppear() { events.append("willAppear") }
        func modalDidAppear(_ animated: Bool) { events.append("didAppear") }
        func modalWillDisappear() { events.append("willDisappear") }
        func modalDidDisappear() { events.append("didDisappear") }
        func modalMeasure(_ size: CGSize) {}
        func modalLayout(_ frame: CGRect, duration: Double?, curve: String) { view.frame = frame }
        func modalDidResize(_ size: CGSize, animated: Bool) { modalSize = size }

        func modalPerform(_ action: String, _ arguments: [Value], in modal: LoomDocumentModal) -> LoomDocumentModal.KeyResult? {
            events.append(action)
            guard action == "askEscape" else { return nil }
            modal.dismiss()
            return .invoked
        }

        func modalFirstResponder() -> LoomFocusTarget? { view }
    }

    private static let chrome = """
    state requested = nil
    state bw = 0
    state bh = 0
    state footer = nil
    state moves = nil
    state morphing = false
    state full = false
    state blur = false
    state dimAlpha = 0.3
    state blurShown = true
    func frames(duration, curve, opacity, x, y, scale, scaleX, scaleY) = ["duration": duration, "curve": curve, "opacity": opacity, "x": x, "y": y, "scale": scale, "scaleX": scaleX, "scaleY": scaleY]
    func still() = frames(0.01, "linear", [], [], [], [], [], [])
    func fade(duration, from, to) = frames(duration, "linear", [from, to], [], [], [], [], [])
    func move(n, done, dim, box, chrome, content) = ["n": n, "done": done, "dim": dim, "box": box, "chrome": chrome, "content": content]
    func run() = moves == nil ? 0 : moves.n
    func openMotion(steps, layer, n) = layer != nil
        ? move(n, "box", still(), fade(0.8, 0, 1), fade(0.2, 0, 1), still())
        : move(n, "chrome", still(), count(steps) == 0 ? still() : frames(0.8, "linear", [0, 1], [40, 0], [20, 0], [0.5, 1], [], []), fade(0.2, 0, 1), still())
    func closeMotion(kind, layer, n) = layer != nil
        ? move(n, "box", still(), fade(0.8, 1, 0), fade(0.2, 1, 0), still())
        : move(n, "box", still(), frames(0.8, "linear", [1, 0], [0, 20], [0, 10], [1, 0.75], [], []), fade(0.2, 1, 0), still())
    on present(steps, layer) { moves = openMotion(steps, layer, run() + 1) }
    on dismiss(kind, layer) { moves = closeMotion(kind, layer, run() + 1) }
    ZStack {
        Spacer().fillWidth().fillHeight().onTap { emit("background", x, y) }.id("modal.dim")
        ZStack(alignment: .topLeading) {
            Spacer().frame(width: requested[0], height: requested[1]).id("modal.page")
            Media("modal:content").frame(width: requested[0], height: requested[1]).id("modal.content")
        }.id("modal.container")
        Spacer().frame(width: 0, height: 0)
            .keyframes(opacity: moves == nil ? [] : moves.box.opacity, x: moves == nil ? [] : moves.box.x, y: moves == nil ? [] : moves.box.y, scale: moves == nil ? [] : moves.box.scale, scaleX: moves == nil ? [] : moves.box.scaleX, scaleY: moves == nil ? [] : moves.box.scaleY, duration: moves == nil ? 0.01 : moves.box.duration, curve: moves == nil ? "linear" : moves.box.curve, restart: run())
            .accessibility(role: "none").id("modal.motion.box")
        Spacer().frame(width: 0, height: 0)
            .keyframes(opacity: moves == nil ? [] : moves.chrome.opacity, duration: moves == nil ? 0.01 : moves.chrome.duration, curve: moves == nil ? "linear" : moves.chrome.curve, restart: run())
            .accessibility(role: "none").id("modal.motion.chrome")
        Spacer().frame(width: 0, height: 0)
            .keyframes(opacity: moves == nil ? [] : moves.content.opacity, duration: moves == nil ? 0.01 : moves.content.duration, curve: moves == nil ? "linear" : moves.content.curve, restart: run())
            .accessibility(role: "none").id("modal.motion.content")
    }.frame(width: bw, height: bh)
    """
    private static let boxChrome = """
    state requested = nil
    state bw = 0
    state bh = 0
    state moves = nil
    func frames(duration, opacity, x, y, scale) = ["duration": duration, "curve": "linear", "opacity": opacity, "x": x, "y": y, "scale": scale]
    func move(n, done, box, chrome) = ["n": n, "done": done, "box": box, "chrome": chrome]
    func run() = moves == nil ? 0 : moves.n
    on present(steps, layer) { moves = move(run() + 1, "box", count(steps) == 0 ? frames(0.8, [], [], [], []) : frames(0.8, [], [40, 0], [], [0.5, 1]), frames(0.2, [], [], [], [])) }
    on dismiss(kind, layer) { moves = move(run() + 1, "box", frames(0.8, [1, 0], [0, 20], [0, 10], [1, 0.75]), frames(0.2, [1, 0], [], [], [])) }
    ZStack {
        ZStack(alignment: .topLeading) {
            Spacer().frame(width: requested[0], height: requested[1]).id("modal.page")
            Media("modal:content").frame(width: requested[0], height: requested[1]).id("modal.content")
        }.id("modal.container")
        Spacer().frame(width: 0, height: 0)
            .keyframes(opacity: moves == nil ? [] : moves.box.opacity, x: moves == nil ? [] : moves.box.x, y: moves == nil ? [] : moves.box.y, scale: moves == nil ? [] : moves.box.scale, duration: moves == nil ? 0.01 : moves.box.duration, curve: moves == nil ? "linear" : moves.box.curve, restart: run())
            .accessibility(role: "none").id("modal.motion.box")
        Spacer().frame(width: 0, height: 0)
            .keyframes(opacity: moves == nil ? [] : moves.chrome.opacity, duration: moves == nil ? 0.01 : moves.chrome.duration, curve: moves == nil ? "linear" : moves.chrome.curve, restart: run())
            .accessibility(role: "none").id("modal.motion.chrome")
    }.frame(width: bw, height: bh)
    """
    private static var clock = max(LoomHostClock.now, LoomHostMotion.latest)
    private let window = LoomViewWindow(size: CGSize(width: 800, height: 600))
    private var content: Content!

    override func setUpWithError() throws {
        content = Content(try LoomCompiler.compile(Self.chrome))
        Self.clock = max(Self.clock, LoomHostMotion.latest)
        LoomHostMotion.now = { Self.clock }
    }

    override func tearDown() {
        for modal in LoomDocumentModal.presented { modal.dismiss(.noneDelayed(duration: 0)) }
        wait(5)
        LoomHostMotion.now = { LoomHostClock.now }
        super.tearDown()
    }

    private func wait(_ seconds: Double) {
        Self.clock += seconds
        LoomHostMotion.advance(to: Self.clock)
    }

    private func present(animated: Bool = true) -> LoomDocumentModal {
        let modal = LoomDocumentModal(content: content, window: window, animated: animated)
        modal.show()
        return modal
    }

    func testAModalOpensCentredFadesInAndTakesFocus() {
        let modal = present()
        XCTAssertTrue(LoomDocumentModal.presented.contains { $0 === modal })
        XCTAssertTrue(modal.isPresented(in: window))
        XCTAssertEqual(modal.rootView.containerFrame, CGRect(x: 250, y: 200, width: 300, height: 200))
        XCTAssertEqual(content.view.convert(content.view.bounds, to: nil), CGRect(x: 250, y: 200, width: 300, height: 200))
        XCTAssertTrue(window.focusTarget === content.view)
        XCTAssertLessThan(modal.rootView.shownOpacity, 0.1)
        XCTAssertFalse(content.events.contains("didAppear"))
        wait(1)
        XCTAssertEqual(modal.rootView.shownOpacity, 1)
        XCTAssertTrue(content.events.contains("didAppear"))
    }

    func testTheBoxFollowsTheDocumentKeyframesAtHalfTime() {
        let modal = present()
        let box = modal.rootView.containerHost
        let rest = modal.rootView.containerFrame
        XCTAssertEqual(rest, CGRect(x: 250, y: 200, width: 300, height: 200))
        XCTAssertEqual(box.shownOpacity, 0, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.width, 0.5, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.height, 0.5, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midX - rest.midX, 40, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midY - rest.midY, 20, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.width, 150, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.height, 100, accuracy: 0.0001)
        wait(0.4)
        XCTAssertEqual(box.shownOpacity, 0.5, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.width, 0.75, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.height, 0.75, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midX - rest.midX, 20, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midY - rest.midY, 10, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.width, 225, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.height, 150, accuracy: 0.0001)
    }

    func testOpeningCompletionFiresOnceAtTheEndOfTheDoneCarrier() throws {
        content = Content(try LoomCompiler.compile(Self.boxChrome))
        let modal = present()
        let box = modal.rootView.containerHost
        func appeared() -> Int { content.events.filter { $0 == "didAppear" }.count }
        XCTAssertEqual(appeared(), 0)
        wait(0.4)
        XCTAssertEqual(appeared(), 0)
        XCTAssertEqual(box.shownScale.width, 0.75, accuracy: 0.0001)
        wait(0.39)
        XCTAssertEqual(appeared(), 0)
        wait(0.02)
        XCTAssertEqual(appeared(), 1)
        XCTAssertEqual(box.shownScale.width, 1, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame, modal.rootView.containerFrame)
        wait(1)
        XCTAssertEqual(appeared(), 1)
    }

    func testDismissHoldsTheLastFrameUntilTheViewIsRemoved() {
        let modal = present()
        let box = modal.rootView.containerHost
        let rest = modal.rootView.containerFrame
        wait(1)
        XCTAssertEqual(box.shownFrame, rest)
        modal.dismiss()
        wait(0.4)
        XCTAssertNotNil(modal.rootView.view.superview)
        XCTAssertNotNil(modal.content)
        XCTAssertEqual(box.shownOpacity, 0.5, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.width, 0.875, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midX - rest.midX, 10, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midY - rest.midY, 5, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.width, rest.width * 0.875, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.height, rest.height * 0.875, accuracy: 0.0001)
        wait(0.39)
        XCTAssertNotNil(modal.rootView.view.superview)
        XCTAssertGreaterThan(box.shownOpacity, 0)
        wait(0.02)
        XCTAssertNil(modal.rootView.view.superview)
        XCTAssertNil(modal.content)
        XCTAssertEqual(content.events.suffix(3), ["willDisappear", "didDisappear", "detach"])
        XCTAssertEqual(box.shownOpacity, 0, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.width, 0.75, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.height, 0.75, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midX - rest.midX, 20, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midY - rest.midY, 10, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.width, rest.width * 0.75, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.height, rest.height * 0.75, accuracy: 0.0001)
    }

    func testDismissDuringOpeningCutsTheOpeningAndCallsBackOnce() {
        let modal = present()
        let box = modal.rootView.containerHost
        let rest = modal.rootView.containerFrame
        wait(0.1)
        XCTAssertGreaterThan(box.shownOpacity, 0)
        XCTAssertLessThan(box.shownOpacity, 1)
        XCTAssertLessThan(box.shownScale.width, 1)
        XCTAssertEqual(content.events.filter { $0 == "didAppear" }.count, 0)
        modal.dismiss()
        XCTAssertTrue(modal.isClosing)
        XCTAssertEqual(box.shownOpacity, 1, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.width, 1, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame, rest)
        XCTAssertEqual(content.events.filter { $0 == "didAppear" }.count, 0)
        wait(0.4)
        XCTAssertEqual(content.events.filter { $0 == "didAppear" }.count, 0)
        XCTAssertEqual(modal.rootView.shownOpacity, 0, accuracy: 0.0001)
        XCTAssertEqual(box.shownOpacity, 0.5, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.width, 0.875, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midX - rest.midX, 10, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midY - rest.midY, 5, accuracy: 0.0001)
        XCTAssertNotNil(modal.rootView.view.superview)
        wait(0.39)
        XCTAssertNotNil(modal.rootView.view.superview)
        XCTAssertEqual(content.events.filter { $0 == "didAppear" }.count, 0)
        wait(0.02)
        XCTAssertNil(modal.rootView.view.superview)
        XCTAssertNil(modal.content)
        XCTAssertEqual(content.events.filter { $0 == "didAppear" }.count, 0)
        XCTAssertEqual(content.events.filter { $0 == "didDisappear" }.count, 1)
        XCTAssertEqual(content.events.filter { $0 == "detach" }.count, 1)
        XCTAssertEqual(box.shownOpacity, 0, accuracy: 0.0001)
        XCTAssertEqual(box.shownScale.width, 0.75, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midX - rest.midX, 20, accuracy: 0.0001)
        XCTAssertEqual(box.shownFrame.midY - rest.midY, 10, accuracy: 0.0001)
    }

    func testReducedMotionLeavesTheBoxStillAsTheDocumentAnswers() {
        let previous = LoomDocumentModal.host.reduceMotion
        defer { LoomDocumentModal.host.reduceMotion = previous }
        LoomDocumentModal.host.reduceMotion = { true }
        let modal = present()
        let box = modal.rootView.containerHost
        let rest = modal.rootView.containerFrame
        XCTAssertTrue(modal.rootView.isAnimatingKeyframes)
        XCTAssertFalse(box.isAnimatingKeyframes)
        XCTAssertEqual(box.shownFrame, rest)
        XCTAssertEqual(box.shownScale, CGSize(width: 1, height: 1))
        XCTAssertEqual(box.shownOpacity, 1)
        XCTAssertEqual(modal.rootView.shownOpacity, 0, accuracy: 0.0001)
        wait(0.1)
        XCTAssertEqual(box.shownFrame, rest)
        XCTAssertEqual(box.shownScale, CGSize(width: 1, height: 1))
        XCTAssertEqual(box.shownOpacity, 1)
        XCTAssertEqual(modal.rootView.shownOpacity, 0.5, accuracy: 0.0001)
        wait(0.11)
        XCTAssertEqual(box.shownFrame, rest)
        XCTAssertEqual(box.shownScale, CGSize(width: 1, height: 1))
        XCTAssertEqual(box.shownOpacity, 1)
        XCTAssertEqual(modal.rootView.shownOpacity, 1)
        XCTAssertFalse(modal.rootView.isAnimatingKeyframes)
        XCTAssertEqual(content.events.filter { $0 == "didAppear" }.count, 1)
    }

    func testEscapeClosesTheTopModalOnly() throws {
        let below = present(animated: false)
        let first = content!
        content = Content(try LoomCompiler.compile(Self.chrome))
        let top = present(animated: false)
        XCTAssertTrue(window.send(HostEvent(.keyDown, in: window, key: 53)))
        XCTAssertTrue(top.isClosing)
        XCTAssertFalse(below.isClosing)
        wait(1)
        XCTAssertNil(content.view.window)
        XCTAssertEqual(content.events.suffix(3), ["willDisappear", "didDisappear", "detach"])
        XCTAssertNotNil(first.view.window)
        XCTAssertEqual(LoomDocumentModal.presented.count, 1)
    }

    func testAModalResizesAndFollowsItsWindow() {
        let modal = present(animated: false)
        modal.resize(to: CGSize(width: 400, height: 300), animated: false)
        XCTAssertEqual(content.view.convert(content.view.bounds, to: nil), CGRect(x: 200, y: 150, width: 400, height: 300))
        window.root.frame.size = CGSize(width: 1000, height: 700)
        XCTAssertEqual(modal.rootView.containerFrame, CGRect(x: 300, y: 200, width: 400, height: 300))
    }

    func testTheContentIsInFrontOfTheBackdropAndTheRestReachesIt() {
        let modal = present(animated: false)
        XCTAssertTrue(window.root.hitTest(CGPoint(x: 400, y: 300)) === content.view)
        XCTAssertTrue(window.root.hitTest(CGPoint(x: 20, y: 20)) === modal.rootView.loomView)
        modal.rootView.loomView.click(at: CGPoint(x: 20, y: 20))
        XCTAssertTrue(content.events.contains { $0.lowercased().contains("background") }, "\(content.events)")
    }
}
#endif
