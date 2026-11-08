import ColorTools
import PenknifeUI
import SwiftUI

/// The photo to pick from. A tap picks at once; touching and holding for a
/// moment, then dragging, moves the point with a magnifying loupe. A quick
/// swipe that starts on the photo scrolls the form, so a large photo never
/// traps scrolling. VoiceOver users move the point with the adjustable
/// action (left and right) and the Move Up and Move Down actions.
struct PixelSamplerView: View {
    let sampler: PixelSampler
    let samplePoint: CGPoint?
    let colorName: String
    let onPick: (CGPoint) -> Void
    let onNudge: (_ dx: Double, _ dy: Double) -> Void

    /// Whether a press-and-drag is moving the point; ends with the touch.
    @GestureState private var isDragging = false

    /// How far one VoiceOver step moves the point.
    private static let step = 0.01
    /// The loupe's diameter in points and how many pixels it shows across.
    private static let loupeSize: CGFloat = 112
    private static let loupePixels = 11
    /// How long a touch is held before dragging moves the point.
    private static let pressDuration = 0.25

    var body: some View {
        let aspect = CGFloat(sampler.width) / CGFloat(sampler.height)
        Image(decorative: sampler.image, scale: 1)
            .resizable()
            .interpolation(.medium)
            .aspectRatio(aspect, contentMode: .fit)
            .overlay {
                GeometryReader { proxy in
                    ZStack {
                        if let samplePoint {
                            marker
                                .position(x: samplePoint.x * proxy.size.width, y: samplePoint.y * proxy.size.height)
                            if isDragging {
                                loupe(at: samplePoint)
                                    .position(
                                        x: samplePoint.x * proxy.size.width,
                                        // Above the finger, or below it near the top.
                                        y: samplePoint.y * proxy.size.height > Self.loupeSize + 24
                                            ? samplePoint.y * proxy.size.height - Self.loupeSize / 2 - 32
                                            : samplePoint.y * proxy.size.height + Self.loupeSize / 2 + 32
                                    )
                            }
                        }
                    }
                    .frame(width: proxy.size.width, height: proxy.size.height)
                    .contentShape(Rectangle())
                    .onTapGesture(coordinateSpace: .local) { location in
                        onPick(Self.point(location, in: proxy.size))
                    }
                    .gesture(
                        LongPressGesture(minimumDuration: Self.pressDuration)
                            .sequenced(before: DragGesture(minimumDistance: 0))
                            .updating($isDragging) { value, state, _ in
                                if case .second(true, _) = value { state = true }
                            }
                            .onChanged { value in
                                if case .second(true, let drag?) = value {
                                    onPick(Self.point(drag.location, in: proxy.size))
                                }
                            }
                    )
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            // The photo and its loupe stay on one side of a fold.
            .keepsClearOfReservedRegions()
            .accessibilityElement()
            .accessibilityLabel(LocalizedStringResource("Photo", bundle: .module))
            .accessibilityValue(colorName)
            .accessibilityHint(LocalizedStringResource("Swipe up or down to move the picked point left or right.", bundle: .module))
            .accessibilityAdjustableAction { direction in
                switch direction {
                case .increment: onNudge(Self.step, 0)
                case .decrement: onNudge(-Self.step, 0)
                @unknown default: break
                }
            }
            .accessibilityAction(named: "Move Up") { onNudge(0, -Self.step) }
            .accessibilityAction(named: "Move Down") { onNudge(0, Self.step) }
    }

    /// `location` as a fraction of `size`, the form ``onPick`` takes.
    private static func point(_ location: CGPoint, in size: CGSize) -> CGPoint {
        CGPoint(x: location.x / size.width, y: location.y / size.height)
    }

    /// A ring that shows on light and dark photos.
    private var marker: some View {
        Circle()
            .strokeBorder(.white, lineWidth: 2)
            .background(Circle().strokeBorder(.black.opacity(0.6), lineWidth: 4))
            .frame(width: 22, height: 22)
            .allowsHitTesting(false)
    }

    /// The pixels around the point, enlarged without smoothing, with the
    /// picked pixel outlined.
    private func loupe(at point: CGPoint) -> some View {
        let (x, y) = sampler.pixelCoordinate(atFraction: point)
        let half = Self.loupePixels / 2
        let rect = CGRect(x: x - half, y: y - half, width: Self.loupePixels, height: Self.loupePixels)
        let crop = sampler.image.cropping(to: rect)
        let pixelSize = Self.loupeSize / CGFloat(Self.loupePixels)
        return ZStack {
            if let crop {
                Image(decorative: crop, scale: 1)
                    .resizable()
                    .interpolation(.none)
                    .frame(width: Self.loupeSize, height: Self.loupeSize)
            }
            Rectangle()
                .strokeBorder(.white, lineWidth: 1.5)
                .frame(width: pixelSize, height: pixelSize)
        }
        .frame(width: Self.loupeSize, height: Self.loupeSize)
        .clipShape(Circle())
        .overlay(Circle().strokeBorder(.white, lineWidth: 3))
        .shadow(radius: 4)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}
