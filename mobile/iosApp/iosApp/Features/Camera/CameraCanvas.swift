import AVFoundation
import Foundation
import Kingfisher
import SwiftUI
import UIKit

/// The part of the sensor picture a frame shows, in normalized sensor space.
///
/// The preview aspect-fills the frame, so a frame with the picture's own aspect shows all of it and a narrower
/// or wider one shows a centred crop. This is the rule that has to agree with `CameraAspectCrop`, which is what
/// the shutter saves: the difference between the two is exactly the build-26 bug where the app's 1× framed a
/// crop while the file kept the full 4:3 picture.
enum CameraFrameProjection {
    /// The picture's own aspect: the stills' 4:3, portrait.
    static let pictureAspect: CGFloat = 3.0 / 4.0

    static func visibleSensorRect(frameAspect: CGFloat) -> CGRect {
        guard frameAspect.isFinite, frameAspect > 0 else { return CGRect(x: 0, y: 0, width: 1, height: 1) }
        if abs(frameAspect - pictureAspect) <= 0.005 {
            return CGRect(x: 0, y: 0, width: 1, height: 1)
        }
        if frameAspect < pictureAspect {
            // Taller than the picture: fill by height, crop the sides.
            let width = frameAspect / pictureAspect
            return CGRect(x: (1 - width) / 2, y: 0, width: width, height: 1)
        }
        // Wider than the picture: fill by width, crop top and bottom.
        let height = pictureAspect / frameAspect
        return CGRect(x: 0, y: (1 - height) / 2, width: 1, height: height)
    }
}

/// Where the photo frame sits on the camera stage.
///
/// The preview is always full screen — edge to edge, behind the top buttons and the bottom controls — and the
/// ratio decides which rect the shutter saves:
///
/// - **3:4 and 1:1** are full width and **vertically centred** in the band between the top control row and the
///   zoom row (owner feedback, build 25: they used to hang from the top, leaving a large dim area below and an
///   undimmed strip above). Everything outside them is dimmed evenly, never blacked out.
/// - **9:16 is full bleed**: the frame *is* the viewfinder, safe areas included, so nothing is dimmed and the
///   bottom controls float on the photo with no band of their own.
///
/// Pure, so every number below is a unit test at any phone size instead of something only a screenshot shows.
struct CameraStageFrame: Equatable {
    /// From the safe-area top to the band a 3:4 / 1:1 frame is centred in: the top control row plus the
    /// hairline under it.
    static let shortRatioTopInset: CGFloat = 45
    /// White corner guides use 90% opacity and a 2pt stroke (camera changes, line 14).
    static let edgeOpacity: Double = 0.9

    let screen: CGSize
    let frame: CGRect
    /// 9:16 covers the whole viewfinder: there is no edge to mark and nothing outside to dim.
    let isFullBleed: Bool

    init(screen: CGSize, frame: CGRect, isFullBleed: Bool = false) {
        self.screen = screen
        self.frame = frame
        self.isFullBleed = isFullBleed
    }

    /// The frame for a ratio on a screen, given the safe-area top the chrome is drawn from and the height of
    /// the control band under the photo (zoom row + rail + home indicator).
    static func make(
        ratio: CameraAspectRatio,
        screen: CGSize,
        safeTop: CGFloat,
        bottomInset: CGFloat = 0
    ) -> CameraStageFrame {
        guard screen.width > 0, screen.height > 0 else {
            return CameraStageFrame(screen: screen, frame: .zero)
        }
        // 9:16 is the viewfinder: edge to edge, under the status bar and over the home indicator.
        if ratio == .nineSixteen {
            return CameraStageFrame(screen: screen, frame: CGRect(origin: .zero, size: screen), isFullBleed: true)
        }
        // Full width always: the ratio decides the height, and the phone decides the width.
        let height = screen.width / ratio.widthOverHeight
        let bandTop = max(0, safeTop) + shortRatioTopInset
        let bandBottom = max(bandTop, screen.height - max(0, bottomInset))
        // Centred in that band, then kept on screen: a short phone moves the frame up instead of shrinking it,
        // so the picture is never narrower than the screen.
        let centred = (bandTop + bandBottom - height) / 2
        let top = min(max(centred, 0), max(0, screen.height - height))
        return CameraStageFrame(
            screen: screen,
            frame: CGRect(x: 0, y: top, width: screen.width, height: height)
        )
    }

