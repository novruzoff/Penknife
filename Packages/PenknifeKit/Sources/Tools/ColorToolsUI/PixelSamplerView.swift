import ColorTools
import PenknifeUI
import SwiftUI
import UIKit

/// The photo to pick from. A tap picks at once. Touching and holding for a
/// moment, then dragging, moves the point with a magnifying loupe; once
/// the hold is recognized the form doesn't scroll. A quick swipe that
/// starts on the photo scrolls the form, so a large photo never traps
/// scrolling. VoiceOver users move the point with the adjustable action
/// (left and right) and the Move Up and Move Down actions.
///
/// The press-and-drag is a UIKit long-press recognizer
/// (``PressAndDragRecognizer``): once it begins, UIKit keeps the form's
/// scroll view from starting its own pan. A SwiftUI long press followed by
/// a drag was cancelled by that pan as soon as the finger moved, so the
/// point never followed it.
struct PixelSamplerView: View {
    let sampler: PixelSampler
    let samplePoint: CGPoint?
    let colorName: String
    /// Whether a press-and-drag is moving the point; shows the loupe.
    let isDragging: Bool
    /// A tap at a point, as fractions of the photo's size.
    let onPick: (CGPoint) -> Void
    /// The finger's point during a press-and-drag.
    let onDrag: (CGPoint) -> Void
    /// The press-and-drag ended or was cancelled.
    let onDragEnd: () -> Void
    let onNudge: (_ dx: Double, _ dy: Double) -> Void

    /// How far one VoiceOver step moves the point.
    private static let step = 0.01
    /// The loupe's diameter in points and how many pixels it shows across.
    private static let loupeSize: CGFloat = 112
    private static let loupePixels = 11

    var body: some View {
        let aspect = CGFloat(sampler.width) / CGFloat(sampler.height)
        Image(decorative: sampler.displayImage, scale: 1)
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
                    .gesture(
                        SpatialTapGesture(coordinateSpace: .local).onEnded { value in
                            onPick(Self.point(value.location, in: proxy.size))
                        }
                    )
                    .gesture(
                        PressAndDragRecognizer(
                            onChange: { onDrag(Self.point($0, in: proxy.size)) },
                            onEnd: onDragEnd
                        )
                    )
                }
            }
            .clipShape(.rect(cornerRadius: 8))
            // The photo and its loupe stay on one side of a fold.
            .keepsClearOfReservedRegions()
            .accessibilityElement()
            .accessibilityIdentifier("colorPicker.photo")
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
    /// picked pixel outlined. Taken from the full bitmap, not the display
    /// copy, so each square is one sampled pixel.
    private func loupe(at point: CGPoint) -> some View {
        let crop = sampler.loupeImage(around: point, pixels: Self.loupePixels)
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

/// Touch and hold for 0.25 s, moving at most about 10 pt, then drag: a
/// UIKit long-press recognizer, which reports every move once it has
/// begun. Because it recognizes before the form's scroll view starts
/// panning, UIKit keeps that pan from starting for the rest of the touch,
/// so the drag moves the point instead of scrolling. A swipe that moves
/// further before the hold ends fails this recognizer and scrolls.
struct PressAndDragRecognizer: UIGestureRecognizerRepresentable {
    /// How long the finger must stay before dragging moves the point.
    static let pressDuration: TimeInterval = 0.25
    /// How far the finger may move during the hold, in points.
    static let allowableMovement: CGFloat = 10

    let onChange: (CGPoint) -> Void
    let onEnd: () -> Void

    func makeUIGestureRecognizer(context: Context) -> UILongPressGestureRecognizer {
        let recognizer = UILongPressGestureRecognizer()
        recognizer.minimumPressDuration = Self.pressDuration
        recognizer.allowableMovement = Self.allowableMovement
        return recognizer
    }

    func handleUIGestureRecognizerAction(_ recognizer: UILongPressGestureRecognizer, context: Context) {
        switch recognizer.state {
        case .began, .changed:
            onChange(context.converter.localLocation)
        case .ended, .cancelled, .failed:
            onEnd()
        default:
            break
        }
    }
}
