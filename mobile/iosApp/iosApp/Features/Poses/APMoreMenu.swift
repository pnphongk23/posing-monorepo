// The labelled "More" menu: Settings behind one 44 pt header control. Jobs and Saved live in the
// Library tab.

import SwiftUI

struct APMoreMenu: View {
    /// Settings opens the existing Account/Settings screen (F8: the gear row).
    var settingsDestination: AnyView?
    /// `nil` lets the card take the full available width (the AX sizes, where 296 pt would clip).
    var maxWidth: CGFloat? = 296
    var onSettingsTapped: () -> Void = {}

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            if let settingsDestination {
                settingsRow(destination: settingsDestination)
            }
        }
        // 296 pt on a 390 pt screen, and it shrinks instead of overflowing on a 320 pt one; at the AX
        // sizes the caller passes `nil` so the card uses the whole width and its rows can wrap.
        .frame(
            minWidth: maxWidth == nil ? 0 : 280,
            idealWidth: maxWidth ?? 0,
            maxWidth: maxWidth ?? .infinity,
            alignment: .leading
        )
        .background(
            RoundedRectangle(cornerRadius: AP.Radius.radius24, style: .continuous)
                .fill(AP.Color.surface)
        )
        .apElevation(.e1, cornerRadius: AP.Radius.radius24)
        .accessibilityElement(children: .contain)
    }

    private func settingsRow(destination: AnyView) -> some View {
        NavigationLink(destination: destination) {
            row(
                systemImage: "gearshape",
                title: "Settings",
                subtitle: "",
                isEnabled: true,
                trailing: { chevronIcon }
            )
        }
        .buttonStyle(.plain)
        .simultaneousGesture(TapGesture().onEnded(onSettingsTapped))
        .accessibilityLabel("Open Settings")
        .accessibilityIdentifier("poses.menu.settings")
    }

    private func row<Trailing: View>(
        systemImage: String,
        title: String,
        subtitle: String,
        isEnabled: Bool,
        @ViewBuilder trailing: () -> Trailing
    ) -> some View {
        HStack(alignment: .center, spacing: AP.Space.space12) {
            Image(systemName: systemImage)
                .font(.system(size: 17, weight: .semibold))
                .foregroundStyle(isEnabled ? AP.Color.primaryText : AP.Color.disabled)
                .frame(width: 24)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: AP.Space.space4) {
                Text(title)
                    .font(AP.Font.heading)
                    .foregroundStyle(isEnabled ? AP.Color.primaryText : AP.Color.disabled)
                    .fixedSize(horizontal: false, vertical: true)
                if !subtitle.isEmpty {
                    Text(subtitle)
                        .font(AP.Font.caption)
                        .foregroundStyle(AP.Color.secondaryText)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: AP.Space.space8)
            trailing()
        }
        .padding(AP.Space.space12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .contentShape(Rectangle())
    }

    private var separator: some View {
        Rectangle()
            .fill(AP.Color.separator)
            .frame(height: 1)
            .padding(.horizontal, AP.Space.space16)
    }

    private var chevronIcon: some View {
        Image(systemName: "chevron.right")
            .font(.system(size: 14, weight: .semibold))
            .foregroundStyle(AP.Color.secondaryText)
            .accessibilityHidden(true)
    }
}
