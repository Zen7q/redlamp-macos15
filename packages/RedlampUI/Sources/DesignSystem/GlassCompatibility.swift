import AppKit
import SwiftUI

public extension View {
    @ViewBuilder
    @_spi(Harness) func redlampGlass(in shape: some Shape) -> some View {
        if #available(macOS 26, *) {
            glassEffect(.regular, in: shape)
        } else {
            background(.regularMaterial, in: shape)
        }
    }
}

@MainActor
func glassPlatter(containing content: NSView, cornerRadius: CGFloat) -> NSView {
    if #available(macOS 26, *) {
        let platter = NSGlassEffectView()
        platter.cornerRadius = cornerRadius
        platter.contentView = content
        return platter
    }

    let platter = NSVisualEffectView()
    platter.material = .hudWindow
    platter.blendingMode = .withinWindow
    platter.wantsLayer = true
    platter.layer?.cornerRadius = cornerRadius
    platter.layer?.masksToBounds = true
    content.frame = platter.bounds
    content.autoresizingMask = [.width, .height]
    platter.addSubview(content)
    return platter
}
