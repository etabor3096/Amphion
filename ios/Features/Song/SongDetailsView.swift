import SwiftUI

/// Key, tempo and tuning, each opening a short explanation (US-09).
struct SongDetailsView: View {
    let details: [SongDetail]
    @State private var explained: SongDetail.Kind?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            FlowLayout {
                ForEach(details) { detail in
                    chip(detail)
                }
            }
            if let detail = details.first(where: { $0.kind == explained }) {
                explanation(detail)
            }
        }
    }

    private func chip(_ detail: SongDetail) -> some View {
        Button {
            explained = explained == detail.kind ? nil : detail.kind
        } label: {
            HStack(spacing: 6) {
                Text("\(detail.title):").foregroundStyle(ColorToken.muted.color)
                Text(detail.value).fontWeight(.semibold)
                Image(systemName: "info.circle")
                    .foregroundStyle(ReadableColor.primary.color)
                    .accessibilityHidden(true)
            }
            .amphionType(.body)
            .padding(.horizontal, 14)
            .frame(minHeight: 44)
            .background(ColorToken.surface.color, in: Capsule())
            .overlay(Capsule().strokeBorder(ColorToken.border.color))
        }
        .buttonStyle(.plain)
        .accessibilityLabel("\(detail.title): \(detail.value)")
        .accessibilityHint(explained == detail.kind ? "Hides the explanation" : "Shows an explanation")
        .accessibilityIdentifier("detail-\(detail.kind.rawValue)")
    }

    private func explanation(_ detail: SongDetail) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(detail.explanation)
                .amphionType(.body)
                .frame(maxWidth: .infinity, alignment: .leading)
                .accessibilityIdentifier("detail-explanation")
            Button("Close") { explained = nil }
                .buttonStyle(QuietButtonStyle())
                .accessibilityIdentifier("close-explanation")
        }
        .padding(14)
        .background(ColorToken.surfaceRaised.color, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
    }
}
