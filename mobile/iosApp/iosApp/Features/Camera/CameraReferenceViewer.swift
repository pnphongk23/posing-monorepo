import Kingfisher
import SwiftUI

/// The URLs the viewer draws. Signed URLs expire, so a retry may swap in fresh ones.
struct CameraReferenceURLs: Equatable {
    var image: URL
    var guide: URL?
}

/// The pose's original photo, full screen over the live camera: fitted whole, pinch-zoomable to 5×, with
/// the extracted skeleton laid over it on request. The camera session keeps running behind it, so closing
/// it leaves a camera that can shoot at once.
struct CameraReferenceViewer: View {
    let initialURLs: CameraReferenceURLs
    let topInset: CGFloat
    let bottomInset: CGFloat
    /// Fresh URLs for the same pose after a failed load; `nil` keeps the current ones.
    let refreshURLs: () async -> CameraReferenceURLs?
    let onClose: () -> Void
    let onAdjustSkeleton: () -> Void

    private enum Phase: Equatable {
        case loading
        case loaded(CGSize)
        case failed
    }

    @State private var urls: CameraReferenceURLs
    @State private var phase: Phase = .loading
    /// Only a missing connection says "available when you're back online"; a refusal or a broken file keeps its own copy.
    @State private var failureIsOffline = false
    @State private var reloadToken = 0
    @State private var showsSkeleton = false
    @State private var scale: CGFloat = 1
    @State private var offset: CGSize = .zero
    @GestureState private var pinch: CGFloat = 1
    @GestureState private var drag: CGSize = .zero
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    init(
        urls: CameraReferenceURLs,
        topInset: CGFloat,
        bottomInset: CGFloat,
        refreshURLs: @escaping () async -> CameraReferenceURLs? = { nil },
        onClose: @escaping () -> Void,
        onAdjustSkeleton: @escaping () -> Void
    ) {
        initialURLs = urls
        _urls = State(initialValue: urls)
        self.topInset = topInset
        self.bottomInset = bottomInset
        self.refreshURLs = refreshURLs
        self.onClose = onClose
        self.onAdjustSkeleton = onAdjustSkeleton
    }

    var body: some View {
        GeometryReader { proxy in
            ZStack {
                Color.black.opacity(0.96).ignoresSafeArea()
                stage(in: proxy.size)
                chrome
            }
            .frame(width: proxy.size.width, height: proxy.size.height)
        }
        .ignoresSafeArea()
        .accessibilityElement(children: .contain)
        .accessibilityAddTraits(.isModal)
        .accessibilityAction(.escape) { onClose() }
        .accessibilityIdentifier("camera.reference.viewer")
    }

    // MARK: Stage

    private func effectiveScale() -> CGFloat {
        CameraReferenceMath.clampedScale(scale * pinch)
    }

    private func fitted(in container: CGSize) -> CGSize {
        guard case let .loaded(size) = phase else { return .zero }
        return CameraReferenceMath.fittedSize(image: size, in: container)
    }

    private func effectiveOffset(in container: CGSize) -> CGSize {
        let current = effectiveScale()
        if CameraReferenceMath.isZoomed(current) {
            return CameraReferenceMath.clampedOffset(
                CGSize(width: offset.width + drag.width, height: offset.height + drag.height),
                scale: current, fitted: fitted(in: container), container: container
            )
        }
        // Unzoomed, a downward drag carries the photo with the finger on its way out.
        return CGSize(width: 0, height: max(0, drag.height))
    }

    @ViewBuilder
    private func stage(in container: CGSize) -> some View {
        switch phase {
        case .failed:
            failureState
        case .loading, .loaded:
            ZStack {
                photo
                if showsSkeleton, let guideURL = urls.guide, case let .loaded(size) = phase {
                    skeleton(guideURL, frame: CameraReferenceMath.skeletonFrame(photo: size, in: container))
                }
            }
            .frame(width: container.width, height: container.height)
            .scaleEffect(effectiveScale())
            .offset(effectiveOffset(in: container))
            .opacity(phase == .loading ? 1 : 1 - Double(min(drag.height, 200) / 800))
            .contentShape(Rectangle())
            .onTapGesture(count: 2) { reset() }
            .gesture(gestures(in: container))
            .accessibilityElement(children: .ignore)
            .accessibilityLabel("Original photo")
            .accessibilityHint("Pinch to zoom, double tap to reset")
            .accessibilityAddTraits(.isImage)
            .accessibilityAction(named: "Reset zoom") { reset() }
        }
    }

