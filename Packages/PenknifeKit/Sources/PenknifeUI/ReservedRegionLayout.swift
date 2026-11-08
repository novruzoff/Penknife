import SwiftUI

/// Layout around reserved regions: the fold of a device whose display
/// folds (a `division`) and areas covered by hardware (an `occlusion`),
/// as `GeometryProxy.reservedRegions(kind:options:layoutDirectionBehavior:)`
/// reports them (SwiftUICore, iOS 27.1). Kept free of the reserved-region
/// types so it can be tested on any OS.
public enum ReservedRegionLayout {
    /// Insets that keep content of `bounds` clear of every region that
    /// crosses it, by moving the content wholly to the larger side of the
    /// region. A tall region (a vertical fold) moves it left or right, a
    /// wide one up or down. Regions outside `bounds` are ignored.
    public static func insets(for bounds: CGRect, avoiding regions: [CGRect]) -> EdgeInsets {
        var insets = EdgeInsets()
        for region in regions {
            let overlap = region.intersection(bounds)
            guard !overlap.isNull, overlap.width > 0, overlap.height > 0 else { continue }
            if region.height >= region.width {
                let left = region.minX - bounds.minX
                let right = bounds.maxX - region.maxX
                if left >= right {
                    insets.trailing = max(insets.trailing, bounds.maxX - region.minX)
                } else {
                    insets.leading = max(insets.leading, region.maxX - bounds.minX)
                }
            } else {
                let above = region.minY - bounds.minY
                let below = bounds.maxY - region.maxY
                if above >= below {
                    insets.bottom = max(insets.bottom, bounds.maxY - region.minY)
                } else {
                    insets.top = max(insets.top, region.maxY - bounds.minY)
                }
            }
        }
        return insets
    }

    /// Insets that keep content of `bounds` clear of every tall region, a
    /// vertical fold, that crosses it: left or right only. Wide regions are
    /// left out on purpose: content in a scrolling container moves up and
    /// down, so insets above or below it would change at every scroll step
    /// and make the content jump.
    public static func foldInsets(for bounds: CGRect, avoiding regions: [CGRect]) -> EdgeInsets {
        insets(for: bounds, avoiding: regions.filter { $0.height >= $0.width })
    }

    /// The number of grid columns of at least `minimumWidth` that fit in
    /// `width`. When a fold divides the area, an odd count above one is
    /// lowered by one, so the columns split evenly on either side.
    public static func columnCount(width: CGFloat, minimumWidth: CGFloat, spacing: CGFloat, divided: Bool) -> Int {
        guard width > 0, minimumWidth > 0 else { return 1 }
        let count = max(1, Int(((width + spacing) / (minimumWidth + spacing)).rounded(.down)))
        return divided && count > 1 && count % 2 == 1 ? count - 1 : count
    }
}

extension View {
    /// Keeps this view clear of the fold of a folding display, as measured
    /// by the nearest container that applies ``measuresFoldForContent()``:
    /// the view moves wholly to one side of a vertical fold. The view never
    /// measures anything itself, so it can sit inside a scrolling form
    /// without its padding changing as the form scrolls. Without such a
    /// container, on iOS 26, and on displays without a fold nothing changes.
    public func keepsClearOfReservedRegions() -> some View {
        modifier(FoldPadding())
    }

    /// Measures the fold (iOS 27.1 and later) on this view and passes it to
    /// the views inside that use ``keepsClearOfReservedRegions()``.
    ///
    /// Apply it to a view that does not move as content scrolls, such as a
    /// `Form` itself: its frame is measured, never the scrolling content.
    /// Only fold (division) regions count; areas covered by hardware, such
    /// as the Dynamic Island, are left to the system's safe areas.
    public func measuresFoldForContent() -> some View {
        modifier(FoldMeasurement())
    }
}

extension EnvironmentValues {
    /// The insets that keep content clear of the fold, set by
    /// ``SwiftUICore/View/measuresFoldForContent()``.
    @Entry var foldInsets = EdgeInsets()
}

private struct FoldPadding: ViewModifier {
    @Environment(\.foldInsets) private var insets

    func body(content: Content) -> some View {
        content.padding(insets)
    }
}

private struct FoldMeasurement: ViewModifier {
    func body(content: Content) -> some View {
        if #available(iOS 27.1, *) {
            content.modifier(FoldMeasurementModern())
        } else {
            content
        }
    }
}

@available(iOS 27.1, *)
private struct FoldMeasurementModern: ViewModifier {
    @State private var insets = EdgeInsets()

    func body(content: Content) -> some View {
        content
            .environment(\.foldInsets, insets)
            .onGeometryChange(for: EdgeInsets.self) { proxy in
                ReservedRegionLayout.foldInsets(for: CGRect(origin: .zero, size: proxy.size), avoiding: activeFolds(in: proxy))
            } action: { newInsets in
                insets = newInsets
            }
    }
}

/// The active fold (division) regions in the proxy's own space, each grown
/// by its suggested margins.
@available(iOS 27.1, *)
func activeFolds(in proxy: GeometryProxy) -> [CGRect] {
    proxy.reservedRegions(kind: .division)
        .filter(\.isActive)
        .map { region in
            let frame = region.frame, margins = region.margins
            return CGRect(
                x: frame.minX - margins.leading,
                y: frame.minY - margins.top,
                width: frame.width + margins.leading + margins.trailing,
                height: frame.height + margins.top + margins.bottom
            )
        }
}

/// Whether an active fold (a division region) crosses the proxy's area.
public func isDividedByFold(_ proxy: GeometryProxy) -> Bool {
    if #available(iOS 27.1, *) {
        let bounds = CGRect(origin: .zero, size: proxy.size)
        return proxy.reservedRegions(kind: .division)
            .contains { $0.isActive && $0.frame.intersects(bounds) }
    }
    return false
}
