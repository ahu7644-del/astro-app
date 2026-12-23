import AppKit
import AstroCore
import SwiftUI

/// Astro's look, close to macOS itself. Glass is for the bar and its controls. What there is to read stands on a plain card.
/// Color means something: violet is only for Astro's own pointer, the user's accent color for the main button, orange for problems.
/// No gradients, no light around things, no outlines.
enum Look {
    static var calm: Bool { NSWorkspace.shared.accessibilityDisplayShouldReduceMotion }
    static var motion: Animation { calm ? .easeOut(duration: 0.15) : .spring(duration: 0.35, bounce: 0.08) }

    /// A bubble's card. Solid, so text is easy to read over anything, and the parts of a dividing bubble show no seams.
    static func card(dark: Bool) -> NSColor { dark ? NSColor(srgbRed: 0.2, green: 0.2, blue: 0.21, alpha: 1) : .white }

    /// What the bar looks like in dark mode. A drop that leaves it begins in this color.
    static let darkBar = NSColor(white: 0.11, alpha: 1)

    /// Astro's pointer. All its times are in seconds, sizes in points.
    enum Pointer {
        static let feel = Glide.Feel(shortest: 0.08, longest: 0.18, reach: 1600, bend: 0.07, mostBend: 54)
        static let calmFeel = Glide.Feel(shortest: 0.08, longest: 0.08, reach: 1, bend: 0, mostBend: 0)
        /// The trail shows where the arrow was in this time, so it is longer the faster the arrow is.
        static let trail = 0.11
        static let trailWidth = 8.0
        /// Width and strength of each layer of the trail, against `trailWidth`.
        static let glow: [(width: Double, strength: Double)] = [(1.6, 0.12), (1.25, 0.25), (0.9, 0.7)]
        /// How far the arrow leans into a fast move, in radians, and the speed for that.
        static let lean = 0.38, leanSpeed = 9000.0
        static let ripple = 0.38, rippleSize = 44.0
        static let squash = 0.24
        static let labelDelay = 0.05
        static let rest = 4.0
        static let size = CGSize(width: 23, height: 28)
        static let violet = NSColor(srgbRed: 0.42, green: 0.36, blue: 1, alpha: 1)
        static let deep = NSColor(srgbRed: 0.33, green: 0.26, blue: 0.90, alpha: 1)
        /// Next to the user's own pointer: how small it is while Astro rests, where it stands from there, and how quickly it follows.
        static let small = 0.45
        static func beside(_ size: Double) -> CGVector { CGVector(dx: 13 + 7 * size, dy: -(12 + 10 * size)) }
        static let follow = 17.0
    }

    static let logo: NSImage = {
        if let u = Bundle.main.url(forResource: "Logo", withExtension: "png"), let i = NSImage(contentsOf: u) { return i }
        return NSImage(systemSymbolName: "circle.lefthalf.filled", accessibilityDescription: nil) ?? NSImage()
    }()
}

extension View {
    /// Liquid Glass on macOS 26 and later, the closest material before that.
    @ViewBuilder func astroGlass<S: InsettableShape>(_ shape: S, interactive: Bool = false) -> some View {
        #if compiler(>=6.2)
        if #available(macOS 26.0, *) {
            glassEffect(interactive ? .regular.interactive() : .regular, in: shape)
        } else { olderGlass(shape) }
        #else
        olderGlass(shape)
        #endif
    }

    private func olderGlass<S: InsettableShape>(_ shape: S) -> some View {
        background(.regularMaterial, in: shape)
    }
}