    private var photo: some View {
        KFImage(urls.image)
            .setProcessor(AppImage.downsample(points: FullScreenImageTarget.drawSize, contentMode: .fit))
            .placeholder { loadingState }
            .onSuccess { result in
                let size = result.image.size
                Task { @MainActor in phase = .loaded(size) }
            }
            .onFailure { error in
                let offline = OfflineFailure.isConnectivity(error)
                Task { @MainActor in
                    failureIsOffline = offline
                    phase = .failed
                }
            }
            .loadDiskFileSynchronously(false)
            .contentConfigure { image, _ in image.resizable().scaledToFit() }
            .id(reloadToken)
    }

    /// The extracted line art in the same fit box as the photo, so both share one transform. A skeleton that
    /// fails to load simply is not drawn: the photo is what the viewer is for.
    private func skeleton(_ url: URL, frame: CGSize) -> some View {
        KFImage(url)
            .setProcessor(AppImage.downsample(points: FullScreenImageTarget.drawSize, contentMode: .fit))
            .onFailureView { Color.clear }
            .loadDiskFileSynchronously(false)
            .contentConfigure { image, _ in image.renderingMode(.template).resizable() }
            .frame(width: frame.width, height: frame.height)
            .foregroundColor(AP.Color.accent)
            .shadow(color: Color.black.opacity(0.6), radius: 1.5)
            .allowsHitTesting(false)
            .accessibilityHidden(true)
    }

    private var loadingState: some View {
        VStack(spacing: AP.Space.space16) {
            GuideLoadingFrame(color: Color.white.opacity(0.7))
            Text("Loading photo")
                .font(AP.Font.supporting)
                .foregroundStyle(Color.white.opacity(0.8))
        }
        .accessibilityElement(children: .combine)
    }

    private var failureState: some View {
        VStack(spacing: AP.Space.space16) {
            Image(systemName: "photo.badge.exclamationmark")
                .font(.system(size: 36))
                .foregroundStyle(Color.white.opacity(0.8))
                .accessibilityHidden(true)
            if failureIsOffline {
                Text(OfflineCopy.availableWhenOnline)
                    .font(AP.Font.heading)
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                    .accessibilityIdentifier("camera.reference.offline")
            } else {
                Text("Couldn't load the original photo")
                    .font(AP.Font.heading)
                    .foregroundStyle(Color.white)
                    .multilineTextAlignment(.center)
                Text("Check your connection and try again.")
                    .font(AP.Font.supporting)
                    .foregroundStyle(Color.white.opacity(0.8))
                    .multilineTextAlignment(.center)
            }
            Button(action: retry) {
                Text("Try again")
            }
            .buttonStyle(APPrimaryButtonStyle())
            .padding(.top, AP.Space.space8)
            .accessibilityIdentifier("camera.reference.retry")
        }
        .padding(.horizontal, AP.Space.space32)
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("camera.reference.error")
    }

    // MARK: Gestures

    private func gestures(in container: CGSize) -> some Gesture {
        MagnificationGesture()
            .updating($pinch) { value, state, _ in state = value }
            .onEnded { value in
                scale = CameraReferenceMath.clampedScale(scale * value)
                settle(in: container)
            }
            .simultaneously(with:
                DragGesture()
                    .updating($drag) { value, state, _ in state = value.translation }
                    .onEnded { value in
                        if CameraReferenceMath.isZoomed(scale) {
                            offset = CGSize(
                                width: offset.width + value.translation.width,
                                height: offset.height + value.translation.height
                            )
                            settle(in: container)
                        } else if CameraReferenceMath.shouldDismiss(translationY: value.translation.height, scale: scale) {
                            onClose()
                        }
                    }
            )
    }