    /// The pose reference's area inside the frame (the prototype's `.nb-camera-pose-reference` fractions).
    var guideFrame: CGRect { CameraViewportFrame.guideRect(in: frame) }
}

/// Four rounded 22pt corner guides inset 16pt from the photo edge; deliberately no continuous border.
struct CameraFrameCorners: Shape {
    static let inset: CGFloat = 16
    static let arm: CGFloat = 22
    static let radius: CGFloat = 8

    func path(in rect: CGRect) -> Path {
        var path = Path()
        let left = rect.minX
        let right = rect.maxX
        let top = rect.minY
        let bottom = rect.maxY
        let arm = Self.arm
        let radius = Self.radius

        path.move(to: CGPoint(x: left + arm, y: top))
        path.addLine(to: CGPoint(x: left + radius, y: top))
        path.addQuadCurve(to: CGPoint(x: left, y: top + radius), control: CGPoint(x: left, y: top))
        path.addLine(to: CGPoint(x: left, y: top + arm))

        path.move(to: CGPoint(x: right - arm, y: top))
        path.addLine(to: CGPoint(x: right - radius, y: top))
        path.addQuadCurve(to: CGPoint(x: right, y: top + radius), control: CGPoint(x: right, y: top))
        path.addLine(to: CGPoint(x: right, y: top + arm))

        path.move(to: CGPoint(x: left, y: bottom - arm))
        path.addLine(to: CGPoint(x: left, y: bottom - radius))
        path.addQuadCurve(to: CGPoint(x: left + radius, y: bottom), control: CGPoint(x: left, y: bottom))
        path.addLine(to: CGPoint(x: left + arm, y: bottom))

        path.move(to: CGPoint(x: right, y: bottom - arm))
        path.addLine(to: CGPoint(x: right, y: bottom - radius))
        path.addQuadCurve(to: CGPoint(x: right - radius, y: bottom), control: CGPoint(x: right, y: bottom))
        path.addLine(to: CGPoint(x: right - arm, y: bottom))
        return path
    }
}

/// The window's safe-area insets.
///
/// The camera draws edge to edge, so its own `GeometryReader` reports zero insets — the chrome and the photo
/// frame are positioned from the window's numbers instead of from a hard-coded phone.
@MainActor
enum CameraSafeArea {
    struct Insets: Equatable {
        var top: CGFloat = 0
        var bottom: CGFloat = 0
    }

    static func read(from window: UIWindow? = nil) -> Insets {
        let resolved = window ?? keyWindow
        guard let resolved else { return Insets() }
        return Insets(top: resolved.safeAreaInsets.top, bottom: resolved.safeAreaInsets.bottom)
    }

    private static var keyWindow: UIWindow? {
        let scenes = UIApplication.shared.connectedScenes.compactMap { $0 as? UIWindowScene }
        return scenes.flatMap(\.windows).first(where: \.isKeyWindow) ?? scenes.first?.windows.first
    }
}

/// The live camera canvas: the preview, everything that belongs to *the photo* (the framing edge, the thirds
/// grid and the pose reference, each clipped to it), the pinch/twist/drag layer that places the reference, and
/// the permission panel when there is no camera.
///
/// The frame rect is handed in rather than computed here: it is the same rect the capture crops to, so keeping
/// the maths outside the view is what lets a test assert the framing without a camera.
struct CameraCanvas: View {
    @ObservedObject var model: CameraViewModel
    @State private var guideLoading = GuideLoadingTracker()
    @State private var outline = GuideOutlineStatus()
    /// The reference currently up, if any. A value, not a binding: the canvas only draws it, and a pick is
    /// what changes it.
    let guide: NativePose?
    let isAuthorized: Bool
    /// Where the photo frame sits on this screen, and how big the screen is.
    let stage: CameraStageFrame
    /// Leaves the camera from the permission panel's "Not now".
    let onClose: () -> Void
    /// Draws the live preview instead of the camera's own layer. A rendered test injects a flat colour: the
    /// simulator has no camera feed, and "the area outside the frame is dimmed but not opaque" is a claim
    /// about pixels.
    var previewOverride: AnyView? = nil

    /// In-flight pinch / twist / drag, folded into `model.guideTransform` when the gesture ends.
    @GestureState private var guideGestureDelta = GuideTransform.Delta.identity

    private var frame: CGRect { stage.frame }
    private var guideFrame: CGRect { stage.guideFrame }

