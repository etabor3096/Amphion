import Foundation

/// Search, filter and sort for the Library (US-17, P7-04). It works on the songs already on the phone; nothing is
/// searched on the server.
struct LibraryQuery: Equatable, Sendable {
    enum Sort: CaseIterable, Sendable {
        case newest, oldest, songName, artist

        var title: String {
            switch self {
            case .newest: String(localized: "Newest")
            case .oldest: String(localized: "Oldest")
            case .songName: String(localized: "Song name A–Z")
            case .artist: String(localized: "Artist A–Z")
            }
        }
    }

    enum DateSaved: Hashable, Sendable {
        case any, last7Days, last30Days
        /// From the start of the first day to the end of the last, both included.
        case custom(from: Date, to: Date)
    }

    /// Matches a song whose title or artist contains it, ignoring capitals.
    var search = ""
    var date = DateSaved.any
    /// Empty means every artist; otherwise only songs by one of these.
    var artists: Set<String> = []
    var sort = Sort.newest

    /// One removable chip for each active filter, and for a sort other than Newest (demo `active-filter-chips`).
    enum Chip: Hashable, Sendable {
        case sort(Sort)
        case date(DateSaved)
        case artist(String)
    }

    var chips: [Chip] {
        var chips: [Chip] = []
        if sort != .newest { chips.append(.sort(sort)) }
        if date != .any { chips.append(.date(date)) }
        chips += artists.sorted { $0.localizedStandardCompare($1) == .orderedAscending }.map(Chip.artist)
        return chips
    }

    /// This query without the chip's filter.
    func removing(_ chip: Chip) -> LibraryQuery {
        var query = self
        switch chip {
        case .sort: query.sort = .newest
        case .date: query.date = .any
        case .artist(let name): query.artists.remove(name)
        }
        return query
    }

    /// Clear all: every filter and the sort go back to the start. The search text stays, with its own clear button.
    var cleared: LibraryQuery { LibraryQuery(search: search) }

    /// Whether any song could be hidden: a search, a date or an artist.
    var narrows: Bool {
        !search.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty || date != .any || !artists.isEmpty
    }

    func apply(to songs: [Song], now: Date = Date(), calendar: Calendar = .current) -> [Song] {
        let text = search.trimmingCharacters(in: .whitespacesAndNewlines)
        let range = dateRange(now: now, calendar: calendar)
        let matching = songs.filter { song in
            let matchesText = text.isEmpty || song.title.range(of: text, options: .caseInsensitive) != nil
                || song.artist?.range(of: text, options: .caseInsensitive) != nil
            let matchesArtist = artists.isEmpty || song.artist.map(artists.contains) == true
            let matchesDate = range.map { $0.contains(song.createdAt) } ?? true
            return matchesText && matchesArtist && matchesDate
        }
        return matching.sorted(by: ordered)
    }

    private func dateRange(now: Date, calendar: Calendar) -> Range<Date>? {
        switch date {
        case .any: return nil
        case .last7Days, .last30Days:
            let days = date == .last7Days ? 7 : 30
            let start = calendar.date(byAdding: .day, value: -days, to: now) ?? now
            return start..<Date.distantFuture
        case .custom(let from, let to):
            let start = calendar.startOfDay(for: min(from, to))
            let lastDay = calendar.startOfDay(for: max(from, to))
            let end = calendar.date(byAdding: .day, value: 1, to: lastDay) ?? lastDay
            return start..<end
        }
    }

    /// Ties fall back to newest first, so the order never jumps around.
    private func ordered(_ a: Song, _ b: Song) -> Bool {
        func compare(_ x: String, _ y: String) -> ComparisonResult? {
            let result = x.localizedStandardCompare(y)
            return result == .orderedSame ? nil : result
        }
        switch sort {
        case .newest: break
        case .oldest:
            if a.createdAt != b.createdAt { return a.createdAt < b.createdAt }
        case .songName:
            if let result = compare(a.title, b.title) { return result == .orderedAscending }
        case .artist:
            // Songs with no artist go last.
            switch (a.artist, b.artist) {
            case (nil, nil): break
            case (nil, _): return false
            case (_, nil): return true
            case (let x?, let y?):
                if let result = compare(x, y) { return result == .orderedAscending }
            }
            if let result = compare(a.title, b.title) { return result == .orderedAscending }
        }
        return a.createdAt > b.createdAt
    }

    /// Every artist in the songs, A to Z, for the artist filter.
    static func artists(in songs: [Song]) -> [String] {
        Set(songs.compactMap(\.artist)).sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }
}

extension LibraryQuery.Chip {
    var title: String {
        switch self {
        case .sort(let sort): sort.title
        case .date(let date): date.title
        case .artist(let name): String(localized: "Artist: \(name)")
        }
    }
}

extension LibraryQuery.DateSaved {
    var title: String {
        switch self {
        case .any: String(localized: "Any time")
        case .last7Days: String(localized: "Last 7 days")
        case .last30Days: String(localized: "Last 30 days")
        case .custom(let from, let to):
            "\(from.formatted(.dateTime.month(.abbreviated).day())) – \(to.formatted(.dateTime.month(.abbreviated).day()))"
        }
    }
}
