import SwiftUI

/// The shell's destinations. `create`, `library`, `explore` and `account` are the tabs in the dock's pill;
/// `camera` is the round button beside it and is never a selected pill.
enum AppTab: Hashable {
    case create, library, explore, account, camera

    /// The tabs drawn in the dock's pill, left to right. Create is the Add pose flow's home, so it
    /// disappears with the remote extraction flag instead of leading to a dead screen.
    static func pillTabs(extractEnabled: Bool) -> [AppTab] {
        extractEnabled ? [.create, .library, .explore, .account] : [.library, .explore, .account]
    }
}

/// Which tab the app shows, given the remote extraction flag. Pure, so "flag off lands on Explore" is
/// asserted without a screen.
enum AppTabRouting {
    /// Where a fresh launch lands: Create, or Explore while Create is hidden.
    static func launchTab(extractEnabled: Bool) -> AppTab {
        extractEnabled ? .create : .explore
    }

    /// The tab to actually show for a requested one: Create is unreachable while the flag is off.
    static func resolved(_ tab: AppTab, extractEnabled: Bool) -> AppTab {
        tab == .create && !extractEnabled ? .explore : tab
    }
}

/// Where the camera goes back to. The camera is a tab, so opening it tears down the stack it was
/// opened from; this remembers which content tab that was and which tab has to re-push a pose detail.
/// Where a camera open came from. Only a detail has something to come back to; a card's camera
/// button opens the camera over the tab it is on, so closing must not push a detail nobody opened.
enum CameraOpenSource: Equatable {
    case detail
    case card

    func entry(for request: CameraPoseRequest) -> CameraEntry {
        switch self {
        case .detail: return .poseDetail(request)
        case .card: return .home
        }
    }
}

struct APCameraReturn: Equatable {
    /// The last content tab shown before the camera, so Close lands back on it.
    private(set) var lastContentTab: AppTab
    /// The tab whose stack re-pushes the detail the camera was opened from.
    private(set) var resumeTab: AppTab

    init(launchTab: AppTab) {
        lastContentTab = launchTab
        resumeTab = launchTab
    }

    /// The selected tab moved. The camera itself is not a place to return to.
    mutating func tabChanged(to tab: AppTab) {
        if tab != .camera { lastContentTab = tab }
    }

    /// "Use this pose" from a detail: closing has to re-push that detail on this same tab.
    mutating func openedFromDetail() {
        resumeTab = lastContentTab
    }

    /// Close was pressed: the tab to show, which is also the one that re-pushes the detail.
    mutating func closed(extractEnabled: Bool) -> AppTab {
        let destination = AppTabRouting.resolved(lastContentTab, extractEnabled: extractEnabled)
        resumeTab = destination
        return destination
    }

    /// Create disappeared while the camera was up: fall back to a tab that still exists.
    mutating func extractionFlagChanged(extractEnabled: Bool) {
        lastContentTab = AppTabRouting.resolved(lastContentTab, extractEnabled: extractEnabled)
    }

    /// The detail `tab` has to re-push: only the tab the camera came from takes it.
    func resumePose(for tab: AppTab, slot: PosesResumeSlot) -> CameraPoseRequest? {
        resumeTab == tab ? slot.targetToRestore : nil
    }
}

struct RootNavigation<Content: View>: View {
    @ViewBuilder var content: () -> Content
    var body: some View {
        if #available(iOS 16.0, *) {
            NavigationStack { content() }
        } else {
            NavigationView { content() }.navigationViewStyle(.stack)
        }
    }
}

struct ShareSheet: UIViewControllerRepresentable {
    let items: [Any]
    func makeUIViewController(context: Context) -> UIActivityViewController {
        UIActivityViewController(activityItems: items, applicationActivities: nil)
    }
    func updateUIViewController(_ uiViewController: UIActivityViewController, context: Context) {}
}

extension View {
    /// Marks this view as the source of a zoom transition (iOS 18+). Older systems keep the
    /// standard push / cover animation, and so does a nil namespace.
    @ViewBuilder
    func zoomTransitionSource<ID: Hashable>(id: ID, in namespace: Namespace.ID?, cornerRadius: CGFloat = 0) -> some View {
        if #available(iOS 18.0, *), let namespace {
            self.matchedTransitionSource(id: id, in: namespace) { configuration in
                configuration.clipShape(RoundedRectangle(cornerRadius: cornerRadius))
            }
        } else {
            self
        }
    }

    /// Zooms the destination out of (and back into) the source registered with the same id and
    /// namespace, for both open and close (including the interactive swipe back).
    @ViewBuilder
    func zoomTransition<ID: Hashable>(sourceID: ID, in namespace: Namespace.ID?) -> some View {
        if #available(iOS 18.0, *), let namespace {
            self.navigationTransition(.zoom(sourceID: sourceID, in: namespace))
        } else {
            self
        }
    }
}
