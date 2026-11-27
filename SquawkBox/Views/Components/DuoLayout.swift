import SwiftUI

// Helpers for iPhone Duo's reserved regions: the fold (a *division*) and the cameras
// (*occlusions*). System containers handle these automatically; these helpers are
// only used by SquawkBox's custom views (floating map controls and the radio mixer).

/// Splits two panes around an active fold, exactly like Apple's `SplitContent` sample.
/// With no active division (flat display, or iPhone Duo closed / fully open) it falls
/// back to `flat`, which receives the available size.
struct DivisionAwareSplit<First: View, Second: View, Flat: View>: View {
    @ViewBuilder var first: () -> First
    @ViewBuilder var second: () -> Second
    @ViewBuilder var flat: (CGSize) -> Flat

    var body: some View {
        GeometryReader { proxy in
            if let division = proxy.reservedRegions(kind: .division).first {
                let frame = division.frame
                if frame.height > frame.width {
                    // Book-style fold: the division runs vertically, so split side by side.
                    HStack(spacing: 0) {
                        first().frame(width: max(frame.minX, 0))
                        Color.clear.frame(width: frame.width)
                        second().frame(width: max(proxy.size.width - frame.maxX, 0))
                    }
                } else {
                    // Laptop-style fold: the division runs horizontally, so stack the panes.
                    VStack(spacing: 0) {
                        first().frame(height: max(frame.minY, 0))
                        Color.clear.frame(height: frame.height)
                        second().frame(height: max(proxy.size.height - frame.maxY, 0))
                    }
                }
            } else {
                flat(proxy.size)
            }
        }
    }
}

/// Places a small floating control cluster in a corner, keeping it clear of the camera
/// occlusions and the fold, and away from the edge where the system puts the vertical bar.
struct ReservedRegionAvoidingOverlay<Content: View>: View {
    var size: CGSize
    var verticalAlignment: VerticalAlignment = .top
    var margin: CGFloat = 12
    @ViewBuilder var content: () -> Content

    @Environment(\.toolbarVerticalEdge) private var verticalBarEdge

    var body: some View {
        GeometryReader { proxy in
            // Include inactive regions so the controls don't jump when someone starts
            // folding the device or the inner camera turns on.
            let regions = proxy.reservedRegions(kind: .occlusion, options: .includeInactive)
                + proxy.reservedRegions(kind: .division)
            let rect = placement(in: proxy.size, avoiding: regions.map(\.frame))
            content()
                .frame(width: size.width, height: size.height)
                .position(x: rect.midX, y: rect.midY)
                .animation(.smooth, value: rect)
        }
    }

    private func placement(in container: CGSize, avoiding obstacles: [CGRect]) -> CGRect {
        // Prefer the edge opposite the vertical bar (frames are already mirrored for RTL).
        let onTrailing = verticalBarEdge != .trailing
        let x = onTrailing ? container.width - size.width - margin : margin
        let y = verticalAlignment == .bottom ? container.height - size.height - margin : margin
        var rect = CGRect(origin: CGPoint(x: x, y: y), size: size)

        for obstacle in obstacles where obstacle.intersects(rect) {
            if obstacle.height > obstacle.width && obstacle.height > container.height * 0.5 {
                // A vertical fold: move horizontally to the side with more room.
                rect.origin.x = onTrailing ? obstacle.maxX + margin : obstacle.minX - size.width - margin
                if rect.maxX > container.width || rect.minX < 0 {
                    rect.origin.x = onTrailing ? obstacle.minX - size.width - margin : obstacle.maxX + margin
                }
            } else if verticalAlignment == .bottom {
                rect.origin.y = obstacle.minY - size.height - margin
            } else {
                rect.origin.y = obstacle.maxY + margin
            }
        }
        rect.origin.x = min(max(rect.origin.x, 0), max(container.width - size.width, 0))
        rect.origin.y = min(max(rect.origin.y, 0), max(container.height - size.height, 0))
        return rect
    }
}

/// An even number of grid columns so content divides cleanly at the fold.
func evenColumnCount(for width: CGFloat, minimumColumnWidth: CGFloat) -> Int {
    let raw = max(Int(width / minimumColumnWidth), 1)
    if raw == 1 { return 1 }
    return raw % 2 == 0 ? raw : raw - 1
}
