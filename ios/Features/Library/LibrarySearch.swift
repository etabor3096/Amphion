import SwiftUI

/// The search field and filter button, then the active filters as removable chips with Clear all (US-17, demo
/// `03-library` and `04-filter-sort`).
struct LibrarySearch: View {
    @Binding var query: LibraryQuery
    let onFilters: () -> Void
    @FocusState private var focused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 10) {
                searchField
                Button(action: onFilters) {
                    Image(systemName: "line.3.horizontal.decrease")
                        .font(.system(size: 17, weight: .semibold))
                        .foregroundStyle(ColorToken.text.color)
                        .frame(width: 48, height: 48)
                        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 12))
                        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
                        .overlay(alignment: .topTrailing) {
                            if !query.chips.isEmpty {
                                Circle()
                                    .fill(ColorToken.primary.color)
                                    .frame(width: 9, height: 9)
                                    .padding(7)
                            }
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Filter and sort songs")
                .accessibilityValue(query.chips.isEmpty ? "" : "\(query.chips.count) on")
                .accessibilityIdentifier("library-filter")
            }
            if !query.chips.isEmpty { chips }
        }
    }

    private var searchField: some View {
        HStack(spacing: 8) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(ColorToken.muted.color)
                .accessibilityHidden(true)
            TextField("Search songs or artists", text: $query.search)
                .amphionType(.bodyLarge)
                .focused($focused)
                .submitLabel(.search)
                .autocorrectionDisabled()
                .textInputAutocapitalization(.never)
                .accessibilityLabel("Search by song name or artist")
                .accessibilityIdentifier("library-search")
            if !query.search.isEmpty {
                Button {
                    query.search = ""
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(ColorToken.muted.color)
                        .frame(width: 44, height: 44)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Clear search")
                .accessibilityIdentifier("library-search-clear")
            }
        }
        .padding(.horizontal, 14)
        .frame(minHeight: 48)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 12))
        .overlay(RoundedRectangle(cornerRadius: 12).strokeBorder(ColorToken.border.color))
        .contentShape(Rectangle())
        .onTapGesture { focused = true }
    }

    private var chips: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                ForEach(query.chips, id: \.self) { chip in
                    Button {
                        query = query.removing(chip)
                    } label: {
                        HStack(spacing: 6) {
                            Text(chip.title).amphionType(.label)
                            Image(systemName: "xmark").font(.system(size: 11, weight: .bold))
                        }
                        .foregroundStyle(ReadableColor.primary.color)
                        .padding(.horizontal, 12)
                        .frame(minHeight: 34)
                        .background(ColorToken.primary.color.opacity(0.12), in: Capsule())
                        .frame(minHeight: 44)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Remove filter: \(chip.title)")
                    .accessibilityIdentifier("filter-chip-\(chip.title)")
                }
                Button("Clear all") { query = query.cleared }
                    .amphionType(.label)
                    .foregroundStyle(ColorToken.muted.color)
                    .frame(minHeight: 44)
                    .accessibilityIdentifier("filter-chips-clear-all")
            }
        }
        // The row scrolls sideways inside the screen's padding, like the folder chips.
        .padding(.horizontal, -24)
        .contentMargins(.horizontal, 24, for: .scrollContent)
    }
}

/// A search or filters that match no song: say so, never a blank list (US-17).
struct NoMatches: View {
    let search: String

    private var trimmed: String { search.trimmingCharacters(in: .whitespacesAndNewlines) }

    var body: some View {
        VStack(spacing: 8) {
            Text(trimmed.isEmpty ? "No songs match these filters." : "No songs match \u{201C}\(trimmed)\u{201D}.")
                .amphionType(.bodyLarge)
                .accessibilityIdentifier("no-matches-title")
            Text(trimmed.isEmpty ? "Try removing a filter." : "Try a different song name or artist, or clear your search.")
                .amphionType(.body)
                .foregroundStyle(ColorToken.muted.color)
        }
        .multilineTextAlignment(.center)
        .frame(maxWidth: .infinity)
        .padding(24)
        .background(ColorToken.surface.color, in: RoundedRectangle(cornerRadius: 16))
        .overlay(RoundedRectangle(cornerRadius: 16).strokeBorder(ColorToken.border.color))
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("no-matches")
    }
}