    /// Commits the clamp after a gesture; an unzoomed photo goes back to the centre.
    private func settle(in container: CGSize) {
        guard CameraReferenceMath.isZoomed(scale) else {
            scale = 1
            offset = .zero
            return
        }
        offset = CameraReferenceMath.clampedOffset(
            offset, scale: scale, fitted: fitted(in: container), container: container
        )
    }

    private func reset() {
        let apply = {
            scale = 1
            offset = .zero
        }
        if reduceMotion { apply() } else { withAnimation(.easeOut(duration: 0.2)) { apply() } }
    }

    private func retry() {
        Task { @MainActor in
            if let fresh = await refreshURLs() { urls = fresh }
            phase = .loading
            reloadToken += 1
        }
    }

    // MARK: Chrome

    private var chrome: some View {
        VStack(spacing: 0) {
            topBar
            if let badge = CameraReferenceMath.badge(for: effectiveScale()) {
                HStack {
                    Text(badge)
                        .font(AP.Font.caption.weight(.semibold))
                        .foregroundStyle(Color.white)
                        .padding(.horizontal, AP.Space.space12)
                        .frame(height: 28)
                        .background(CameraGlassBackground(shape: .capsule))
                        .accessibilityLabel("Zoom \(badge)")
                        .accessibilityIdentifier("camera.reference.zoomBadge")
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, CameraProto.controlInset)
                .padding(.top, AP.Space.space8)
            }
            Spacer(minLength: 0)
            bottomBar
        }
    }

    private var topBar: some View {
        HStack(spacing: AP.Space.space12) {
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(AP.Font.heading)
                    .foregroundStyle(Color.white)
                    .frame(width: AP.HitTarget.minimum, height: AP.HitTarget.minimum)
                    .background(CameraGlassBackground(shape: .circle))
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Close original photo")
            .accessibilityIdentifier("camera.reference.close")

            Text("Original")
                .font(AP.Font.heading)
                .foregroundStyle(Color.white)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: 0)

            HStack(spacing: AP.Space.space8) {
                Text("Skeleton")
                    .font(AP.Font.supporting.weight(.semibold))
                    .foregroundStyle(Color.white)
                    .accessibilityHidden(true)
                Toggle("Skeleton", isOn: $showsSkeleton)
                    .labelsHidden()
                    .tint(AP.Color.accent)
                    .disabled(urls.guide == nil)
                    .accessibilityLabel("Skeleton")
                    .accessibilityValue(urls.guide == nil ? "Unavailable" : (showsSkeleton ? "On" : "Off"))
                    .accessibilityIdentifier("camera.reference.skeleton")
            }
            .padding(.leading, AP.Space.space16)
            .padding(.trailing, AP.Space.space8)
            .frame(height: AP.HitTarget.minimum)
            .background(CameraGlassBackground(shape: .capsule))
            .opacity(urls.guide == nil ? 0.5 : 1)
        }
        .padding(.horizontal, CameraProto.controlInset)
        .padding(.top, topInset)
        .padding(.bottom, AP.Space.space16)
        .background(
            LinearGradient(colors: [Color.black.opacity(0.7), Color.black.opacity(0)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .top)
        )
    }

    private var bottomBar: some View {
        VStack(spacing: AP.Space.space12) {
            Text("Pinch to zoom · Double-tap to reset")
                .font(AP.Font.supporting)
                .foregroundStyle(Color.white.opacity(0.8))
                .accessibilityHidden(true)
            Button(action: onAdjustSkeleton) {
                Text("Adjust skeleton")
                    .frame(maxWidth: .infinity)
            }
            .buttonStyle(APPrimaryButtonStyle())
            .accessibilityIdentifier("camera.reference.adjust")
        }
        .padding(.horizontal, CameraProto.controlInset)
        .padding(.top, AP.Space.space16)
        .padding(.bottom, max(bottomInset, AP.Space.space16))
        .background(
            LinearGradient(colors: [Color.black.opacity(0), Color.black.opacity(0.7)], startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea(edges: .bottom)
        )
    }
}
