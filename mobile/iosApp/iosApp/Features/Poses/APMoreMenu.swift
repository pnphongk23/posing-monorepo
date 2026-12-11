// The labelled "More" menu: Jobs (with its pending count) and Saved behind one 44 pt header control.
// Settings is the Account tab.

import SwiftUI

struct APMoreMenu: View {
    /// The rows to draw, from `APMoreMenuSpec`.
    var rows: [APMoreMenuRowSpec]
    /// `nil` lets the card take the full available width (the AX sizes, where 296 pt would clip).
    var maxWidth: CGFloat? = 296
    var onSelect: (APMoreMenuRowSpec.Kind) -> Void = { _ in }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(rows.enumerated()), id: \.element.kind) { index, spec in
                if index > 0 { separator }
                menuRow(spec)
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

    private func menuRow(_ spec: APMoreMenuRowSpec) -> some View {
        Button { onSelect(spec.kind) } label: {
            row(
                systemImage: spec.systemImage,
                title: spec.title,
                subtitle: "",
                isEnabled: true,
                trailing: {
                    HStack(spacing: AP.Space.space8) {
                        if let badge = spec.badge { badgePill(badge) }
                        chevronIcon
                    }
                }
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(spec.badge.map { "\(spec.title), \($0) pending" } ?? spec.title)
        .accessibilityIdentifier(spec.kind == .jobs ? "poses.menu.jobs" : "poses.menu.saved")
    }

    private func badgePill(_ count: Int) -> some View {
        Text("\(count)")
            .font(AP.Font.caption)
            .foregroundStyle(AP.Color.selectedForeground)
            .padding(.horizontal, AP.Space.space8)
            .padding(.vertical, AP.Space.space4)
            .background(Capsule(style: .continuous).fill(AP.Color.selectedBackground))
            .accessibilityHidden(true)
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
