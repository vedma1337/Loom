#if DEBUG
import CLoomMacDisplay
import LoomCore

struct LoomSpareRenderers {
    static let most = 64

    private var renderers: [Renderer] = []
    private var theme = 0
    private var scale: CGFloat = 0

    var count: Int { renderers.count }

    static func fits(_ kind: LoomMacResource?) -> Bool { kind == .text || kind == .picture || kind == .vector }

    mutating func take(_ kind: LoomMacResource, theme: LoomTheme, scale: CGFloat) -> Renderer? {
        if theme.identity != self.theme || scale != self.scale {
            removeAll()
            self.theme = theme.identity
            self.scale = scale
        }
        return Self.fits(kind) ? renderers.popLast() : nil
    }

    mutating func give(_ renderer: Renderer, of element: Element, _ kind: LoomMacResource?) {
        guard Self.fits(kind), renderers.count < Self.most, renderer.theme.identity == theme, renderer.scale == scale,
              renderer.canStartOver(without: element) else { return }
        renderer.startOver(without: element)
        renderers.append(renderer)
    }

    mutating func removeAll() { renderers.removeAll() }
}

extension Renderer {
    func canStartOver(without element: Element) -> Bool {
        guard root.superlayer == nil, playingHosts.isEmpty, element.children.isEmpty else { return false }
        guard let layer = element.renderObject as? LoomLayer else { return element.renderObject == nil }
        return layer.superlayer === root && layer.hosted == nil && layer.surface == nil && !layer.hasKeyframes
    }
}
#endif
