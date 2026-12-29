import SwiftUI

struct DriftPrimaryButton: View {
    let title: String
    var isLoading = false
    var disabled = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Group {
                if isLoading {
                    ProgressView().tint(DriftTheme.primaryActionForeground)
                } else {
                    Text(title)
                        .fontWeight(.bold)
                        .multilineTextAlignment(.center)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 8)
                }
            }
            .frame(maxWidth: .infinity)
            .frame(minHeight: 56)
            .foregroundStyle(DriftTheme.primaryActionForeground)
            .background(
                DriftTheme.primaryActionBackground,
                in: RoundedRectangle(cornerRadius: 18, style: .continuous)
            )
        }
        .buttonStyle(.plain)
        .accessibilityLabel(title)
        .disabled(disabled || isLoading)
        .opacity(disabled ? 0.55 : 1)
    }
}

/// Shared top-level page heading. The reserved eyebrow line keeps every main
/// tab's title on the same baseline, while `driftPageSafeArea()` lets the
/// system place the whole header below the status bar or Dynamic Island.
struct PageHeader: View {
    let title: String
    let subtitle: String
    var eyebrow: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            Group {
                if let eyebrow, !eyebrow.isEmpty {
                    Text(eyebrow)
                        .foregroundStyle(.secondary)
                } else {
                    Text(" ")
                        .hidden()
                        .accessibilityHidden(true)
                }
            }
            .font(.caption)
            .frame(height: 16, alignment: .bottom)

            Text(title)
                .font(.system(size: 32, weight: .bold, design: .rounded))
                .tracking(-0.7)
                .lineLimit(2)

            Text(subtitle)
                .font(.subheadline)
                .foregroundStyle(.secondary)
                .lineLimit(2)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .accessibilityElement(children: .contain)
    }
}

struct SectionHeader: View {
    let title: String
    var actionTitle: String?
    var action: (() -> Void)?

    var body: some View {
        HStack {
            Text(title).font(.headline)
            Spacer()
            if let actionTitle, let action {
                Button(actionTitle, action: action)
                    .font(.subheadline)
                    .foregroundStyle(DriftTheme.pink)
            }
        }
    }
}