    var body: some View {
        ZStack {
            AP.Color.background

            if isAuthorized {
                // The preview **is the frame**, not the screen. Filling the screen instead (build 26) made the
                // 3:4 frame show a ~61 % centre crop of the 4:3 sensor: the app's 1× looked about 1.6× tighter
                // than the iPhone Camera at 1×/4:3, and the saved photo held content the frame never showed.
                // Sized to the frame, aspect-fill of the 4:3 stream into a 3:4 rect is the whole wide lens's
                // field of view — the same framing the iPhone gives at 1× / 4:3 — and 1:1 / 9:16 show exactly
                // the centred crop the shutter saves. Everything outside the photo is the black of a camera
                // viewfinder (the iPhone does the same in 4:3), so the controls sit on black, not on a preview
                // that could never be part of the file.
                preview
                    .frame(width: frame.width, height: frame.height)
                    .clipped()
                    .position(x: frame.midX, y: frame.midY)

                // A full-bleed frame has no edge to mark: its edge is the screen's, so corner guides there
                // would be drawn under the controls or off the display.
                if !stage.isFullBleed {
                    frameEdge
                }

                if model.isGridVisible {
                    CameraFramingGrid()
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                }

                // `.nb-camera-pose-reference` — the reference area is a fraction of the framing rect, and the
                // guide's layer is clipped to the rect before it is positioned: pinch / twist / drag can push
                // the line art past its box, and a reference painted outside the photo is a picture the
                // shutter can never take.
                if let guide, model.isPoseGuideVisible {
                    ZStack {
                        guideOverlay(for: guide)
                            .frame(width: guideFrame.width, height: guideFrame.height)
                            .position(x: guideFrame.midX, y: guideFrame.midY)
                        loadingLabel(for: guide, in: guideFrame)
                    }
                    .frame(width: frame.width, height: frame.height)
                    // Clip *before* positioning: `.position` makes a view take all the space it is offered, so
                    // a clip after it would cut at the canvas edge and the guide would still reach the bars.
                    .clipped()
                    .position(x: frame.midX, y: frame.midY)
                    // Only the part inside the frame is drawn, so only that part is announced.
                    .accessibilityElement(children: .ignore)
                    .accessibilityLabel("Pose guide")
                    .accessibilityValue(guide.id)
                    .accessibilityIdentifier("camera.poseGuide")
                    // The reference is the entry point of its own sheet, so VoiceOver gets the same action.
                    .accessibilityAction(named: "Adjust guide") { model.openGuideAdjust() }
                }

                // Pinch / twist / drag on the photo places the pose reference; the reference itself stays
                // non-interactive so a thin skeleton is never a hard touch target. The catcher is the framing
                // rect: a drag that starts outside the photo must not move the guide inside it.
                if guide != nil, model.isPoseGuideVisible {
                    Color.clear
                        .frame(width: frame.width, height: frame.height)
                        .position(x: frame.midX, y: frame.midY)
                        .contentShape(Rectangle())
                        .onTapGesture(count: 2) { model.resetGuideTransform() }
                        // One tap on the reference opens the sheet that adjusts it: the guide is the control.
                        .onTapGesture { model.openGuideAdjust() }
                        .gesture(guidePlacementGesture)
                        .accessibilityHidden(true)
                }
            } else {
                permissionPanel
            }
        }
        // No clip on the canvas root: the preview and the dim are painted at the screen's size so a safe-area
        // inset container cannot shave an undimmed strip off the status bar or the home indicator.
    }

    @ViewBuilder private var preview: some View {
        if let previewOverride {
            previewOverride
        } else {
            CameraPreview(session: model.camera.session)
        }
    }

