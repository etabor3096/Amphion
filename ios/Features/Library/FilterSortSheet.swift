import SwiftUI

/// Filter and sort (US-17, demo `04-filter-sort`): sort by Newest, Oldest, Song name A–Z or Artist A–Z; narrow by date
/// saved and by one or more artists. Nothing changes in the Library until Apply.
struct FilterSortSheet: View {
    let artists: [String]
    let onApply: (LibraryQuery) -> Void
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var typeSize
    @State private var draft: LibraryQuery
    @State private var from: Date
    @State private var to: Date

    private enum DateChoice: Hashable { case any, last7Days, last30Days, custom }

    init(query: LibraryQuery, artists: [String], onApply: @escaping (LibraryQuery) -> Void) {
        self.artists = artists
        self.onApply = onApply
        _draft = State(initialValue: query)
        if case .custom(let from, let to) = query.date {
            _from = State(initialValue: from)
            _to = State(initialValue: to)
        } else {
            let today = Date()
            _from = State(initialValue: Calendar.current.date(byAdding: .day, value: -30, to: today) ?? today)
            _to = State(initialValue: today)
        }
    }

    private var dateChoice: DateChoice {
        switch draft.date {
        case .any: .any
        case .last7Days: .last7Days
        case .last30Days: .last30Days
        case .custom: .custom
        }
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    section(String(localized: "Sort by")) {
                        options(LibraryQuery.Sort.allCases.map { sort in (sort.title, draft.sort == sort, { draft.sort = sort }) })
                    }
                    section(String(localized: "Date saved")) {
                        options([
                            (String(localized: "Any time"), dateChoice == .any, { draft.date = .any }),
                            (String(localized: "Last 7 days"), dateChoice == .last7Days, { draft.date = .last7Days }),
                            (String(localized: "Last 30 days"), dateChoice == .last30Days, { draft.date = .last30Days }),
                            (String(localized: "Custom range"), dateChoice == .custom, { draft.date = .custom(from: from, to: to) }),
                        ])
                        if dateChoice == .custom { customRange }
                    }
                    section(String(localized: "Artist")) {
                        if artists.isEmpty {
                            Text("Add an artist to a song to filter by it.")
                                .amphionType(.body)
                                .foregroundStyle(ColorToken.muted.color)
                        } else {
                            VStack(spacing: 0) {
                                ForEach(artists, id: \.self) { artist in artistRow(artist) }
                            }
                        }
                    }
                }
                .padding(20)
            }
            .foregroundStyle(ColorToken.text.color)
            .background(ColorToken.background.color.ignoresSafeArea())
            .safeAreaInset(edge: .bottom) {
                let buttons = typeSize.isAccessibilitySize
                    ? AnyLayout(VStackLayout(spacing: 8)) : AnyLayout(HStackLayout(spacing: 12))
                buttons {
                    Button("Clear all") { draft = draft.cleared }
                        .buttonStyle(SecondaryButtonStyle())
                        .accessibilityIdentifier("filter-clear-all")
                    Button("Apply") {
                        onApply(draft)
                        dismiss()
                    }
                    .buttonStyle(PrimaryButtonStyle())
                    .accessibilityIdentifier("filter-apply")
                }
                .padding(.horizontal, 20)
                .padding(.vertical, 12)
                .background(ColorToken.background.color)
                .accessibilityElement(children: .contain)
                .accessibilityIdentifier("filter-actions")
            }
            .navigationTitle("Filter and sort")
            .navigationBarTitleDisplayMode(.inline)
            .opaqueNavigationBar()
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityIdentifier("filter-cancel")
                }
            }
        }
        .presentationDetents([.large])
        .presentationDragIndicator(.visible)
    }

    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(title)
                .amphionType(.label)
                .foregroundStyle(ColorToken.muted.color)
                .accessibilityAddTraits(.isHeader)
            content()
        }
    }

    /// Choices where exactly one is on, two to a row.
    private func options(_ items: [(String, Bool, () -> Void)]) -> some View {
        LazyVGrid(columns: [GridItem(.flexible(), spacing: 8), GridItem(.flexible(), spacing: 8)], spacing: 8) {
            ForEach(items, id: \.0) { title, selected, choose in
                Button(action: choose) {
                    Text(title)
                        .amphionType(.label)
                        .multilineTextAlignment(.center)
                        .foregroundStyle(selected ? Color.white : ColorToken.text.color)
                        .frame(maxWidth: .infinity, minHeight: 44)
                        .padding(.horizontal, 8)
                        .background(
                            selected ? ReadableColor.primaryFill.color : ColorToken.surface.color,
                            in: RoundedRectangle(cornerRadius: 12))
                        .overlay(
                            RoundedRectangle(cornerRadius: 12)
                                .strokeBorder(selected ? Color.clear : ColorToken.border.color))
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("filter-option-\(title)")
            }
        }
    }

    private var customRange: some View {
        VStack(spacing: 4) {
            DatePicker("From", selection: $from, in: ...to, displayedComponents: .date)
                .accessibilityIdentifier("filter-from")
            DatePicker("To", selection: $to, in: from..., displayedComponents: .date)
                .accessibilityIdentifier("filter-to")
        }
        .amphionType(.body)
        .tint(ReadableColor.primary.color)
        .onChange(of: from) { draft.date = .custom(from: from, to: to) }
        .onChange(of: to) { draft.date = .custom(from: from, to: to) }
    }

    private func artistRow(_ artist: String) -> some View {
        let selected = draft.artists.contains(artist)
        return Button {
            if selected { draft.artists.remove(artist) } else { draft.artists.insert(artist) }
        } label: {
            HStack(spacing: 12) {
                Image(systemName: selected ? "checkmark.square.fill" : "square")
                    .font(.system(size: 20))
                    .foregroundStyle(selected ? ReadableColor.primary.color : ColorToken.muted.color)
                    .accessibilityHidden(true)
                Text(artist).amphionType(.bodyLarge)
                Spacer()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("filter-artist-\(artist)")
    }
}
