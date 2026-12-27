#if DEBUG && os(macOS)
import AppKit
import CLoomMacDisplay
@testable import LoomCompiler
@testable import LoomCore
@testable import LoomUI
import XCTest

final class RustSpareRendererTests: XCTestCase {
    private func state(_ renderer: Renderer) -> [String: String] {
        var result: [String: String] = [:]
        func text(_ value: Any, _ depth: Int) -> String {
            let mirror = Mirror(reflecting: value)
            switch value {
            case let table as NSHashTable<AnyObject>: return "table \(table.allObjects.count)"
            case let table as NSMapTable<AnyObject, AnyObject>: return "map \(table.dictionaryRepresentation().count)"
            case let layer as CALayer: return layer === renderer.root ? "root " + layers(layer) : "layer"
            default: break
            }
            switch mirror.displayStyle {
            case .optional: return mirror.children.first.map { "some " + text($0.value, depth) } ?? "nil"
            case .collection, .dictionary, .set: return "\(mirror.children.count) items"
            case .class where depth > 1: return "\(type(of: value))"
            case .class, .struct, .tuple:
                return mirror.children.isEmpty ? "\(type(of: value))" : mirror.children.map { "\($0.label ?? ""): " + text($0.value, depth + 1) }.joined(separator: ", ")
            default: return String(describing: value)
            }
        }
        for child in Mirror(reflecting: renderer).children { result[child.label ?? ""] = text(child.value, 0) }
        return result
    }

    private func layers(_ layer: CALayer) -> String {
        func number(_ value: CGFloat) -> String { String(Double(value)) }
        func picture(_ contents: Any?) -> String {
            guard let contents else { return "none" }
            guard CFGetTypeID(contents as CFTypeRef) == CGImage.typeID else { return "\(type(of: contents))" }
            let image = contents as! CGImage
            var hash: UInt64 = 14_695_981_039_346_656_037
            for byte in (image.dataProvider?.data as Data?) ?? Data() { hash = (hash ^ UInt64(byte)) &* 1_099_511_628_211 }
            return "\(image.width)x\(image.height) \(hash)"
        }
        func color(_ color: CGColor?) -> String { color.map { "\($0.components ?? []) \($0.colorSpace?.name as String? ?? "")" } ?? "none" }
        func path(_ path: CGPath?) -> String {
            var steps: [String] = []
            path?.applyWithBlock { step in
                let count = [CGPathElementType.moveToPoint: 1, .addLineToPoint: 1, .addQuadCurveToPoint: 2, .addCurveToPoint: 3][step.pointee.type] ?? 0
                steps.append("\(step.pointee.type.rawValue) \((0 ..< count).map { step.pointee.points[$0] })")
            }
            return path == nil ? "none" : steps.joined(separator: " ")
        }
        var parts = ["\(type(of: layer))", "\(layer.bounds)", "\(layer.position)", "\(layer.anchorPoint)", "\(layer.zPosition)", "\(layer.transform)", "\(layer.sublayerTransform)",
                     number(CGFloat(layer.opacity)), "\(layer.isHidden)", "\(layer.masksToBounds)", number(layer.cornerRadius), "\(layer.maskedCorners.rawValue)", layer.cornerCurve.rawValue,
                     number(layer.borderWidth), color(layer.borderColor), color(layer.backgroundColor), color(layer.shadowColor),
                     number(CGFloat(layer.shadowOpacity)), number(layer.shadowRadius), "\(layer.shadowOffset)", path(layer.shadowPath),
                     "\(layer.contentsRect)", "\(layer.contentsCenter)", number(layer.contentsScale), layer.contentsGravity.rawValue, picture(layer.contents),
                     "\(layer.minificationFilterBias)", layer.minificationFilter.rawValue, layer.magnificationFilter.rawValue, "\(layer.edgeAntialiasingMask.rawValue)", "\(layer.isDoubleSided)",
                     "\(layer.shouldRasterize)", number(CGFloat(layer.speed)), "\(layer.timeOffset)", "\(layer.beginTime)", "\(layer.filters?.count ?? 0)", "\(layer.backgroundFilters?.count ?? 0)",
                     "\(layer.compositingFilter.map { "\($0)" } ?? "none")", layer.name ?? "", (layer.animationKeys() ?? []).sorted().joined(separator: ","), "\(layer.actions?.count ?? 0)"]
        if let shape = layer as? CAShapeLayer { parts += [path(shape.path), color(shape.fillColor), color(shape.strokeColor), number(shape.lineWidth), number(shape.strokeStart), number(shape.strokeEnd), shape.fillRule.rawValue] }
        if let mask = layer.mask { parts.append("mask [" + layers(mask) + "]") }
        return parts.joined(separator: " | ") + "(" + (layer.sublayers ?? []).map(layers).joined(separator: "; ") + ")"
    }