    /// The frame is marked by four white corner guides, not a continuous outline.
    private var frameEdge: some View {
        CameraFrameCorners()
            .stroke(Color.white.opacity(CameraStageFrame.edgeOpacity), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
            .frame(width: frame.width - CameraFrameCorners.inset * 2, height: frame.height - CameraFrameCorners.inset * 2)
            .position(x: frame.midX, y: frame.midY)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var guidePlacementGesture: some Gesture {
        SimultaneousGesture(
            SimultaneousGesture(MagnificationGesture(), RotationGesture()),
            DragGesture()
        )
        .updating($guideGestureDelta) { value, state, _ in
            state = Self.delta(from: value)
        }
        .onEnded { value in
            model.commitGuideGesture(Self.delta(from: value))
        }
    }

    private static func delta(
        from value: SimultaneousGesture<SimultaneousGesture<MagnificationGesture, RotationGesture>, DragGesture>.Value
    ) -> GuideTransform.Delta {
        GuideTransform.Delta(
            scale: value.first?.first ?? 1,
            rotation: value.first?.second ?? .zero,
            translation: value.second?.translation ?? .zero
        )
    }

    /// "Loading outline" while the guide's line art downloads. It follows the guide's offset so it stays on
    /// the dashed frame, but not its flip, rotation, scale or opacity.
    @ViewBuilder
    private func loadingLabel(for guide: NativePose, in guideFrame: CGRect) -> some View {
        if guideLoading.isLoading(guide.cameraGuideURL) {
            GuideLoadingLabel()
                .frame(width: guideFrame.width, height: guideFrame.height)
                .position(x: guideFrame.midX, y: guideFrame.midY)
                .offset(model.guideTransform.applying(guideGestureDelta).offset)
        }
    }

    /// The outline with its offline note. The note is drawn here, from the canvas's own state, not inside the
    /// image's failure view: that view is built once when the load fails, before the failure is classified.
    private func guideOverlay(for guide: NativePose) -> some View {
        ZStack {
            guideOutline(for: guide)
            if outline.showsOfflineNote(for: guide.cameraGuideURL) {
                offlineChip.offset(y: GuideFallbackStyle.chipOffset)
            }
        }
    }

    @ViewBuilder
    private func guideOutline(for guide: NativePose) -> some View {
        let placement = model.guideTransform.applying(guideGestureDelta)
        Group {
            if let url = guide.cameraGuideURL {
                KFImage(url)
                    .setProcessor(AppImage.downsample(points: FullScreenImageTarget.drawSize, contentMode: .fit))
                    .placeholder { loadingStandIn(for: url) }
                    .onFailure { outline.loadFailed($0, for: url) }
                    .onSuccess { _ in outline.loadSucceeded() }
                    .onFailureView { noOutlineStandIn(for: guide) }
                    .loadDiskFileSynchronously(false)
                    // The extracted pose is line art on a transparent background, so it is drawn as
                    // a template and the Line colour setting becomes its stroke colour.
                    .contentConfigure { image, _ in
                        image.renderingMode(.template).resizable().scaledToFit()
                    }
                    .foregroundColor(model.guideLineColor.color)
            } else {
                noOutlineStandIn(for: guide)
            }
        }
        .opacity(model.guideOpacity)
        .scaleEffect(x: model.guideFlipped ? -1 : 1, y: 1)
        .scaleEffect(placement.scale)
        .rotationEffect(placement.rotation)
        .offset(placement.offset)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    /// Stand-in while the line art downloads: a pulsing outline-shaped frame. Its label is drawn by the
    /// canvas, outside the guide's flip, rotation and opacity.
    private func loadingStandIn(for url: URL) -> some View {
        GuideLoadingFrame(color: model.guideLineColor.color)
            .onAppear { guideLoading.began(url) }
            .onDisappear { guideLoading.ended(url) }
    }

    /// Stand-in when there is no outline to draw (no URL, or the download failed): a small, thin, faint
    /// stick figure in the Line colour.
    private func noOutlineStandIn(for guide: NativePose) -> some View {
        StickFigureView(kind: .resolve(name: guide.name, category: guide.category, index: 0),
                        lineColor: model.guideLineColor.color,
                        strokeScale: GuideFallbackStyle.strokeScale, size: GuideFallbackStyle.figureSize)
            .opacity(GuideFallbackStyle.opacity)
    }

    /// The outline could not be loaded: the stick figure stays; when the device is offline a note says the
    /// real one is not on it yet (an outline opened before is cached and never lands here).
    private var offlineChip: some View {
        Group {
            Text(OfflineCopy.availableWhenOnline)
                .font(AP.Font.supporting)
                .foregroundStyle(AP.Color.primaryText)
                .padding(.horizontal, AP.Space.space12)
                .padding(.vertical, AP.Space.space8)
                .background(Capsule().fill(AP.Color.warningSurface))
                .accessibilityIdentifier("camera.guide.offline")
        }
    }

    /// The camera's permission state on the shared 72 pt panel — one clean accent-tint circle, title, copy
    /// and one action — instead of a camera tile stacked on a yellow square.
    @MainActor private var permissionPanel: some View {
        CameraPermissionPanel(
            permission: model.coordinator.state.permission,
            onAllow: { model.requestPermission() },
            onOpenSettings: openSystemSettings,
            onDismiss: onClose
        )
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(AP.Color.scrim)
    }

    @MainActor private func openSystemSettings() {
        guard let url = URL(string: UIApplication.openSettingsURLString) else { return }
        UIApplication.shared.open(url)
    }
}

/// `.nb-camera-viewport__grid-overlay` — hairline thirds at 30% white.
struct CameraFramingGrid: View {
    var body: some View {
        GeometryReader { proxy in
            Path { path in
                for step in 1...2 {
                    let x = proxy.size.width * CGFloat(step) / 3
                    path.move(to: CGPoint(x: x, y: 0))
                    path.addLine(to: CGPoint(x: x, y: proxy.size.height))

                    let y = proxy.size.height * CGFloat(step) / 3
                    path.move(to: CGPoint(x: 0, y: y))
                    path.addLine(to: CGPoint(x: proxy.size.width, y: y))
                }
            }
            .stroke(Color.white.opacity(0.3), lineWidth: 1)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// The approved look of the no-outline stand-in: small, thin and faint.
/// What the camera knows about its outline image's load: the offline note shows only when the load failed
/// because the device cannot reach the server, never for a broken file or a refused request.
struct GuideOutlineStatus: Equatable {
    /// The outline whose load failed for want of a connection; any other outline is not affected by it.
    private var offlineURL: URL?

    func showsOfflineNote(for url: URL?) -> Bool {
        url != nil && offlineURL == url
    }

    mutating func loadFailed(_ error: Error, for url: URL?) {
        offlineURL = OfflineFailure.isConnectivity(error) ? url : nil
    }

    mutating func loadSucceeded() {
        offlineURL = nil
    }
}

enum GuideFallbackStyle {
    static let figureSize: CGFloat = 0.5
    static let strokeScale: CGFloat = 0.4
    static let opacity: Double = 0.45
    /// Where the offline note sits below the centred stick figure.
    static let chipOffset: CGFloat = 96
}

/// Which guide URL is still downloading. Keyed by URL, not a flag: when the pose changes mid-load the
/// new placeholder can appear before the old one disappears, and the old one's exit must not clear the
/// new one's state.
struct GuideLoadingTracker: Equatable {
    private var url: URL?

    mutating func began(_ url: URL) { self.url = url }

    mutating func ended(_ url: URL) {
        if self.url == url { self.url = nil }
    }

    func isLoading(_ url: URL?) -> Bool { url != nil && self.url == url }
}

/// The loading stand-in: an outline-shaped dashed frame that pulses (held still under Reduce Motion).
struct GuideLoadingFrame: View {
    let color: Color
    @State private var isPulsing = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        RoundedRectangle(cornerRadius: AP.Radius.radius24, style: .continuous)
            .strokeBorder(color, style: StrokeStyle(lineWidth: 2, dash: [6, 8]))
            .aspectRatio(3.0 / 4.0, contentMode: .fit)
            .padding(.horizontal, AP.Space.space48)
            .opacity(APSkeleton.opacity(isPulsing: isPulsing, reduceMotion: reduceMotion))
            .onAppear {
                guard !reduceMotion else { return }
                withAnimation(.easeInOut(duration: APSkeleton.pulseDuration).repeatForever(autoreverses: true)) {
                    isPulsing = true
                }
            }
    }
}

/// "Loading outline" on a scrim so it reads on the dark camera and on a bright preview; it follows
/// Dynamic Type and wraps instead of clipping. It is drawn outside the guide's flip, rotation and
/// opacity so it is never mirrored or faded by them; it does follow the guide's offset, so it stays on
/// the frame after the guide has been moved.
private struct GuideLoadingLabel: View {
    var body: some View {
        Text("Loading outline")
            .font(AP.Font.supporting)
            .foregroundStyle(AP.Color.primaryText)
            .multilineTextAlignment(.center)
            .padding(.horizontal, AP.Space.space16)
            .padding(.vertical, AP.Space.space8)
            .background(AP.Color.scrim, in: RoundedRectangle(cornerRadius: AP.Radius.radius16, style: .continuous))
            .padding(.horizontal, AP.Space.space16)
    }
}
