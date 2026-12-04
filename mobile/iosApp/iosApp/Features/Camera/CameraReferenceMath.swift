import CoreGraphics

/// The numbers behind the original-photo viewer: how the photo fits, how far it may zoom and where it may
/// be dragged. Pure, so a test states them instead of a screenshot hinting at them.
enum CameraReferenceMath {
    static let zoomRange: ClosedRange<CGFloat> = 1...5
    /// Below this a photo counts as unzoomed: a swipe down closes the viewer and the badge stays away.
    static let restingScaleLimit: CGFloat = 1.01
    /// A downward drag past this closes the viewer from the unzoomed state.
    static let dismissDistance: CGFloat = 110

    /// The photo scaled to fit the container whole (letterbox, never cropped).
    static func fittedSize(image: CGSize, in container: CGSize) -> CGSize {
        guard image.width > 0, image.height > 0, container.width > 0, container.height > 0 else { return .zero }
        let scale = min(container.width / image.width, container.height / image.height)
        return CGSize(width: image.width * scale, height: image.height * scale)
    }

    /// The box the skeleton is stretched into: exactly the photo's fitted rectangle. The extracted line art
    /// can come back in a nearby aspect ratio (a 2:3 photo yields a 3:4 skeleton), so fitting it on its own
    /// would shift it against the photo; stretching it over the photo's extent keeps both on one grid.
    static func skeletonFrame(photo: CGSize, in container: CGSize) -> CGSize {
        fittedSize(image: photo, in: container)
    }

    static func clampedScale(_ scale: CGFloat) -> CGFloat {
        min(max(scale, zoomRange.lowerBound), zoomRange.upperBound)
    }

    /// Keeps the zoomed photo covering the screen along every axis it overflows, so no edge is dragged
    /// into the picture; along an axis it does not overflow the photo stays centred.
    static func clampedOffset(_ offset: CGSize, scale: CGFloat, fitted: CGSize, container: CGSize) -> CGSize {
        let scaled = CGSize(width: fitted.width * scale, height: fitted.height * scale)
        let limitX = max(0, (scaled.width - container.width) / 2)
        let limitY = max(0, (scaled.height - container.height) / 2)
        return CGSize(
            width: min(max(offset.width, -limitX), limitX),
            height: min(max(offset.height, -limitY), limitY)
        )
    }

    static func isZoomed(_ scale: CGFloat) -> Bool { scale > restingScaleLimit }

    /// "2.0×" while zoomed, nothing at rest.
    static func badge(for scale: CGFloat) -> String? {
        isZoomed(scale) ? String(format: "%.1f×", Double(scale)) : nil
    }

    static func shouldDismiss(translationY: CGFloat, scale: CGFloat) -> Bool {
        !isZoomed(scale) && translationY > dismissDistance
    }
}