    private func assertSame(_ one: String?, _ other: String?, _ what: String, line: UInt = #line) {
        guard one != other else { return }
        let parts = [one, other].map { ($0 ?? "nothing").components(separatedBy: " | ") }
        let first = zip(parts[0], parts[1]).first { $0 != $1 }.map { "\($0) is not \($1)" } ?? "\(parts[0].count) parts are not \(parts[1].count)"
        XCTFail("\(first), \(what)", line: line)
    }

    private final class Pictures: LoomImageSource {
        var isLate = false
        private(set) var waiting: [() -> Void] = []
        private(set) var cancelled = 0

        private func image(_ name: String) -> CGImage? {
            let side = 8 + name.utf8.reduce(0) { ($0 &* 31 &+ Int($1)) & 0xff } % 9
            let context = CGContext(data: nil, width: side, height: side, bitsPerComponent: 8, bytesPerRow: 0, space: CGColorSpace(name: CGColorSpace.sRGB)!, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
            context?.setFillColor(CGColor(srgbRed: CGFloat(side % 5) / 5, green: CGFloat(side % 3) / 3, blue: 0.5, alpha: 1))
            context?.fill(CGRect(x: 0, y: 0, width: side, height: side / 2))
            return context?.makeImage()
        }

        func handles(_ name: String) -> Bool { name.hasPrefix("picture:") }

        func loadImage(_ name: String, size: CGSize, scale: CGFloat, update: @escaping (CGImage?, Bool) -> Void) -> LoomImageRequest? {
            let picture = image(name)
            guard isLate else {
                update(picture, false)
                return nil
            }
            waiting.append { update(picture, true) }
            return LoomImageRequest { [weak self] in self?.cancelled += 1 }
        }

        func arrive() {
            let all = waiting
            waiting = []
            all.forEach { $0() }
        }
    }

    private struct Dice {
        var seed: UInt64
        mutating func roll(_ sides: Int) -> Int {
            seed = seed &* 6_364_136_223_846_793_005 &+ 1_442_695_040_888_963_407
            return Int(seed >> 33) % sides
        }
        mutating func pick<T>(_ items: [T]) -> T { items[roll(items.count)] }
    }

    private static let icon = ##"<svg viewBox="0 0 24 24"><path d="M4 12l5 5L20 6" fill="none" stroke="currentColor" stroke-width="2"/><circle cx="12" cy="12" r="3" fill="#ff0000"/></svg>"##

    private func source(_ dice: inout Dice) -> String {
        let looks = [".opacity(0.4)", ".rotation(12)", ".scale(0.7)", ".offset(x: 3, y: -2)", ".cornerRadius(6)", ".background(.accent)", ".border(.accent, 2)", ".color(.accent)", ".blur(3)",
                     ".shadow(radius: 4)", ".hidden(true)", ".clip()", ".id(\"same\")", ".transition(.fade)", ".animation(0.3)", ".selectable()"]
        var text: String
        switch dice.roll(5) {
        case 0, 1: text = "Text(\"\(dice.pick(["short", "a longer line of text that is cut", "مرحبا", "😀 smile", "two\\nlines"]))\")" + dice.pick(["", ".font(size: 20)", ".font(size: 13, weight: .bold)", ".lineLimit(1)", ".underline()"])
        case 2: text = "Image(\"picture:\(dice.roll(6))\")"
        case 3: text = "Svg(\"\"\"\(Self.icon)\"\"\")"
        default: text = "Text(\"**bold** and [link](https://example.com)\").markdown()"
        }
        for _ in 0 ..< dice.roll(4) { text += dice.pick(looks) }
        return text
    }

    private func element(_ source: String) throws -> LoomRuntime { LoomRuntime(document: try LoomCompiler.compile(source)) }

    private func render(_ runtime: LoomRuntime, with renderer: Renderer, _ system: TextSystem, _ pictures: Pictures, size: CGSize) {
        renderer.scale = 2
        renderer.textSystem = system
        renderer.images = pictures
        renderer.trust = .app
        runtime.root.place(size)
        if runtime.root.kind == .text { _ = system.measureText(runtime.root, maxWidth: size.width) }
        renderer.render(runtime.root, removed: [], animation: 0, rootFrame: CGRect(origin: .zero, size: size))
    }

    private func draw(_ runtime: LoomRuntime, with renderer: Renderer, _ system: TextSystem, _ pictures: Pictures, size: CGSize) -> String {
        TextRasterizer.shared.beginSync()
        render(runtime, with: renderer, system, pictures, size: size)
        TextRasterizer.shared.endSync()
        return layers(renderer.root)
    }

    private static let counted: Set<String> = ["detaches", "renders", "placements", "createdLayers", "counters", "walkedRows", "textRepaints"]
    private static let given: Set<String> = ["scale", "textSystem", "images", "trust", "activeCreateMargin"]

    func testAUsedRendererIsLikeANewOne() throws {
        var dice = Dice(seed: 11)
        let system = TextSystem(theme: .light), pictures = Pictures(), fresh = state(Renderer(theme: .light, root: CALayer()))
        XCTAssertGreaterThan(fresh.count, 150)
        for round in 0 ..< 200 {
            let source = source(&dice), renderer = Renderer(theme: .light, root: CALayer()), runtime = try element(source)
            _ = draw(runtime, with: renderer, system, pictures, size: CGSize(width: 40 + dice.roll(100), height: 20 + dice.roll(30)))
            guard renderer.canStartOver(without: runtime.root) else { continue }
            renderer.startOver(without: runtime.root)
            let used = state(renderer)
            for (name, value) in fresh where !Self.counted.contains(name) && !Self.given.contains(name) {
                assertSame(used[name], value, "\(name) in round \(round): \(source)")
            }
            XCTAssertEqual(Set(used.keys).subtracting(fresh.keys), [])
        }
    }

    func testRandomContentIsDrawnAsByANewRenderer() throws {
        var reused = 0
        for seed in 0 ..< 20 {
            var dice = Dice(seed: UInt64(seed)), spare: Renderer?
            let system = TextSystem(theme: .light), pictures = Pictures()
            for round in 0 ..< 20 {
                let source = source(&dice), size = CGSize(width: 40 + dice.roll(100), height: 20 + dice.roll(30))
                _ = draw(try element(source), with: Renderer(theme: .light, root: CALayer()), system, pictures, size: size)
                let expected = draw(try element(source), with: Renderer(theme: .light, root: CALayer()), system, pictures, size: size)
                let runtime = try element(source), renderer = spare ?? Renderer(theme: .light, root: CALayer())
                if spare != nil { reused += 1 }
                assertSame(draw(runtime, with: renderer, system, pictures, size: size), expected, "seed \(seed), round \(round): \(source)")
                spare = nil
                if renderer.canStartOver(without: runtime.root) {
                    renderer.startOver(without: runtime.root)
                    spare = renderer
                }
            }
        }
        XCTAssertGreaterThan(reused, 200)
    }

    func testALatePictureNeverLandsInTheNextRow() throws {
        let system = TextSystem(theme: .light), late = Pictures(), size = CGSize(width: 50, height: 30)
        _ = draw(try element("Text(\"next\")"), with: Renderer(theme: .light, root: CALayer()), system, late, size: size)
        for next in ["Text(\"next\")", "Image(\"picture:2\")", "Image(\"picture:1\")"] {
            late.isLate = true
            let old = try element("Image(\"picture:1\")"), renderer = Renderer(theme: .light, root: CALayer())
            _ = draw(old, with: renderer, system, late, size: size)
            XCTAssertTrue(renderer.canStartOver(without: old.root))
            renderer.startOver(without: old.root)
            let row = try element(next), new = Renderer(theme: .light, root: CALayer()), same = try element(next)
            let waiting = Pictures(), other = Pictures()
            waiting.isLate = true
            other.isLate = true
            _ = draw(row, with: renderer, system, waiting, size: size)
            _ = draw(same, with: new, system, other, size: size)
            late.arrive()
            assertSame(layers(renderer.root), layers(new.root), next)
            waiting.arrive()
            other.arrive()
            assertSame(layers(renderer.root), layers(new.root), next)
            XCTAssertEqual(state(renderer)["shownImages"], state(new)["shownImages"], next)
        }
    }

    func testSparesAreFewAndLeaveWithTheirLook() throws {
        var spares = LoomSpareRenderers()
        let system = TextSystem(theme: .light), pictures = Pictures(), size = CGSize(width: 50, height: 30)
        func used() throws -> (Renderer, LoomRuntime) {
            let runtime = try element("Text(\"row\")"), renderer = Renderer(theme: .light, root: CALayer())
            _ = draw(runtime, with: renderer, system, pictures, size: size)
            return (renderer, runtime)
        }
        XCTAssertNil(spares.take(.text, theme: .light, scale: 2))
        for _ in 0 ..< LoomSpareRenderers.most + 5 {
            let (renderer, runtime) = try used()
            spares.give(renderer, of: runtime.root, .text)
        }
        XCTAssertEqual(spares.count, LoomSpareRenderers.most)
        XCTAssertNil(spares.take(.control, theme: .light, scale: 2))
        XCTAssertNotNil(spares.take(.text, theme: .light, scale: 2))
        XCTAssertNil(spares.take(.text, theme: .light, scale: 1))
        XCTAssertEqual(spares.count, 0)
        let (renderer, runtime) = try used()
        spares.give(renderer, of: runtime.root, .text)
        XCTAssertEqual(spares.count, 0, "a renderer of another scale stays out")
        XCTAssertNil(spares.take(.text, theme: .light, scale: 2))
        CALayer().addSublayer(renderer.root)
        spares.give(renderer, of: runtime.root, .text)
        XCTAssertEqual(spares.count, 0, "a layer that is still shown stays out")
        renderer.root.removeFromSuperlayer()
        spares.give(renderer, of: runtime.root, .media)
        XCTAssertEqual(spares.count, 0)
        spares.give(renderer, of: runtime.root, .text)
        XCTAssertEqual(spares.count, 1)
        XCTAssertNil(spares.take(.text, theme: .dark, scale: 2))
        XCTAssertEqual(spares.count, 0)
    }
}
#endif
